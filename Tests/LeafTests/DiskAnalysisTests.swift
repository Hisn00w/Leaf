import XCTest
@testable import Leaf

final class DiskAnalysisTests: XCTestCase {
    private var fixture: URL!
    private var root: URL { fixture.appendingPathComponent("selected", isDirectory: true) }

    override func setUpWithError() throws {
        fixture = FileManager.default.temporaryDirectory.appendingPathComponent("Leaf-DiskTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: fixture) }

    func testMeasuresNestedAndHiddenFilesWithoutFollowingLinks() throws {
        let directory = root.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 128).write(to: directory.appendingPathComponent("one"))
        try Data(repeating: 2, count: 7).write(to: directory.appendingPathComponent(".hidden"))
        let outside = fixture.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(repeating: 3, count: 2000).write(to: outside.appendingPathComponent("private"))
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("escape"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: outside)
        try Data(repeating: 4, count: 70).write(to: root.appendingPathComponent("flat"))
        let entries = try DiskAnalyzer.measureChildren(of: root)
        XCTAssertEqual(entries.first(where: { $0.name == "folder" })?.size, 135)
        XCTAssertEqual(entries.first(where: { $0.name == "flat" })?.size, 70)
        let alias = try XCTUnwrap(entries.first(where: { $0.name == "alias" }))
        XCTAssertTrue(alias.isSymbolicLink)
        XCTAssertFalse(alias.isDirectory)
        XCTAssertFalse(DiskPathPolicy.canNavigate(to: alias.url, within: root))
    }

    func testRejectsSiblingWithCommonPrefixAndSelectedRoot() throws {
        let sibling = fixture.appendingPathComponent("selected-extra/file")
        XCTAssertFalse(DiskPathPolicy.contains(sibling, in: root))
        XCTAssertThrowsError(try DiskPathPolicy.validateTrash(sibling, currentFolder: sibling.deletingLastPathComponent(), selectedRoot: root))
        XCTAssertThrowsError(try DiskPathPolicy.validateTrash(root, currentFolder: fixture, selectedRoot: root))
    }

    func testRejectsSymlinkParentEscape() throws {
        let outside = fixture.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertThrowsError(try DiskPathPolicy.validateTrash(link.appendingPathComponent("file"), currentFolder: link, selectedRoot: root))
    }

    func testAllowsOnlyImmediateListedChildrenAndProtectsSystemRoots() throws {
        let child = root.appendingPathComponent("document")
        try Data([1, 2, 3]).write(to: child)
        XCTAssertEqual(try DiskPathPolicy.validateTrash(child, currentFolder: root, selectedRoot: root), child.standardizedFileURL)
        XCTAssertThrowsError(try DiskPathPolicy.validateTrash(root.appendingPathComponent("sub/file"), currentFolder: root, selectedRoot: root))
        XCTAssertThrowsError(try DiskPathPolicy.validateTrash(URL(fileURLWithPath: "/System"), currentFolder: URL(fileURLWithPath: "/"), selectedRoot: URL(fileURLWithPath: "/")))
    }

    func testMissingRootFailsRatherThanReturningEmptySuccess() {
        XCTAssertThrowsError(try DiskAnalyzer.measureChildren(of: root.appendingPathComponent("missing")))
    }

    func testLargestFilesIncludeNestedFilesAndRespectBoundedLimit() throws {
        let nested = root.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        for size in [5, 50, 200, 800] {
            try Data(repeating: 0, count: size).write(to: nested.appendingPathComponent("file-\(size)"))
        }
        try Data(repeating: 0, count: 500).write(to: root.appendingPathComponent("flat"))
        let snapshot = try DiskAnalyzer.scan(root: root, largestFileLimit: 3)
        XCTAssertEqual(snapshot.largestFiles.map(\.size), [800, 500, 200])
        XCTAssertEqual(snapshot.largestFiles.first?.url.deletingLastPathComponent().resolvingSymlinksInPath().path, nested.resolvingSymlinksInPath().path)
        XCTAssertEqual(snapshot.entries.first(where: { $0.name == "nested" })?.size, 1055)
    }

    func testWholeDiskScopeExcludesSystemAndOtherVolumes() {
        let paths = Set(DiskAnalyzer.wholeDiskRoots.map(\.path))
        XCTAssertTrue(paths.contains(NSHomeDirectory()))
        XCTAssertTrue(paths.contains("/Applications"))
        XCTAssertFalse(paths.contains("/System"))
        XCTAssertFalse(paths.contains("/Volumes"))
        XCTAssertFalse(paths.contains("/private"))
    }

    func testTreemapPreservesProportionsAndIncludesEveryItem() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 300)
        let sizes: [Int64] = [9900, 100] + Array(repeating: 10, count: 30) + [0]
        let rectangles = DiskTreemapLayout.rectangles(sizes: sizes, in: bounds)
        XCTAssertEqual(rectangles.count, sizes.count)
        let total = Double(sizes.reduce(0, +))
        for (index, rect) in rectangles.enumerated() {
            XCTAssertEqual(rect.width * rect.height, bounds.width * bounds.height * Double(sizes[index]) / total, accuracy: 0.0001)
            if sizes[index] > 0 { XCTAssertTrue(bounds.contains(rect)) }
        }
        XCTAssertEqual(rectangles.reduce(0) { $0 + $1.width * $1.height }, bounds.width * bounds.height, accuracy: 0.0001)
    }

    func testCancelledScanStopsBeforeReading() async {
        let scanRoot = root
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DiskAnalyzer.measureChildren(of: scanRoot)
        }
        do { _ = try await task.value; XCTFail("Cancelled scan must throw") }
        catch is CancellationError { }
        catch { XCTFail("Unexpected error: \(error)") }
    }
}
