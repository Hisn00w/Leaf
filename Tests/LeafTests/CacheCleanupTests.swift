import XCTest
@testable import Leaf

final class CacheCleanupTests: XCTestCase {
    func testDirectoryUsageDependsOnOpenFilesRatherThanRunningApp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        let nested = root.appendingPathComponent("cache/nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = nested.appendingPathComponent("data")
        try Data("cache".utf8).write(to: file)
        let other = root.appendingPathComponent("other")
        try Data("other".utf8).write(to: other)
        let outside = try FileHandle(forReadingFrom: other)
        defer { try? outside.close() }
        XCTAssertEqual(FileUsageProbe.treeStatus(of: root.appendingPathComponent("cache")), .idle)
        let handle = try FileHandle(forReadingFrom: file)
        XCTAssertEqual(FileUsageProbe.treeStatus(of: root.appendingPathComponent("cache")), .inUse)
        try handle.close()
        XCTAssertEqual(FileUsageProbe.treeStatus(of: root.appendingPathComponent("cache")), .idle)
    }

    func testRunningBrowsersDoNotBlockCacheReviewByProcessName() {
        let owner = CleanupRecipeOwner.chrome
        let recipe = CleanupRecipeCandidate(recipeID: "test", url: URL(fileURLWithPath: "/tmp/cache"),
            owner: owner, ownerActivity: .inactiveVerified, risk: .browserCache,
            recommendation: .recommended, size: 1, modifiedAt: nil, unreadableItemCount: 0,
            skippedSymbolicLinkCount: 0, requiresNetworkForRegeneration: true, reasonCodes: [], extensionID: nil, extensionVersion: nil)
        XCTAssertTrue(CleanupRecipeIntegration.activeURLs(details: [recipe.url: recipe], runningBundleIDs: ["com.google.Chrome"]).isEmpty)
    }

    func testPNPMVersionedStoreWithSymlinksCanBeManuallyReviewedAsWhole() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = home.appendingPathComponent("Library/pnpm/store/v11/files/00", isDirectory: true)
        let outside = home.appendingPathComponent("outside-target")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data("package".utf8).write(to: files.appendingPathComponent("package.bin"))
        try Data("target".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: files.appendingPathComponent("target-link"), withDestinationURL: outside)

        let scan = try CleanupRecipeScanner.scan(home: home,
            activityByOwnerID: [CleanupRecipeOwner.pnpm.id: .inactiveVerified],
            onlyRecipeID: "pnpm.versioned-store.v1")
        let recipe = try XCTUnwrap(scan.candidates.first)
        XCTAssertEqual(recipe.recommendation, .review)
        XCTAssertEqual(recipe.skippedSymbolicLinkCount, 1)
        XCTAssertEqual(recipe.unreadableItemCount, 0)
        XCTAssertTrue(recipe.isReviewable)
        let review = try CacheTreeReview.capture(recipe.url)
        XCTAssertEqual(review.size, recipe.size)
        XCTAssertTrue(CleanCandidate(url: recipe.url, category: "开发工具", size: recipe.size,
            modifiedAt: recipe.modifiedAt, isInUse: false, review: review, scanIssue: nil).canClean)
    }

    private let home = URL(fileURLWithPath: "/Users/leaf-test", isDirectory: true)

    private func candidate(_ path: String = "Library/Caches/com.apple.python") -> CleanCandidate {
        CleanCandidate(url: home.appendingPathComponent(path), category: "系统缓存", size: 4096,
                       modifiedAt: nil, isInUse: false,
                       review: CacheTreeReview(size: 4096, itemCount: 2, digest: Data()))
    }

    func testKnownRebuildableCacheIsRecommendedButActiveAndPartialAreNot() {
        var cache = candidate()
        XCTAssertNotNil(CleanRecommendation.reason(for: cache, recipe: nil, home: home))
        cache.isInUse = true
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: nil, home: home))
        cache.isInUse = false
        cache.scanIssue = "partial"
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: nil, home: home))
        cache.scanIssue = nil
        cache.review = nil
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: nil, home: home))
    }

    func testUnknownCacheAndMatchingNameOutsideCacheRootStayOptIn() {
        XCTAssertNil(CleanRecommendation.reason(for: candidate("Library/Caches/unknown-data"), recipe: nil, home: home))
        XCTAssertNil(CleanRecommendation.reason(for: candidate("Documents/com.apple.python"), recipe: nil, home: home))
    }

    func testUpdaterCacheIsIndependentOfTheRunningApp() {
        let cache = candidate("Library/Caches/com.todesktop.230313mzl4w4u92.ShipIt")
        let owner = CleanRecommendation.owner(for: cache, home: home)
        XCTAssertNotNil(owner)
        XCTAssertTrue(owner?.bundleIDs.isEmpty == true)
        XCTAssertTrue(owner?.processNames.contains("ShipIt") == true)
        XCTAssertNotNil(CleanRecommendation.reason(for: cache, recipe: nil, home: home))
        let livePath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/com.todesktop.230313mzl4w4u92.ShipIt")
        XCTAssertFalse(CacheApplicationOwnership.matches(livePath, bundleID: "com.todesktop.230313mzl4w4u92", name: "Cursor"))
        XCTAssertTrue(CacheApplicationOwnership.matches(livePath, bundleID: "", name: "ShipIt"))
        XCTAssertNil(CleanRecommendation.updaterOwner(for: home.appendingPathComponent("Documents/com.todesktop.230313mzl4w4u92.ShipIt"), home: home))
    }

    func testLocalRecipeIsRecommendedButDownloadsAndUnverifiedOwnersAreNot() {
        let cache = candidate("Library/Application Support/Code/Cache")
        func recipe(activity: CleanupOwnerActivity = .inactiveVerified, network: Bool = false,
                    risk: CleanupRecipeCandidate.Risk = .rebuildCache) -> CleanupRecipeCandidate {
            CleanupRecipeCandidate(recipeID: "vscode.cache.v1", url: cache.url, owner: .vscode,
                ownerActivity: activity, risk: risk, recommendation: .review, size: cache.size,
                modifiedAt: nil, unreadableItemCount: 0, skippedSymbolicLinkCount: 0,
                requiresNetworkForRegeneration: network, reasonCodes: [], extensionID: nil, extensionVersion: nil)
        }
        XCTAssertNotNil(CleanRecommendation.reason(for: cache, recipe: recipe(), home: home))
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: recipe(activity: .unknown), home: home))
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: recipe(activity: .active), home: home))
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: recipe(network: true), home: home))
        XCTAssertNil(CleanRecommendation.reason(for: cache, recipe: recipe(risk: .sharedPackageStore), home: home))
    }

    func testSummaryCountsOnlySuccessfullyMovedBytes() {
        let url = home.appendingPathComponent("cache")
        let summary = CacheCleanupSummary(results: [
            .init(url: url, bytes: 1024, outcome: .moved),
            .init(url: url, bytes: 2048, outcome: .moved),
            .init(url: url, bytes: 9999, outcome: .failed),
            .init(url: url, bytes: 9999, outcome: .active),
            .init(url: url, bytes: 9999, outcome: .cancelled)
        ])
        XCTAssertEqual(summary.movedBytes, 3072)
        XCTAssertEqual(summary.movedCount, 2)
        XCTAssertEqual(summary.untouchedCount, 3)
        XCTAssertTrue(summary.wasCancelled)
    }

    func testSummaryHandlesNoSuccessAndLargeSizes() {
        let url = home.appendingPathComponent("cache")
        XCTAssertEqual(CacheCleanupSummary(results: []).movedBytes, 0)
        XCTAssertEqual(CacheCleanupSummary(results: [.init(url: url, bytes: 10, outcome: .changed)]).movedCount, 0)
        let summary = CacheCleanupSummary(results: [
            .init(url: url, bytes: Int64.max, outcome: .moved),
            .init(url: url, bytes: 1, outcome: .moved)
        ])
        XCTAssertEqual(summary.movedBytes, Int64.max)
    }
}
