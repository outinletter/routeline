import Foundation

/// GPX 1.1 reader with Garmin TrackPointExtension (hr, cad) and power.
final class GPXParser: NSObject, XMLParserDelegate {
    enum GPXError: Error { case noPoints }

    private struct Point { var time: Date?; var lat: Double; var lon: Double; var ele: Double?; var hr: Double?; var cad: Double?; var power: Double?; var temp: Double? }

    private var points: [Point] = []
    private var current: Point?
    private var text = ""
    private var name: String?
    private var type: String?

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    static func parse(_ data: Data, fileName: String) throws -> ParsedActivity {
        let delegate = GPXParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        let pts = delegate.points.filter { $0.time != nil }
        guard let start = pts.first?.time, pts.count >= 2 else { throw GPXError.noPoints }
        let samples = pts.map { p in
            Sample(t: p.time!.timeIntervalSince(start), lat: p.lat, lon: p.lon, alt: p.ele,
                   hr: p.hr, power: p.power, cadence: p.cad, temp: p.temp)
        }
        let t = (delegate.type ?? "").lowercased()
        let sport: Sport
        if t.contains("run") || t == "9" { sport = .run }
        else if t.contains("rid") || t.contains("cycl") || t.contains("bik") || t == "1" { sport = .ride }
        else {
            // Infer from average speed.
            var d = 0.0
            for i in 1..<samples.count {
                d += Series.haversine(samples[i - 1].lat!, samples[i - 1].lon!, samples[i].lat!, samples[i].lon!)
            }
            let dur = samples.last!.t
            sport = dur > 0 && d / dur < 4.5 ? .run : .ride
        }
        let title = delegate.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedActivity(sport: sport,
                              name: (title?.isEmpty == false ? title! : ActivityFactory.defaultName(sport, start)),
                              startDate: start, samples: samples, source: "GPX file",
                              externalID: "gpx-\(Int(start.timeIntervalSince1970))-\(sport.rawValue)")
    }

    private static func local(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        text = ""
        if Self.local(elementName) == "trkpt",
           let la = attributes["lat"].flatMap(Double.init), let lo = attributes["lon"].flatMap(Double.init) {
            current = Point(lat: la, lon: lo)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch Self.local(elementName) {
        case "trkpt":
            if let c = current { points.append(c) }
            current = nil
        case "ele": current?.ele = Double(value)
        case "time":
            if current != nil { current?.time = Self.iso.date(from: value) ?? Self.isoPlain.date(from: value) }
        case "hr": current?.hr = Double(value)
        case "cad": current?.cad = Double(value)
        case "power", "watts": current?.power = Double(value)
        case "atemp": current?.temp = Double(value)
        case "name": if current == nil && name == nil { name = value }
        case "type": if current == nil && type == nil { type = value }
        default: break
        }
        text = ""
    }
}
