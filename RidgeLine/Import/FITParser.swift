import Foundation

/// Minimal Garmin FIT decoder: reads `record`, `session` and `sport` messages.
enum FITParser {
    enum FITError: Error { case invalidHeader, missingDefinition, truncated, noRecords }

    private struct FieldDef { let num: UInt8; let size: Int; let baseType: UInt8 }
    private struct Definition { let global: UInt16; let bigEndian: Bool; let fields: [FieldDef]; let devSize: Int }

    /// Seconds between the FIT epoch (1989-12-31) and the Unix epoch.
    private static let fitEpoch: TimeInterval = 631_065_600

    static func parse(_ data: Data, fileName: String) throws -> ParsedActivity {
        let b = [UInt8](data)
        guard b.count > 14 else { throw FITError.invalidHeader }
        let headerSize = Int(b[0])
        guard headerSize >= 12, b.count >= headerSize,
              b[8] == 0x2E, b[9] == 0x46, b[10] == 0x49, b[11] == 0x54 else { throw FITError.invalidHeader }
        let dataSize = Int(UInt32(b[4]) | UInt32(b[5]) << 8 | UInt32(b[6]) << 16 | UInt32(b[7]) << 24)
        let end = min(headerSize + dataSize, b.count)

        var pos = headerSize
        var defs: [Int: Definition] = [:]
        var lastTimestamp: UInt32 = 0
        var points: [(ts: UInt32, s: Sample)] = []
        var sport: Sport?

        func readMessage(_ def: Definition, compressedTS: UInt32?) throws {
            var values: [UInt8: Int64] = [:]
            for f in def.fields {
                guard pos + f.size <= end else { throw FITError.truncated }
                if let v = value(b, pos, f, big: def.bigEndian) { values[f.num] = v }
                pos += f.size
            }
            guard pos + def.devSize <= end else { throw FITError.truncated }
            pos += def.devSize

            var ts = compressedTS
            if let raw = values[253] { ts = UInt32(truncatingIfNeeded: raw); lastTimestamp = ts! }

            switch def.global {
            case 20: // record
                guard let ts else { return }
                var s = Sample(t: 0)
                if let la = values[0], let lo = values[1] {
                    s.lat = Double(la) * 180 / 2_147_483_648
                    s.lon = Double(lo) * 180 / 2_147_483_648
                }
                if let a = values[78] ?? values[2] { s.alt = Double(a) / 5 - 500 }
                if let h = values[3] { s.hr = Double(h) }
                if let c = values[4] { s.cadence = Double(c) }
                if let d = values[5] { s.dist = Double(d) / 100 }
                if let v = values[73] ?? values[6] { s.speed = Double(v) / 1000 }
                if let p = values[7] { s.power = Double(p) }
                if let tc = values[13] { s.temp = Double(tc) }
                points.append((ts, s))
            case 18, 12: // session, sport
                let field: UInt8 = def.global == 18 ? 5 : 0
                if let v = values[field] {
                    if v == 1 { sport = .run } else if v == 2 { sport = .ride }
                }
            default:
                break
            }
        }

        while pos < end {
            let h = b[pos]; pos += 1
            if h & 0x80 != 0 {
                let local = Int((h >> 5) & 0x03)
                let offset = UInt32(h & 0x1F)
                var ts = (lastTimestamp & ~UInt32(0x1F)) + offset
                if offset < (lastTimestamp & 0x1F) { ts += 0x20 }
                lastTimestamp = ts
                guard let def = defs[local] else { throw FITError.missingDefinition }
                try readMessage(def, compressedTS: ts)
            } else if h & 0x40 != 0 {
                let local = Int(h & 0x0F)
                let hasDev = h & 0x20 != 0
                guard pos + 5 <= end else { throw FITError.truncated }
                let big = b[pos + 1] == 1
                let global = big ? UInt16(b[pos + 2]) << 8 | UInt16(b[pos + 3])
                                 : UInt16(b[pos + 2]) | UInt16(b[pos + 3]) << 8
                let n = Int(b[pos + 4]); pos += 5
                var fields: [FieldDef] = []
                for _ in 0..<n {
                    guard pos + 3 <= end else { throw FITError.truncated }
                    fields.append(FieldDef(num: b[pos], size: Int(b[pos + 1]), baseType: b[pos + 2]))
                    pos += 3
                }
                var devSize = 0
                if hasDev {
                    guard pos < end else { throw FITError.truncated }
                    let nd = Int(b[pos]); pos += 1
                    for _ in 0..<nd {
                        guard pos + 3 <= end else { throw FITError.truncated }
                        devSize += Int(b[pos + 1]); pos += 3
                    }
                }
                defs[local] = Definition(global: global, bigEndian: big, fields: fields, devSize: devSize)
            } else {
                guard let def = defs[Int(h & 0x0F)] else { throw FITError.missingDefinition }
                try readMessage(def, compressedTS: nil)
            }
        }

        guard let first = points.first else { throw FITError.noRecords }
        let start = Date(timeIntervalSince1970: TimeInterval(first.ts) + fitEpoch)
        let samples = points.map { p -> Sample in
            var s = p.s; s.t = Double(Int64(p.ts) - Int64(first.ts)); return s
        }
        let resolved = sport ?? Self.inferSport(samples)
        return ParsedActivity(sport: resolved,
                              name: ActivityFactory.defaultName(resolved, start),
                              startDate: start, samples: samples, source: "FIT file",
                              externalID: "fit-\(Int(start.timeIntervalSince1970))-\(resolved.rawValue)")
    }

    static func inferSport(_ s: [Sample]) -> Sport {
        if s.contains(where: { ($0.power ?? 0) > 0 }) { return .ride }
        guard let last = s.last, last.t > 0, let d = s.compactMap(\.dist).last else { return .ride }
        return d / last.t > 4.5 ? .ride : .run
    }

    private static func typeSize(_ base: UInt8) -> Int {
        switch base {
        case 0, 1, 2, 7, 10, 13: return 1
        case 3, 4, 11: return 2
        case 5, 6, 8, 12: return 4
        default: return 8
        }
    }

    /// Decodes the first element of a field, returning nil for FIT "invalid" values.
    private static func value(_ b: [UInt8], _ p: Int, _ f: FieldDef, big: Bool) -> Int64? {
        let base = f.baseType & 0x1F
        let size = typeSize(base)
        guard size <= 4, size <= f.size, base != 7, base != 8 else { return nil }
        var u: UInt64 = 0
        for i in 0..<size { u = (u << 8) | UInt64(b[big ? p + i : p + size - 1 - i]) }
        let bits = UInt64(size * 8)
        let allOnes: UInt64 = (1 << bits) - 1
        switch base {
        case 10, 11, 12: return u == 0 ? nil : Int64(u)
        case 1, 3, 5:
            if u == allOnes >> 1 { return nil }
            let sign: UInt64 = 1 << (bits - 1)
            return u & sign != 0 ? Int64(u) - Int64(allOnes) - 1 : Int64(u)
        default:
            return u == allOnes ? nil : Int64(u)
        }
    }
}
