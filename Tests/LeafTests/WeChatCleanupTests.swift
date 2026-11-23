import XCTest
@testable import Leaf

final class WeChatCleanupTests: XCTestCase {
    private func fixture() throws -> (URL, WeChatAttachment) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("attachment.pdf")
        try Data("test attachment".utf8).write(to: url)
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return (root, WeChatAttachment(url: url, root: root, kind: .document,
            size: Int64(values.fileSize!), modified: values.contentModificationDate!, explicitlySelected: true))
    }

    func testOpenAttachmentIsSkippedButIdleAttachmentCanMove() throws {
        let (root, item) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let handle = try FileHandle(forReadingFrom: item.url)
        defer { try? handle.close() }
        XCTAssertEqual(FileUsageProbe.status(of: item.url), .inUse)
        var attempted: [URL] = []
        let busy = WeChatCleanupService.trash([item], moveToTrash: { attempted.append($0) })
        XCTAssertTrue(busy.removed.isEmpty)
        XCTAssertTrue(attempted.isEmpty)
        try handle.close()
        XCTAssertEqual(FileUsageProbe.status(of: item.url), .idle)
        let idle = WeChatCleanupService.trash([item], moveToTrash: { attempted.append($0) })
        XCTAssertEqual(idle.removed, [item.id])
        XCTAssertEqual(attempted, [item.url])
    }

    func testUnknownUsageAndChangedFilesArePreserved() throws {
        let (root, item) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var attempted = false
        let unknown = WeChatCleanupService.trash([item], moveToTrash: { _ in attempted = true }, usageCheck: { _ in .unknown })
        XCTAssertTrue(unknown.removed.isEmpty)
        XCTAssertFalse(attempted)
        try Data("changed attachment contents".utf8).write(to: item.url)
        let changed = WeChatCleanupService.trash([item], moveToTrash: { _ in attempted = true }, usageCheck: { _ in .idle })
        XCTAssertTrue(changed.removed.isEmpty)
        XCTAssertFalse(attempted)
    }

    func testReplacementWithSameSizeAndDateIsPreserved() throws {
        let (root, item) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        // Retain the original inode so the filesystem cannot reuse it.
        try FileManager.default.moveItem(at: item.url, to: root.appendingPathComponent("original.pdf"))
        try Data("test attachment".utf8).write(to: item.url)
        try FileManager.default.setAttributes([.modificationDate: item.modified], ofItemAtPath: item.url.path)
        XCTAssertFalse(WeChatCleanupService.isUnchanged(item))
    }
}
