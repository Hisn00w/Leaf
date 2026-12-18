import XCTest
@testable import Leaf

@MainActor
final class AIToolScanningTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    private func folder(_ relativePath: String, bytes: Int = 8) throws -> URL {
        let url = home.appendingPathComponent(relativePath, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url.appendingPathComponent("fixture.dat"))
        return url
    }

    func testOpenCodeDatabaseIsProtectedAndOnlyGeneratedCachesAreRemovable() async throws {
        let data = try folder(".local/share/opencode", bytes: 21)
        try Data(repeating: 0x42, count: 37).write(to: data.appendingPathComponent("opencode.db"))
        let cache = try folder(".cache/opencode", bytes: 13)
        let desktopCache = try folder("Library/Application Support/ai.opencode.desktop/compile-cache")
        let localStorage = try folder("Library/Application Support/ai.opencode.desktop/Local Storage")

        let records = try await AIDataScanner.scan(age: .keepAll, home: home, activeToolNames: [])
        let databaseRecord = try XCTUnwrap(records.first { $0.url == data })
        XCTAssertEqual(databaseRecord.tool, "OpenCode")
        XCTAssertEqual(databaseRecord.size, 58)
        XCTAssertFalse(databaseRecord.canMoveToTrash)
        XCTAssertTrue(records.contains { $0.url == cache && $0.canMoveToTrash })
        XCTAssertTrue(records.contains { $0.url == desktopCache && $0.canMoveToTrash })
        XCTAssertFalse(records.contains { $0.url == localStorage })
        XCTAssertFalse(records.contains { $0.url.pathExtension == "db" && $0.canMoveToTrash })
    }

    func testRunningToolAllowsCacheSelectionButOnlyIdleDirectoriesPassCleanup() async throws {
        _ = try folder(".cache/opencode")
        _ = try folder("Library/Caches/ai.opencode.desktop")
        _ = try folder("Library/Application Support/ai.opencode.desktop/Cache")
        let records = try await AIDataScanner.scan(age: .keepAll, home: home, activeToolNames: ["OpenCode"])
        XCTAssertEqual(records.count, 3)
        XCTAssertTrue(records.allSatisfy { $0.canMoveToTrash })
        let cache = try XCTUnwrap(records.first?.url)
        XCTAssertTrue(AIDataScanner.cacheIsIdle(cache) { _ in .idle })
        XCTAssertFalse(AIDataScanner.cacheIsIdle(cache) { _ in .inUse })
        XCTAssertFalse(AIDataScanner.cacheIsIdle(cache) { _ in .unknown })
        let file = try FileHandle(forReadingFrom: cache.appendingPathComponent("fixture.dat"))
        defer { try? file.close() }
        XCTAssertFalse(AIDataScanner.cacheIsIdle(cache))
    }

    func testOtherToolsIncludeProtectedGeminiDataAndPartitionCaches() async throws {
        let gemini = try folder(".gemini/tmp")
        let kiro = try folder(".kiro/sessions")
        let partition = try folder("Library/Application Support/Windsurf/Partitions/profile/Code Cache")
        _ = try folder("Library/Application Support/Jan/Cache")
        _ = try folder("Library/Caches/january-photos")
        let records = try await AIDataScanner.scan(age: .keepAll, home: home, activeToolNames: [])
        XCTAssertTrue(records.contains { $0.url == gemini && $0.tool == "Gemini CLI" && !$0.canMoveToTrash })
        XCTAssertTrue(records.contains { $0.url.path == kiro.deletingLastPathComponent().path && $0.tool == "Kiro" && !$0.canMoveToTrash })
        XCTAssertTrue(records.contains { $0.url == partition && $0.tool == "Windsurf" && $0.canMoveToTrash })
        XCTAssertEqual(records.filter { $0.tool == "Jan" }.count, 1)
        XCTAssertFalse(records.contains { $0.url.lastPathComponent == "january-photos" })
    }

    func testSymlinkedCacheIsNotOfferedForCleanup() async throws {
        let valuableData = try folder("important-work")
        let parent = home.appendingPathComponent(".cache", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: parent.appendingPathComponent("opencode"), withDestinationURL: valuableData)
        let records = try await AIDataScanner.scan(age: .keepAll, home: home, activeToolNames: [])
        XCTAssertTrue(records.isEmpty)
    }

    func testProcessAndCacheAliasesMatchWithoutUnrelatedShortNameMatches() {
        XCTAssertEqual(AIToolCatalog.activeTools(processName: "OpenCode Helper", executablePath: "/Applications/OpenCode.app/Contents/Frameworks/helper"), ["OpenCode"])
        XCTAssertEqual(AIToolCatalog.activeTools(processName: "kiro-cli", executablePath: "/usr/local/bin/kiro-cli"), ["Kiro"])
        XCTAssertEqual(AIToolCatalog.activeTools(processName: "language-server", executablePath: "/Users/example/.cache/opencode/bin/server"), ["OpenCode"])
        XCTAssertTrue(AIToolCatalog.activeTools(processName: "january", executablePath: "/Applications/January.app/Contents/MacOS/january").isEmpty)
        XCTAssertEqual(AIToolCatalog.toolName(forCacheDirectory: "ai.opencode.desktop.ShipIt"), "OpenCode")
        XCTAssertNil(AIToolCatalog.toolName(forCacheDirectory: "january-backup"))
    }

    func testRenamedCursorStorageIsPresentedAsGrokBuild() async throws {
        let session = try folder(".cursor/projects")
        let cache = try folder("Library/Application Support/Cursor/Cache")
        let records = try await AIDataScanner.scan(age: .keepAll, home: home, activeToolNames: ["Grok Build"])

        XCTAssertEqual(records.first { $0.url == session }?.tool, "Grok Build")
        XCTAssertEqual(records.first { $0.url == cache }?.tool, "Grok Build")
        XCTAssertTrue(records.first { $0.url == session }?.isHighRisk == true)
        XCTAssertFalse(records.first { $0.url == cache }?.isHighRisk ?? true)
        XCTAssertEqual(AIToolActivity.activeTools(processName: "Cursor", executablePath: "/Applications/Grok Build.app/Contents/MacOS/Cursor"), ["Grok Build"])
        XCTAssertEqual(AIToolActivity.activeTools(processName: "Grok Bot", executablePath: "/Applications/Grok Bot.app/Contents/MacOS/Grok Bot"), ["Grok"])
        XCTAssertEqual(AIDataScanner.toolName(forCacheDirectory: "com.todesktop.230313mzl4w4u92"), "Grok Build")
    }
}
