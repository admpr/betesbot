import XCTest
@testable import BetesBot

final class DiaryStorageTests: XCTestCase {
    func testModeIsolationAndPersistence() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let storage = DiaryStorage(directory: home)
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertEqual(try storage.read(.personal), Diary())
        var personal = Diary()
        personal.notes = "Keep this on the device"
        try storage.write(personal, mode: .personal)
        var demo = DemoDiary.make()
        demo.setMealTime(DemoDiary.photoID, to: nil)
        try storage.write(demo, mode: .demo)
        XCTAssertEqual(try storage.read(.demo), demo)
        XCTAssertEqual(try storage.read(.personal), personal)
        XCTAssertThrowsError(try storage.write(personal, mode: .demo))
        XCTAssertThrowsError(try storage.write(demo, mode: .personal))
        try storage.write(DemoDiary.make(staged: true), mode: .demo)
        XCTAssertEqual(try storage.read(.personal), personal)
    }

    func testCorruptedDiaryIsNotReplacedByAnEmptyOne() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let storage = DiaryStorage(directory: home)
        defer { try? FileManager.default.removeItem(at: home) }
        try storage.write(Diary(), mode: .personal)
        let url = home.appending(path: "personal.json")
        let bytes = Data("invalid".utf8)
        try bytes.write(to: url)
        XCTAssertThrowsError(try storage.read(.personal))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }
}
