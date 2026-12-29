import Foundation
import zlib

/// A subtitle pulled out of a download, which may be the file itself or a zip of several files.
struct SubtitleFile: Sendable {
    var data: Data
    var format: String
}

enum SubtitleArchive {
    static let formats = ["srt", "vtt", "ass", "ssa"]

    /// The playable subtitle inside a download. Zip packs are opened, and the episode file is preferred.
    static func subtitle(in data: Data, season: Int?, episode: Int?) throws -> SubtitleFile {
        if data.starts(with: [0x50, 0x4B]) {
            let files = try entries(in: data).filter { formats.contains(($0.name as NSString).pathExtension.lowercased()) }
            guard let picked = pick(files, season: season, episode: episode) else {
                throw ZelefinError.server("That download had no subtitle file Zelefin can play.")
            }
            return try file(picked.data, name: picked.name)
        }
        return try file(data, name: nil)
    }

    private static func file(_ data: Data, name: String?) throws -> SubtitleFile {
        guard !data.isEmpty, data.count < 5_000_000 else {
            throw ZelefinError.server("That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS.")
        }
        let named = name.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        let format = formats.contains(named) ? named : sniff(data)
        guard let format else {
            throw ZelefinError.server("That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS.")
        }
        return SubtitleFile(data: data, format: format)
    }

    private static func sniff(_ data: Data) -> String? {
        let text = String(decoding: data.prefix(400), as: UTF8.self)
        if text.contains("WEBVTT") { return "vtt" }
        if text.contains("[Script Info]") || text.contains("Dialogue:") { return "ass" }
        if text.contains("-->") { return "srt" }
        return nil
    }

    private static func pick(_ files: [(name: String, data: Data)], season: Int?, episode: Int?) -> (name: String, data: Data)? {
        guard !files.isEmpty else { return nil }
        if let season, let episode {
            let tags = [
                String(format: "s%02de%02d", season, episode),
                "\(season)x\(String(format: "%02d", episode))",
            ]
            if let match = files.first(where: { file in
                let folded = file.name.lowercased()
                return tags.contains { folded.contains($0) }
            }) {
                return match
            }
        }
        return files.max { $0.data.count < $1.data.count }
    }

    /// Stored and deflated zip entries. Sizes come from the central directory, so a data descriptor is fine.
    static func entries(in data: Data) throws -> [(name: String, data: Data)] {
        guard let eocd = endOfCentralDirectory(data) else {
            throw ZelefinError.server("That subtitle download wasn't a zip Zelefin can open.")
        }
        let count = Int(u16(data, eocd + 10))
        var offset = Int(u32(data, eocd + 16))
        var files: [(name: String, data: Data)] = []
        for _ in 0..<count {
            guard offset + 46 <= data.count, u32(data, offset) == 0x0201_4b50 else {
                throw ZelefinError.server("That subtitle download wasn't a zip Zelefin can open.")
            }
            let method = Int(u16(data, offset + 10))
            let compressed = Int(u32(data, offset + 20))
            let uncompressed = Int(u32(data, offset + 24))
            let nameLength = Int(u16(data, offset + 28))
            let extraLength = Int(u16(data, offset + 30))
            let commentLength = Int(u16(data, offset + 32))
            let local = Int(u32(data, offset + 42))
            let nameStart = offset + 46
            guard nameStart + nameLength <= data.count else {
                throw ZelefinError.server("That subtitle download wasn't a zip Zelefin can open.")
            }
            let name = String(decoding: data[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            offset = nameStart + nameLength + extraLength + commentLength
            guard !name.hasSuffix("/"), !name.hasPrefix("__MACOSX") else { continue }
            guard local + 30 <= data.count, u32(data, local) == 0x0403_4b50 else {
                throw ZelefinError.server("That subtitle download wasn't a zip Zelefin can open.")
            }
            let localName = Int(u16(data, local + 26))
            let localExtra = Int(u16(data, local + 28))
            let start = local + 30 + localName + localExtra
            guard start + compressed <= data.count, uncompressed < 5_000_000 else { continue }
            let payload = data[start..<(start + compressed)]
            let raw: Data
            switch method {
            case 0:
                raw = Data(payload)
            case 8:
                guard let inflated = inflate(Data(payload), expected: uncompressed) else {
                    throw ZelefinError.server("That subtitle download wasn't a zip Zelefin can open.")
                }
                raw = inflated
            default:
                continue
            }
            files.append((name, raw))
        }
        return files
    }

    private static func endOfCentralDirectory(_ data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let lowest = max(0, data.count - 22 - 65_535)
        var index = data.count - 22
        while index >= lowest {
            if u32(data, index) == 0x0605_4b50 { return index }
            index -= 1
        }
        return nil
    }

    private static func inflate(_ data: Data, expected: Int) -> Data? {
        var output = Data(count: max(expected, 1))
        let produced: Int = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                var stream = z_stream()
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: source.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(data.count)
                stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(destination.count)
                guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                    return -1
                }
                let status = zlib.inflate(&stream, Z_FINISH)
                let written = Int(stream.total_out)
                inflateEnd(&stream)
                return status == Z_STREAM_END ? written : -1
            }
        }
        guard produced >= 0 else { return nil }
        output.count = produced
        return output
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }
}
