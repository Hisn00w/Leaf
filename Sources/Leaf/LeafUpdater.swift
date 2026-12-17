import Sparkle
import SwiftUI

@MainActor
final class LeafUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = LeafUpdater()
    private var controller: SPUStandardUpdaterController?

    @Published private(set) var automatic = false
    @Published private(set) var canCheck = false

    func start() {
        guard controller == nil, Bundle.main.bundleIdentifier == "com.leaf.mac",
              Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let service = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = service
        service.startUpdater()
        service.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        service.updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
    }

    func setAutomatic(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }

    @Published private(set) var status: String?

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        status = "发现新版本"
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if let failure = error as NSError? {
            status = failure.domain == SUSparkleErrorDomain && failure.code == 1001
                ? "暂无可用更新" : "检查更新失败"
        } else {
            status = nil
        }
    }

    func check() {
        guard canCheck else { return }
        status = "正在检查更新…"
        controller?.checkForUpdates(nil)
    }
}
