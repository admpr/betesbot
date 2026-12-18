import Foundation

struct DiaryStorage {
    private struct Archive: Codable {
        let version: Int
        let mode: DiaryMode
        let diary: Diary
    }

    enum Failure: Error { case incompatible }

    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Diaries", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    private func url(_ mode: DiaryMode) -> URL {
        directory.appending(path: mode.rawValue + ".json")
    }

    func read(_ mode: DiaryMode) throws -> Diary {
        let path = url(mode)
        do {
            let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: path))
            guard archive.version == 1, archive.mode == mode, (archive.diary.demoDay != nil) == (mode == .demo) else {
                throw Failure.incompatible
            }
            return archive.diary
        } catch CocoaError.fileReadNoSuchFile {
            return mode == .demo ? DemoDiary.make() : Diary()
        }
    }

    func write(_ diary: Diary, mode: DiaryMode) throws {
        guard (diary.demoDay != nil) == (mode == .demo) else { throw Failure.incompatible }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try folder.setResourceValues(policy)
        let data = try JSONEncoder().encode(Archive(version: 1, mode: mode, diary: diary))
        try data.write(to: url(mode), options: [.atomic, .completeFileProtection])
    }
}
