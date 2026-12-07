import XCTest
#if canImport(Compression)
import Compression
#endif
@testable import PulseAnalytics

final class ZipReaderTests: XCTestCase {
    /// Builds a zip with the given (name, payload, method, uncompressed size) entries.
    private func zip(_ items: [(String, Data, UInt16, Int)]) -> Data {
        var out = Data(), central = Data()
        func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        for (name, payload, method, usize) in items {
            let n = Data(name.utf8), offset = out.count
            let localParts: [Data] = [le32(0x0403_4b50), le16(20), le16(0), le16(Int(method)), le16(0), le16(0),
                                      le32(0), le32(payload.count), le32(usize), le16(n.count), le16(0), n, payload]
            out.append(localParts.reduce(Data(), +))
            let centralParts: [Data] = [le32(0x0201_4b50), le16(20), le16(20), le16(0), le16(Int(method)), le16(0), le16(0),
                                        le32(0), le32(payload.count), le32(usize), le16(n.count), le16(0), le16(0),
                                        le16(0), le16(0), le32(0), le32(offset), n]
            central.append(centralParts.reduce(Data(), +))
        }
        let cdStart = out.count
        out += central
        let endParts: [Data] = [le32(0x0605_4b50), le16(0), le16(0), le16(items.count), le16(items.count),
                                le32(central.count), le32(cdStart), le16(0)]
        out.append(endParts.reduce(Data(), +))
        return out
    }

    func testStoredEntriesSkipFoldersAndMacMetadata() throws {
        let csv = Data("Cycle start time,Recovery score %\n2026-01-01 00:00:00,80\n".utf8)
        let z = zip([("export/", Data(), 0, 0), ("export/physiological_cycles.csv", csv, 0, csv.count),
                     ("__MACOSX/export/._physiological_cycles.csv", Data("x".utf8), 0, 1),
                     ("export/readme.txt", Data("hi".utf8), 0, 2)])
        XCTAssertTrue(ZipReader.isZip(z))
        let all = try ZipReader.entries(z)
        XCTAssertEqual(all.map(\.name), ["export/physiological_cycles.csv", "export/readme.txt"])
        XCTAssertEqual(all[0].data, csv)
        let csvs = try ZipReader.entries(z) { $0.lowercased().hasSuffix(".csv") }
        XCTAssertEqual(csvs.count, 1)
    }

    func testNotAZip() {
        XCTAssertFalse(ZipReader.isZip(Data("a,b\n1,2\n".utf8)))
        XCTAssertThrowsError(try ZipReader.entries(Data("a,b\n1,2\n".utf8)))
    }

    #if canImport(Compression)
    func testDeflatedEntry() throws {
        let text = Data(String(repeating: "Sleep onset,Sleep performance %\n2026-01-01 23:10:00,91\n", count: 200).utf8)
        var buf = Data(count: text.count + 1024)
        let n = buf.withUnsafeMutableBytes { (o: UnsafeMutableRawBufferPointer) -> Int in
            text.withUnsafeBytes { (i: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, o.count,
                                          i.bindMemory(to: UInt8.self).baseAddress!, text.count, nil, COMPRESSION_ZLIB)
            }
        }
        let z = zip([("sleeps.csv", buf.prefix(n), 8, text.count)])
        XCTAssertEqual(try ZipReader.entries(z).first?.data, text)
    }
    #endif
}
