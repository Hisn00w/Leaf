import AppKit
import Combine
import Foundation
import SwiftUI

// Independent, read-only update adapters. These do not download, replace or launch app bundles.
// Mole evidence also identifies HomebrewFormulaUpdater and SignedBundleUpdater; installation
// and signed bundle replacement remain separate, unimplemented adapters here.
enum ApplicationUpdateSource: String, CaseIterable, Identifiable {
    case sparkle, appStore, electron, homebrew, unknown
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .sparkle: return "Sparkle"
        case .appStore: return "App Store"
        case .electron: return "Electron"
        case .homebrew: return "Homebrew"
        case .unknown: return updateText("未知来源", "Unknown source")
        }
    }
}

struct ApplicationUpdateMetadata {
    let source: ApplicationUpdateSource
    let feed: URL?
    let build: String?
    let displayVersion: String?

    static func read(_ app: AppRecord) -> Self {
        let contents = app.url.appendingPathComponent("Contents", isDirectory: true)
        let infoURL = contents.appendingPathComponent("Info.plist")
        let info = (try? Data(contentsOf: infoURL)).flatMap {
            (try? PropertyListSerialization.propertyList(from: $0, format: nil)) as? [String: Any]
        } ?? [:]
        let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:))
        let source: ApplicationUpdateSource
        if FileManager.default.fileExists(atPath: contents.appendingPathComponent("_MASReceipt/receipt").path) {
            source = .appStore
        } else if app.updateSource.localizedCaseInsensitiveContains("homebrew") {
            source = .homebrew
        } else if info["SUFeedURL"] is String {
            source = .sparkle
        } else if FileManager.default.fileExists(atPath: contents.appendingPathComponent("Frameworks/Electron Framework.framework").path) || app.updateSource.localizedCaseInsensitiveContains("electron") {
            source = .electron
        } else {
            source = .unknown
        }
        return Self(source: source, feed: feed, build: info["CFBundleVersion"] as? String,
                    displayVersion: info["CFBundleShortVersionString"] as? String ?? app.version)
    }
}

struct SparkleUpdateRelease {
    let build: String
    let displayVersion: String
    let releaseNotes: URL?
    let downloadPage: URL?
}

enum ApplicationUpdateResult {
    case unchecked, checking, cancelled
    case available(SparkleUpdateRelease)
    case current(build: String)
    case appStore, unsupported(ApplicationUpdateSource)
    case failed(Error)
}

private enum AppcastError: LocalizedError {
    case insecureURL, http(Int), oversized, malformed, missingBuild, noCompatibleRelease
    @MainActor var localizedMessage: String {
        let chinese: String
        switch self {
        case .insecureURL: chinese = "更新源必须是无嵌入凭据的 HTTPS 地址。"
        case .http(let status): chinese = "更新源 HTTP 状态码：\(status)。"
        case .oversized: chinese = "更新源超过 4 MiB 限制。"
        case .malformed: chinese = "更新源 XML 无效或包含禁止的文档类型声明。"
        case .missingBuild: chinese = "本机应用缺少 CFBundleVersion，无法比较构建版本。"
        case .noCompatibleRelease: chinese = "没有适用于当前架构与系统的受支持稳定 macOS 完整版本。"
        }
        return updateText(chinese, errorDescription ?? "Appcast error")
    }

    var errorDescription: String? {
        // Error descriptions remain concrete; UI supplies the localized "Check failed" prefix.
        switch self {
        case .insecureURL: return "A credential-free HTTPS appcast URL is required."
        case .http(let status): return "Appcast HTTP status: \(status)."
        case .oversized: return "Appcast exceeds the 4 MiB limit."
        case .malformed: return "Appcast XML is invalid or contains a prohibited document type."
        case .missingBuild: return "The installed app has no CFBundleVersion; build comparison is unavailable."
        case .noCompatibleRelease: return "No supported stable, non-delta macOS release matches this architecture and OS."
        }
    }
}

private final class SecureAppcastRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(AppcastReader.safeHTTPS) == true ? request : nil)
    }
}

private enum AppcastReader {
    static let maximumBytes = 4 * 1024 * 1024
    static func safeHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    static func check(_ metadata: ApplicationUpdateMetadata) async throws -> ApplicationUpdateResult {
        guard let url = metadata.feed, safeHTTPS(url) else { throw AppcastError.insecureURL }
        guard let installedBuild = metadata.build, !installedBuild.isEmpty else { throw AppcastError.missingBuild }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 35
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: SecureAppcastRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("application/rss+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AppcastError.malformed }
        guard (200...299).contains(http.statusCode) else { throw AppcastError.http(http.statusCode) }
        guard let finalURL = http.url, safeHTTPS(finalURL) else { throw AppcastError.insecureURL }
        guard response.expectedContentLength <= Int64(maximumBytes) else { throw AppcastError.oversized }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < maximumBytes else { throw AppcastError.oversized }
            data.append(byte)
        }
        // XMLParser never resolves external entities; reject DTD declarations as an extra bound.
        guard let xml = String(data: data, encoding: .utf8),
              !xml.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !xml.localizedCaseInsensitiveContains("<!ENTITY") else { throw AppcastError.malformed }
        let reader = AppcastParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), !reader.invalid else { throw AppcastError.malformed }
        let candidates = reader.items.filter { $0.isCompatible }
        guard let newest = candidates.max(by: { compareVersions($0.build, $1.build) == .orderedAscending }) else {
            throw AppcastError.noCompatibleRelease
        }
        if compareVersions(newest.build, installedBuild) == .orderedDescending {
            return .available(SparkleUpdateRelease(build: newest.build,
                displayVersion: newest.shortVersion.isEmpty ? newest.build : newest.shortVersion,
                releaseNotes: newest.notes.flatMap { safeHTTPS($0) ? $0 : nil },
                downloadPage: newest.page.flatMap { safeHTTPS($0) ? $0 : nil }))
        }
        return .current(build: installedBuild)
    }

    static func compareVersions(_ left: String, _ right: String) -> ComparisonResult {
        left.compare(right, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

private struct AppcastItem {
    var build = ""
    var shortVersion = ""
    var minimumOS = ""
    var maximumOS = ""
    var architecture = ""
    var operatingSystem = ""
    var channel = ""
    var delta = false
    var hasEnclosure = false
    var notes: URL?
    var page: URL?

    var isCompatible: Bool {
        guard hasEnclosure, !build.isEmpty, !delta, channel.isEmpty || channel == "stable",
              operatingSystem.isEmpty || ["macos", "macosx", "osx"].contains(operatingSystem.lowercased()) else { return false }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let current = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        if !minimumOS.isEmpty && AppcastReader.compareVersions(current, minimumOS) == .orderedAscending { return false }
        if !maximumOS.isEmpty && AppcastReader.compareVersions(current, maximumOS) == .orderedDescending { return false }
        if architecture.isEmpty || architecture == "universal" { return true }
        #if arch(arm64)
        let supported = ["arm64", "aarch64"]
        #else
        let supported = ["x86_64", "x64"]
        #endif
        let advertised = architecture.lowercased().split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" }).map(String.init)
        return advertised.contains(where: supported.contains)
    }
}

private final class AppcastParser: NSObject, XMLParserDelegate {
    var items: [AppcastItem] = []
    var invalid = false
    private var item: AppcastItem?
    private var enclosures: [AppcastItem] = []
    private var stack: [String] = []
    private var texts: [String] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributesDict: [String: String] = [:]) {
        let name = (qName ?? elementName).components(separatedBy: ":").last ?? elementName
        stack.append(name)
        texts.append("")
        if stack.count > 32 || items.count > 5_000 { invalid = true; parser.abortParsing(); return }
        if name == "item" { item = AppcastItem(); enclosures = [] }
        guard item != nil, name == "enclosure", !stack.contains("deltas") else { return }
        guard enclosures.count < 128 else { invalid = true; parser.abortParsing(); return }
        guard let enclosureURL = attributesDict["url"].flatMap(URL.init(string:)),
              AppcastReader.safeHTTPS(enclosureURL) else { return }
        var enclosure = AppcastItem()
        enclosure.hasEnclosure = true
        enclosure.build = attributesDict["sparkle:version"] ?? ""
        enclosure.shortVersion = attributesDict["sparkle:shortVersionString"] ?? ""
        enclosure.delta = attributesDict["sparkle:deltaFrom"] != nil
        enclosure.architecture = attributesDict["sparkle:arch"] ?? ""
        enclosure.operatingSystem = attributesDict["sparkle:os"] ?? ""
        enclosure.minimumOS = attributesDict["sparkle:minimumSystemVersion"] ?? ""
        enclosure.maximumOS = attributesDict["sparkle:maximumSystemVersion"] ?? ""
        enclosures.append(enclosure)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !texts.isEmpty { texts[texts.count - 1].append(string) }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let value = String(data: CDATABlock, encoding: .utf8), !texts.isEmpty { texts[texts.count - 1].append(value) }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let name = stack.popLast(), let raw = texts.popLast() else { return }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard item != nil, !stack.contains("deltas") else { return }
        switch name {
        case "version": item!.build = value
        case "shortVersionString": item!.shortVersion = value
        case "minimumSystemVersion": item!.minimumOS = value
        case "maximumSystemVersion": item!.maximumOS = value
        case "channel": item!.channel = value.lowercased()
        case "releaseNotesLink": item!.notes = URL(string: value)
        case "link": item!.page = URL(string: value)
        case "item":
            for var enclosure in enclosures {
                if enclosure.build.isEmpty { enclosure.build = item!.build }
                if enclosure.shortVersion.isEmpty { enclosure.shortVersion = item!.shortVersion }
                if enclosure.minimumOS.isEmpty { enclosure.minimumOS = item!.minimumOS }
                if enclosure.maximumOS.isEmpty { enclosure.maximumOS = item!.maximumOS }
                enclosure.channel = item!.channel
                enclosure.notes = item!.notes
                enclosure.page = item!.page
                items.append(enclosure)
            }
            item = nil
            enclosures = []
        default: break
        }
    }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { nil }
}

@MainActor
final class ApplicationUpdateChecker: ObservableObject {
    @Published private(set) var results: [String: ApplicationUpdateResult] = [:]
    @Published private(set) var isChecking = false
    @Published private(set) var checkedAt: Date?
    private var task: Task<Void, Never>?
    private var generation = UUID()

    func check(apps: [AppRecord], sources: Set<ApplicationUpdateSource>) {
        cancel()
        let current = UUID()
        generation = current
        isChecking = true
        checkedAt = nil
        results = [:]
        task = Task { [weak self] in
            for app in apps {
                guard !Task.isCancelled, let self, self.generation == current else { return }
                let metadata = ApplicationUpdateMetadata.read(app)
                guard sources.contains(metadata.source) else { continue }
                self.results[app.id] = .checking
                let result: ApplicationUpdateResult
                switch metadata.source {
                case .sparkle:
                    do { result = try await AppcastReader.check(metadata) }
                    catch is CancellationError { result = .cancelled }
                    catch { result = Task.isCancelled ? .cancelled : .failed(error) }
                case .appStore: result = .appStore
                case .electron, .unknown, .homebrew: result = .unsupported(metadata.source)
                }
                guard !Task.isCancelled, self.generation == current else { return }
                self.results[app.id] = result
            }
            guard let self, self.generation == current else { return }
            self.isChecking = false
            self.checkedAt = Date()
            self.task = nil
        }
    }

    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        isChecking = false
        let pending = results.compactMap { key, value -> String? in
            if case .checking = value { return key }; return nil
        }
        for key in pending { results[key] = .cancelled }
    }
    deinit { task?.cancel() }
}

@MainActor
private func updateText(_ chinese: String, _ english: String) -> String {
    LanguageStore.shared.code.hasPrefix("zh") ? chinese : english
}

/// Embed in SoftwarePage's updates section. Homebrew installation stays in the parent.
struct ApplicationUpdatesView: View {
    let apps: [AppRecord]
    @EnvironmentObject private var language: LanguageStore
    @StateObject private var checker = ApplicationUpdateChecker()
    @State private var selectedSources: Set<ApplicationUpdateSource> = [.sparkle, .appStore]

    private var displayedApps: [AppRecord] {
        apps.filter { selectedSources.contains(ApplicationUpdateMetadata.read($0).source) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(updateText("应用更新", "App updates"), systemImage: "app.badge").font(.system(size: 15, weight: .semibold))
            Text(updateText("Sparkle 检查兼容的稳定版本；App Store 通过其更新页操作。这里不会下载或安装更新。", "Sparkle checks compatible stable releases; App Store uses its Updates page. This panel does not download or install updates."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(ApplicationUpdateSource.allCases.filter { $0 != .homebrew }) { source in
                    Toggle(source.title, isOn: Binding(get: { selectedSources.contains(source) }, set: {
                        if $0 { selectedSources.insert(source) } else { selectedSources.remove(source) }
                    })).toggleStyle(.checkbox).disabled(checker.isChecking)
                }
                Spacer()
                if checker.isChecking {
                    ProgressView().controlSize(.small)
                    Button(updateText("取消", "Cancel")) { checker.cancel() }
                } else {
                    Button(updateText("检查所选来源", "Check selected sources")) { checker.check(apps: apps, sources: selectedSources) }
                        .disabled(selectedSources.isEmpty || displayedApps.isEmpty)
                }
            }
            if let date = checker.checkedAt {
                Text(updateText("检查完成：", "Check completed: ") + date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
            if displayedApps.isEmpty {
                Text(updateText("所选来源没有应用。Homebrew 更新由上方的 Homebrew 面板处理。", "No applications in the selected sources. Homebrew updates are handled by the separate Homebrew panel."))
                    .foregroundStyle(.secondary)
            }
            if !displayedApps.isEmpty {
                List {
                    ForEach(displayedApps) { app in
                        HStack(alignment: .top, spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 30, height: 30).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(app.name).font(.system(size: 13, weight: .medium))
                                    Text(ApplicationUpdateMetadata.read(app).source.title).font(.system(size: 10)).foregroundStyle(.secondary)
                                    Spacer()
                                    Text(app.version ?? "—").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                resultView(checker.results[app.id] ?? .unchecked, app: app).font(.system(size: 11))
                            }
                        }.padding(.vertical, 8).listRowBackground(Color.clear)
                    }
                }.listStyle(.plain).buttonStyle(.borderless).scrollContentBackground(.hidden).frame(height: 300)
            }

        }
        .id(language.code)
        .onDisappear { checker.cancel() }
    }

    @ViewBuilder private func resultView(_ result: ApplicationUpdateResult, app: AppRecord) -> some View {
        switch result {
        case .unchecked:
            Text(updateText("尚未检查", "Not checked")).foregroundStyle(.secondary)
        case .checking:
            Text(updateText("正在读取更新源…", "Reading update feed…"))
        case .cancelled:
            Text(updateText("已取消", "Cancelled")).foregroundStyle(.secondary)
        case .current(let build):
            Text(updateText("此更新源没有更高的兼容版本；本机构建号：", "No newer compatible release in this feed; installed build: ") + build)
        case .available(let release):
            Text(updateText("可用版本：", "Available: ") + release.displayVersion + " (" + release.build + ")")
            HStack {
                if let notes = release.releaseNotes { Link(updateText("发行说明（外部页面）", "Release notes (external page)"), destination: notes) }
                if let page = release.downloadPage { Link(updateText("下载页面（外部页面）", "Download page (external page)"), destination: page) }
                if release.releaseNotes == nil && release.downloadPage == nil {
                    Text(updateText("更新源未提供安全的说明或下载页面；请在原应用内更新。", "The feed provides no secure notes or download page; update inside the original app."))
                }
            }.font(.caption)
            Text(updateText("仅检查到更新，尚未安装。", "Update detected; not installed.")).font(.caption).foregroundStyle(.secondary)
        case .appStore:
            HStack {
                Text(updateText("需由 App Store 确认更新状态。", "App Store must confirm update availability."))
                Button(updateText("打开 App Store 更新页", "Open App Store Updates")) {
                    if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
                }
            }
        case .unsupported(let source):
            Text(source == .electron
                 ? updateText("尚未支持该 Electron 应用的专属更新协议；请在原应用内检查。", "This Electron app's update protocol is not supported; check inside the app.")
                 : source == .homebrew
                 ? updateText("请使用 Homebrew 更新面板。", "Use the Homebrew updates panel.")
                 : updateText("无法识别更新协议；不能确认是否为最新版本。", "Update protocol is unknown; current-version status cannot be confirmed."))
                .foregroundStyle(.secondary)
        case .failed(let error):
            Text(updateText("检查失败：", "Check failed: ") + ((error as? AppcastError)?.localizedMessage ?? error.localizedDescription)).foregroundStyle(.orange)
        }
    }
}
