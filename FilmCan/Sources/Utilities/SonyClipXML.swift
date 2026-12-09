import Foundation

// Ported from AlphaReplica (GPL-3.0, like FilmCan): `ReplicaMedia/Sony.swift`,
// `SonyClipXML`. Same sidecar lookup, size cap, fields and value formatting; returns
// FilmCan's own `Metadata` instead of AlphaReplica's `ClipInfo`.

/// Sony cameras (VENICE, BURANO, FX9, FX6, FX3, F55…) write `<clip>M01.XML` beside every
/// clip (XDROOT/Clip on VENICE cards, PRIVATE/M4ROOT/CLIP on FX cards): codec, start
/// timecode and camera settings. Read only, never written; no network, no external entity.
enum SonyClipXML {
    /// What the report shows for one clip. Values come from a card: cleaned of control
    /// characters and cut to `maxValueLength`.
    struct Metadata: Equatable {
        var timecode: String?
        var codec: String?
        var resolution: String?
        var fps: String?
        var camera: String?
        var serial: String?
        var iso: String?
        var whiteBalance: String?
        var tint: String?
        var lens: String?
        var focalLength: String?
        var shutter: String?
        /// "T2.8" or "f/4".
        var iris: String?
        var nd: String?
        var sensorFps: String?
        var gamma: String?

        static let jsonKeys = ["timecode", "codec", "resolution", "fps", "camera", "serial", "iso",
                               "whiteBalance", "tint", "lens", "focalLength", "shutter", "iris", "nd",
                               "sensorFps", "gamma"]

        var isEmpty: Bool { self == Metadata() }

        /// "TC 10:42:30:15 · VENICE 2 #0001234 · EI 800 · 5600K · 180° · ND 1/4"
        var exposureLine: String? {
            let cam = camera.map { c in serial.map { "\(c) #\($0)" } ?? c } ?? serial.map { "#\($0)" }
            let wb = whiteBalance.map { $0.hasSuffix("K") ? $0 : "\($0)K" }
            return Self.join([timecode.map { "TC \($0)" }, cam, iso.map { "EI \($0)" }, wb,
                              shutter, nd.map { "ND \($0)" }])
        }

        /// "X-OCN LT 8192×4320 24 fps · Lens 40mm · T2.8 · s-gamut3-cine / s-log3-cine"
        var imageLine: String? {
            let format = [codec, resolution, fps.map { "\($0) fps" }].compactMap { $0 }.joined(separator: " ")
            let sensor = sensorFps.flatMap { $0 == fps ? nil : "sensor \($0) fps" }
            return Self.join([format.isEmpty ? nil : format, sensor, lens, focalLength, iris, gamma])
        }

        private static func join(_ parts: [String?]) -> String? {
            let p = parts.compactMap { $0 }.filter { !$0.isEmpty }
            return p.isEmpty ? nil : p.joined(separator: " · ")
        }
    }

    static let maxSidecarBytes = 1 << 20
    static let maxValueLength = 80

    /// Camera model codes as written in CameraAttributes ("MPC-3628 0003077 Version1.03").
    static let models = ["MPC-3610": "VENICE", "MPC-3626": "VENICE 2", "MPC-3628": "VENICE 2", "MPC-2610": "BURANO"]

    /// `<name>M01.XML` (or .xml) in the clip's folder.
    static func sidecar(for clip: URL) -> URL? {
        let base = clip.deletingPathExtension().lastPathComponent
        let dir = clip.deletingLastPathComponent()
        return ["M01.XML", "M01.xml"].map { dir.appendingPathComponent(base + $0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// What the XML beside `clip` says, or nil without a readable one. A link or a file
    /// of 1 MiB or more is not read.
    static func info(for clip: URL) -> Metadata? {
        guard let xml = sidecar(for: clip),
              let attrs = try? FileManager.default.attributesOfItem(atPath: xml.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.intValue, size < maxSidecarBytes,
              let data = try? Data(contentsOf: xml), data.count < maxSidecarBytes else { return nil }
        return parse(data)
    }

    /// The fields of a NonRealTimeMeta document; nil for anything else or when none is set.
    static func parse(_ data: Data) -> Metadata? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.isSony else { return nil }
        let a = reader.attributes, items = reader.items
        var m = Metadata()
        m.codec = a["VideoFrame.videoCodec"].map(codecName)
        if let w = a["VideoLayout.pixel"].flatMap({ Int($0) }),
           let h = a["VideoLayout.numOfVerticalLine"].flatMap({ Int($0) }) { m.resolution = "\(w)×\(h)" }
        let fps = rate(a["VideoFrame.formatFps"]) ?? a["LtcChangeTable.tcFps"].flatMap(Double.init)
        m.fps = fps.map { trimNumber(String(format: "%.3f", $0)) }
        m.timecode = reader.firstLtc.flatMap(timecode)

        let attributes = items["CameraAttributes"]?.split(separator: " ").map(String.init) ?? []
        if let model = a["Device.modelName"], !model.isEmpty {
            m.camera = model
        } else if let code = attributes.first {
            m.camera = models[code] ?? code
        }
        if let serial = a["Device.serialNo"] ?? (attributes.count > 1 ? attributes[1] : nil), !serial.isEmpty { m.serial = serial }
        m.iso = items["ISOSensitivity"] ?? items["ExposureIndexOfPhotoMeter"]
        m.whiteBalance = items["WhiteBalance"]
        m.tint = items["TintCorrection"].map(trimNumber)
        if let v = a["Lens.modelName"], !v.isEmpty { m.lens = v }
        m.focalLength = items["LensZoomActualFocalLength"].map(trimNumber)
        if let v = items["ShutterSpeed_Angle"] {
            m.shutter = trimNumber(v.replacingOccurrences(of: "deg", with: "")) + "°"
        } else {
            m.shutter = items["ShutterSpeed_Time"]
        }
        if let v = items["IrisTNumber"] { m.iris = "T" + trimNumber(v) } else if let v = items["IrisFNumber"] { m.iris = "f/" + trimNumber(v) }
        if let v = items["NeutralDensityFilterWheelSetting"], let n = Int(v) { m.nd = n <= 1 ? "clear" : "1/\(n)" }
        m.sensorFps = rate(a["VideoFrame.captureFps"]).map { trimNumber(String(format: "%.3f", $0)) }
        if let g = items["CaptureGammaEquation"] {
            m.gamma = [items["CaptureColorPrimaries"], g].compactMap { $0 }.joined(separator: " / ")
        }
        m = cleaned(m)
        return m.isEmpty ? nil : m
    }

    /// Control characters become spaces, runs of spaces collapse, long values are cut.
    static func clean(_ s: String?) -> String? {
        guard let s else { return nil }
        let spaced = String(s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
        let collapsed = spaced.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return collapsed.count > maxValueLength ? String(collapsed.prefix(maxValueLength - 1)) + "…" : collapsed
    }

    private static func cleaned(_ m: Metadata) -> Metadata {
        var m = m
        let paths: [WritableKeyPath<Metadata, String?>] = [\.timecode, \.codec, \.resolution, \.fps, \.camera, \.serial,
                                                           \.iso, \.whiteBalance, \.tint, \.lens, \.focalLength,
                                                           \.shutter, \.iris, \.nd, \.sensorFps, \.gamma]
        for p in paths { m[keyPath: p] = clean(m[keyPath: p]) }
        return m
    }

    /// "F55_X-OCN_LT_8192_4320" → "X-OCN LT", "ProRes4444_4096_2160" → "ProRes 4444",
    /// "AVC_3840_2160_HP@L51" → "AVC HP@L51" (XAVC): the resolution is reported on its own.
    static func codecName(_ raw: String) -> String {
        var parts = raw.split(separator: "_").map(String.init).filter { Int($0) == nil }
        if let x = parts.firstIndex(of: "X-OCN") { parts = Array(parts[x...]) }
        var s = parts.joined(separator: " ")
        if s.hasPrefix("ProRes"), !s.hasPrefix("ProRes ") { s = "ProRes " + s.dropFirst(6) }
        return s.isEmpty ? raw : s
    }

    /// "24p" → 24, "23.98p" → 24000/1001, "59.94i" → 60000/1001.
    static func rate(_ s: String?) -> Double? {
        guard let s, let v = Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "pPiI "))), v > 0 else { return nil }
        let whole = v.rounded()
        if abs(v - whole) < 0.001 { return whole }
        let ntsc = (v * 1.001).rounded() / 1.001
        return abs(v - ntsc) < 0.02 ? ntsc : v
    }

    /// The LTC value as written ("04104808"): BCD bytes frames, seconds, minutes, hours, with
    /// the drop-frame flag in bit 6 of the frames byte.
    static func timecode(_ value: String) -> String? {
        guard value.count == 8, let raw = UInt32(value, radix: 16) else { return nil }
        func bcd(_ b: UInt32) -> Int { Int(b >> 4) * 10 + Int(b & 0x0F) }
        let ff = raw >> 24 & 0xFF, ss = raw >> 16 & 0xFF, mm = raw >> 8 & 0xFF, hh = raw & 0xFF
        let drop = ff & 0x40 != 0
        guard [raw >> 24, raw >> 16, raw >> 8, raw].allSatisfy({ $0 & 0x0F <= 9 }) else { return nil }
        let f = bcd(ff & 0x3F), s = bcd(ss & 0x7F), m = bcd(mm & 0x7F), h = bcd(hh & 0x3F)
        guard f < 120, s < 60, m < 60, h < 24 else { return nil }
        return String(format: "%02d:%02d:%02d%@%02d", h, m, s, drop ? ";" : ":", f)
    }

    /// "40.00mm" → "40mm", "6.90" → "6.9", "0.00000" → "0".
    static func trimNumber(_ s: String) -> String {
        guard let r = s.range(of: #"^-?\d+\.\d+"#, options: .regularExpression) else { return s }
        var n = String(s[r])
        while n.hasSuffix("0") { n.removeLast() }
        if n.hasSuffix(".") { n.removeLast() }
        return n + s[r.upperBound...]
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var attributes: [String: String] = [:]
        var items: [String: String] = [:]
        var firstLtc: String?
        var isSony = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String] = [:]) {
            let local = name.split(separator: ":").last.map(String.init) ?? name
            if local == "NonRealTimeMeta" { isSony = true }
            if local == "Item", let n = a["name"], let v = a["value"] { if items[n] == nil { items[n] = v }; return }
            if local == "LtcChange", firstLtc == nil, a["status"] != "end", let v = a["value"] { firstLtc = v }
            for (k, v) in a where attributes["\(local).\(k)"] == nil { attributes["\(local).\(k)"] = v }
        }
    }
}
