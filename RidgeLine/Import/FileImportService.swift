import Foundation
import Compression

enum FileImportService {
    static let extensions = ["fit", "gpx", "gz"]

    /// Expands folders (e.g. an unzipped Strava archive) into activity files.
    static func collectFiles(_ urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
                while let f = e?.nextObject() as? URL {
                    if extensions.contains(f.pathExtension.lowercased()) { out.append(f) }
                }
            } else if extensions.contains(url.pathExtension.lowercased()) {
                out.append(url)
            }
        }
        return out
    }

    static func parse(url: URL) -> ParsedActivity? {
        var name = url.lastPathComponent.lowercased()
        guard var data = try? Data(contentsOf: url) else { return nil }
        if name.hasSuffix(".gz") {
            guard let d = gunzip(data) else { return nil }
            data = d
            name = String(name.dropLast(3))
        }
        if name.hasSuffix(".fit") { return try? FITParser.parse(data, fileName: name) }
        if name.hasSuffix(".gpx") { return try? GPXParser.parse(data, fileName: name) }
        return nil
    }

    /// Decompresses a gzip file (Strava exports `.fit.gz`).
    static func gunzip(_ data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { return nil }
        let flags = b[3]
        var p = 10
        if flags & 4 != 0 { p += 2 + (Int(b[p]) | Int(b[p + 1]) << 8) }
        if flags & 8 != 0 { while p < b.count && b[p] != 0 { p += 1 }; p += 1 }
        if flags & 16 != 0 { while p < b.count && b[p] != 0 { p += 1 }; p += 1 }
        if flags & 2 != 0 { p += 2 }
        let n = b.count
        guard p < n - 8 else { return nil }
        let isize = Int(b[n - 4]) | Int(b[n - 3]) << 8 | Int(b[n - 2]) << 16 | Int(b[n - 1]) << 24
        let capacity = max(isize, 4096) + 1024
        var dst = [UInt8](repeating: 0, count: capacity)
        let written = b.withUnsafeBufferPointer { src in
            dst.withUnsafeMutableBufferPointer { d in
                compression_decode_buffer(d.baseAddress!, capacity, src.baseAddress! + p, n - 8 - p, nil, COMPRESSION_ZLIB)
            }
        }
        return written > 0 ? Data(dst.prefix(written)) : nil
    }
}
