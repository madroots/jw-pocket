import Compression
import Foundation

/// Reads files out of a ZIP archive (the Bible's EPUB) without any third-party library:
/// the central directory gives each entry; stored entries are copied, deflated ones are
/// inflated with Apple's Compression framework (raw DEFLATE = COMPRESSION_ZLIB).
final class ZipReader {
    private struct Entry { let method: UInt16; let compressedSize: Int; let size: Int; let localOffset: Int }
    private let data: Data
    private var entries: [String: Entry] = [:]
    private(set) var names: [String] = []

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        data = d
        guard parseDirectory() else { return nil }
    }

    private func u16(_ o: Int) -> Int { Int(data[data.startIndex + o]) | Int(data[data.startIndex + o + 1]) << 8 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    private func parseDirectory() -> Bool {
        let count = data.count
        guard count >= 22 else { return false }
        // End of central directory: signature 0x06054b50, searched from the end (comment may follow).
        var eocd = -1
        var i = count - 22
        let stop = max(0, count - 22 - 65_535)
        while i >= stop {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return false }
        let total = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<total {
            guard p + 46 <= count, u32(p) == 0x02014b50 else { return false }
            let method = UInt16(u16(p + 10))
            let csize = u32(p + 20), usize = u32(p + 24)
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            let local = u32(p + 42)
            let nameData = data.subdata(in: data.startIndex + p + 46 ..< data.startIndex + p + 46 + nameLen)
            let name = String(decoding: nameData, as: UTF8.self)
            entries[name] = Entry(method: method, compressedSize: csize, size: usize, localOffset: local)
            names.append(name)
            p += 46 + nameLen + extraLen + commentLen
        }
        return true
    }

    func read(_ name: String) -> Data? {
        guard let e = entries[name] else { return nil }
        let o = e.localOffset
        guard o + 30 <= data.count, u32(o) == 0x04034b50 else { return nil }
        let start = o + 30 + u16(o + 26) + u16(o + 28)
        guard start + e.compressedSize <= data.count else { return nil }
        let raw = data.subdata(in: data.startIndex + start ..< data.startIndex + start + e.compressedSize)
        switch e.method {
        case 0: return raw
        case 8: return inflate(raw, size: e.size)
        default: return nil
        }
    }

    func text(_ name: String) -> String? { read(name).map { String(decoding: $0, as: UTF8.self) } }

    private func inflate(_ input: Data, size: Int) -> Data? {
        let capacity = max(size, 64)
        var out = Data(count: capacity)
        let written = out.withUnsafeMutableBytes { dst -> Int in
            input.withUnsafeBytes { src -> Int in
                guard let d = dst.bindMemory(to: UInt8.self).baseAddress, let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(d, capacity, s, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        out.count = written
        return out
    }
}
