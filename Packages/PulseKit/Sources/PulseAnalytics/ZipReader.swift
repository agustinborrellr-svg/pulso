import Foundation
#if canImport(Compression)
import Compression
#endif

/// Minimal reader for the .zip an app hands out when you export your data, so the import screen takes the
/// file as it arrives instead of asking to unzip it first. Reads stored and deflated entries; no ZIP64,
/// no encryption (exports use neither).
public enum ZipReader {
    public struct Entry: Sendable {
        public var name: String
        public var data: Data
    }

    public enum Failure: Error, Equatable {
        case notZip, unsupported, corrupt, tooBig
    }

    /// Everything a single import will unpack; an export of years of data is a few MB.
    public static let maxTotal = 300 * 1024 * 1024

    public static func isZip(_ data: Data) -> Bool {
        data.count >= 4 && u32(data, 0) == 0x0403_4b50
    }

    /// The files in the archive (folders and macOS metadata left out), optionally only those whose name
    /// passes `keep`.
    public static func entries(_ data: Data, keep: (String) -> Bool = { _ in true }) throws -> [Entry] {
        let d = Data(data) // zero-based indices
        guard let eocd = endOfCentralDirectory(d) else { throw Failure.notZip }
        let count = Int(u16(d, eocd + 10))
        var p = Int(u32(d, eocd + 16))
        guard p < d.count else { throw Failure.corrupt }
        var out: [Entry] = []
        var total = 0
        for _ in 0..<count {
            guard p + 46 <= d.count, u32(d, p) == 0x0201_4b50 else { throw Failure.corrupt }
            let flags = u16(d, p + 8)
            let method = u16(d, p + 10)
            let csize = Int(u32(d, p + 20))
            let usize = Int(u32(d, p + 24))
            let nlen = Int(u16(d, p + 28)), elen = Int(u16(d, p + 30)), clen = Int(u16(d, p + 32))
            let local = Int(u32(d, p + 42))
            guard p + 46 + nlen <= d.count else { throw Failure.corrupt }
            let name = String(decoding: d[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + elen + clen
            let base = (name as NSString).lastPathComponent
            if name.hasSuffix("/") || name.hasPrefix("__MACOSX/") || base.hasPrefix("._") || base.isEmpty || !keep(name) { continue }
            if flags & 1 != 0 || csize == 0xFFFF_FFFF || usize == 0xFFFF_FFFF { throw Failure.unsupported }
            total += usize
            guard total <= maxTotal else { throw Failure.tooBig }
            guard local + 30 <= d.count, u32(d, local) == 0x0403_4b50 else { throw Failure.corrupt }
            let start = local + 30 + Int(u16(d, local + 26)) + Int(u16(d, local + 28))
            guard start + csize <= d.count else { throw Failure.corrupt }
            let raw = d[start..<(start + csize)]
            switch method {
            case 0: out.append(Entry(name: name, data: Data(raw)))
            case 8: out.append(Entry(name: name, data: try inflate(Data(raw), size: usize)))
            default: throw Failure.unsupported
            }
        }
        return out
    }

    private static func inflate(_ src: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        #if canImport(Compression)
        var dst = Data(count: size)
        let n = dst.withUnsafeMutableBytes { (o: UnsafeMutableRawBufferPointer) -> Int in
            src.withUnsafeBytes { (i: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, size,
                                          i.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw Failure.corrupt }
        return dst
        #else
        throw Failure.unsupported
        #endif
    }

    private static func endOfCentralDirectory(_ d: Data) -> Int? {
        guard d.count >= 22 else { return nil }
        let lowest = max(0, d.count - 22 - 65_535)
        var i = d.count - 22
        while i >= lowest {
            if u32(d, i) == 0x0605_4b50 { return i }
            i -= 1
        }
        return nil
    }

    private static func u16(_ d: Data, _ i: Int) -> UInt16 { UInt16(d[i]) | UInt16(d[i + 1]) << 8 }
    private static func u32(_ d: Data, _ i: Int) -> UInt32 {
        UInt32(d[i]) | UInt32(d[i + 1]) << 8 | UInt32(d[i + 2]) << 16 | UInt32(d[i + 3]) << 24
    }
}
