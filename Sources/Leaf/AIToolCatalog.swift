import Foundation

/// Known app identities and storage locations. Only generated cache leaves are
/// removable; app data roots may contain credentials, databases, or user work.
struct AIToolDefinition {
    let name: String
    let supportDirectories: [String]
    let cacheIdentifiers: [String]
    let processNames: [String]
    let processPathMarkers: [String]
    let protectedDirectories: [String]
    let cacheDirectories: [String]

    init(_ name: String, supportDirectories: [String] = [], cacheIdentifiers: [String],
         processNames: [String], processPathMarkers: [String],
         protectedDirectories: [String] = [], cacheDirectories: [String] = []) {
        self.name = name
        self.supportDirectories = supportDirectories
        self.cacheIdentifiers = cacheIdentifiers
        self.processNames = processNames
        self.processPathMarkers = processPathMarkers
        self.protectedDirectories = protectedDirectories
        self.cacheDirectories = cacheDirectories
    }
}

enum AIToolCatalog {
    // Go is an OpenCode provider subscription and uses OpenCode's local store.
    static let additionalTools: [AIToolDefinition] = [
        AIToolDefinition("OpenCode",
            supportDirectories: ["ai.opencode.desktop", "ai.opencode.desktop.dev", "OpenCode"],
            cacheIdentifiers: ["opencode", "ai.opencode.desktop", "@opencodedesktop-updater"],
            processNames: ["opencode", "opencode-cli", "opencode-desktop"],
            processPathMarkers: ["/opencode.app/", "/opencode dev.app/", "/ai.opencode.desktop/", "/.cache/opencode/"],
            protectedDirectories: [".local/share/opencode", ".local/state/opencode"],
            cacheDirectories: [".cache/opencode"]),
        AIToolDefinition("Kiro",
            supportDirectories: ["Kiro", "Kiro - Insiders"],
            cacheIdentifiers: ["kiro", "dev.kiro.desktop"],
            processNames: ["kiro", "kiro-cli", "kiro-cli-chat", "kiro-cli-term"],
            processPathMarkers: ["/kiro.app/", "/kiro - insiders.app/"],
            protectedDirectories: [".kiro", "Library/Application Support/Kiro/User/workspaceStorage"]),
        AIToolDefinition("Gemini CLI",
            cacheIdentifiers: [],
            processNames: ["gemini", "gemini-cli"],
            processPathMarkers: ["/@google/gemini-cli/"],
            protectedDirectories: [".gemini/tmp", ".gemini/history"]),
        AIToolDefinition("Windsurf",
            supportDirectories: ["Windsurf", "Windsurf - Next"],
            cacheIdentifiers: ["windsurf", "com.exafunction.windsurf", "com.codeium.windsurf"],
            processNames: ["windsurf"],
            processPathMarkers: ["/windsurf.app/", "/windsurf - next.app/", "/.codeium/windsurf/"],
            protectedDirectories: [".codeium/windsurf"]),
        AIToolDefinition("Cherry Studio",
            supportDirectories: ["CherryStudio", "CherryStudioDev", "Cherry Studio"],
            cacheIdentifiers: ["cherrystudio", "cherry-studio", "com.kangfenmao.cherry-studio"],
            processNames: ["cherrystudio", "cherry studio"],
            processPathMarkers: ["/cherry studio.app/", "/cherrystudio.app/"]),
        AIToolDefinition("LM Studio",
            supportDirectories: ["LM Studio", "lm-studio"],
            cacheIdentifiers: ["lm-studio", "lmstudio", "com.lmstudio.app"],
            processNames: ["lm studio", "lm-studio", "lms", "llmster"],
            processPathMarkers: ["/lm studio.app/", "/.lmstudio/bin/"]),
        AIToolDefinition("Jan",
            supportDirectories: ["Jan", "jan", "ai.jan.app"],
            cacheIdentifiers: ["jan", "ai.jan.app"],
            processNames: ["jan", "jan-server"],
            processPathMarkers: ["/jan.app/"]),
        AIToolDefinition("Chatbox",
            supportDirectories: ["Chatbox", "xyz.chatboxapp.ce", "xyz.chatboxapp.app"],
            cacheIdentifiers: ["chatbox", "xyz.chatboxapp.ce", "xyz.chatboxapp.app"],
            processNames: ["chatbox", "xyz.chatboxapp.ce"],
            processPathMarkers: ["/chatbox.app/"])
    ]

    static let generatedCacheLeaves = [
        "Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache",
        "GPUPersistentCache", "GraphiteDawnCache", "CachedData", "compile-cache",
        "Shared Dictionary/cache", "Service Worker/ScriptCache"
    ]

    static func toolName(forCacheDirectory directory: String) -> String? {
        let value = directory.lowercased()
        return additionalTools.first { tool in
            tool.cacheIdentifiers.contains { identifier in
                let alias = identifier.lowercased()
                return value == alias || value.hasPrefix(alias + ".")
                    || value == alias + "-updater"
            }
        }?.name
    }

    static func activeTools(processName: String, executablePath: String) -> Set<String> {
        let name = processName.lowercased()
        let path = executablePath.lowercased()
        return Set(additionalTools.filter { tool in
            tool.processNames.contains { name == $0 || name.hasPrefix($0 + " helper") }
                || tool.processPathMarkers.contains(where: path.contains)
        }.map(\.name))
    }
}
