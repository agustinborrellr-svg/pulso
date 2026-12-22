import XCTest
@testable import PulseStore

/// A new column reaches databases created by older versions, keeps their rows, and running the step again (or on a
/// table that already has the column) changes nothing.
final class ColumnMigrationTests: XCTestCase {
    func testAddColumnOnAnUpdatedDatabaseKeepsOldAndNewInsertsWorking() throws {
        let path = NSTemporaryDirectory() + "pulso-mig-\(UUID().uuidString).sqlite"
        let db = try PulseDatabase(path: path)
        XCTAssertEqual(db.diskSchemaVersion, PulseDatabase.schemaVersion)
        try db.sql.run("INSERT INTO journal(day,key,value) VALUES(?,?,?)", [.text("2026-12-01"), .text("alcohol"), .double(1)])

        let next = PulseDatabase.schemaVersion + 1
        let extra: [(version: Int, steps: [PulseDatabase.MigrationStep])] =
            [(next, [.addColumn(table: "journal", column: "note", definition: "TEXT")])]
        XCTAssertEqual(try PulseDatabase.apply(PulseDatabase.migrations + extra, to: db.sql), next)
        XCTAssertTrue(try PulseDatabase.columnExists(db.sql, table: "journal", column: "note"))

        // The row from before is intact; inserts without and with the new column both work.
        XCTAssertEqual(try db.journal(day: "2026-12-01")["alcohol"], 1)
        try db.sql.run("INSERT INTO journal(day,key,value) VALUES(?,?,?)", [.text("2026-12-02"), .text("sauna"), .double(1)])
        try db.sql.run("INSERT INTO journal(day,key,value,note) VALUES(?,?,?,?)",
                       [.text("2026-12-03"), .text("sauna"), .double(1), .text("con amigos")])
        XCTAssertEqual(try db.sql.scalarInt("SELECT COUNT(*) FROM journal"), 3)
        XCTAssertEqual(try db.sql.query("SELECT note FROM journal WHERE day='2026-12-03'") { $0.text(0) }.first ?? nil, "con amigos")

        // Again from an older user_version (a rollback, a step that ran halfway before): no duplicate column error.
        try db.sql.execute("PRAGMA user_version = \(PulseDatabase.schemaVersion);")
        XCTAssertEqual(try PulseDatabase.apply(PulseDatabase.migrations + extra, to: db.sql), next)
    }
}
