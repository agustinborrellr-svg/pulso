import XCTest
@testable import PulseStore

/// kv lists written by another app version must never lose the elements this version cannot read.
final class LossyListTests: XCTestCase {
    struct V1: Codable, Equatable { var a: Int }
    /// A "newer" element shape: `a` became a string. V1 cannot decode it.
    struct V2: Codable, Equatable { var a: String }

    private func db() throws -> PulseDatabase {
        try PulseDatabase(path: NSTemporaryDirectory() + "pulse-lossy-\(UUID().uuidString).sqlite")
    }

    func testOneBadElementDoesNotEmptyTheList() throws {
        let d = try db()
        try d.sql.run("INSERT OR REPLACE INTO kv(key,value) VALUES(?,?)", [.text("k"), .text(#"[{"a":1},{"a":"new"},{"a":3}]"#)])
        XCTAssertEqual(d.getList(V1.self, for: "k"), [V1(a: 1), V1(a: 3)])
    }

    func testSavingKeepsUnreadableAsideAndAnotherVersionGetsThemBack() throws {
        let d = try db()
        try d.sql.run("INSERT OR REPLACE INTO kv(key,value) VALUES(?,?)", [.text("k"), .text(#"[{"a":1},{"a":"new"}]"#)])
        var list = d.getList(V1.self, for: "k")
        list.append(V1(a: 2))
        try d.setList(list, for: "k")
        XCTAssertEqual(d.getList(V1.self, for: "k"), [V1(a: 1), V1(a: 2)])
        // A version that understands the new shape sees the element again.
        XCTAssertEqual(d.getList(V2.self, for: "k").map(\.a), ["new"])
    }

    func testEachVersionKeepsWhatItCannotRead() throws {
        let d = try db()
        try d.sql.run("INSERT OR REPLACE INTO kv(key,value) VALUES(?,?)", [.text("k"), .text(#"[{"a":1},{"a":"new"}]"#)])
        try d.setList(d.getList(V1.self, for: "k"), for: "k")
        let v2 = d.getList(V2.self, for: "k")
        try d.setList(v2, for: "k")
        // "new" left the side key; the old element (unreadable for V2) went aside instead of being lost.
        XCTAssertEqual(d.get([String].self, for: "k.unreadable") ?? [], [#"{"a":1}"#])
        XCTAssertEqual(d.getList(V2.self, for: "k").map(\.a), ["new"])
        XCTAssertEqual(d.getList(V1.self, for: "k"), [V1(a: 1)])
    }

    func testSleepDecisionsAreNotCapped() throws {
        let d = try db()
        for i in 0..<450 { try d.saveSleepDecision(SleepDecision(start: i * 10_000, end: i * 10_000 + 3_600, kind: .nap)) }
        XCTAssertEqual(d.sleepDecisions().count, 450)
    }
}
