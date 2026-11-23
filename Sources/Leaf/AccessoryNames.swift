import AppKit
import Combine
import CryptoKit
import Foundation

enum AccessoryNameStore {
    static let storageKey = "leaf.accessoryNames"
    static let maximumLength = 40

    static func load(defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
    }

    static func save(_ names: [String: String], defaults: UserDefaults = .standard) {
        defaults.set(names, forKey: storageKey)
    }

    static func rename(_ accessory: AccessoryBattery, to name: String?, in names: [String: String]) -> [String: String] {
        var updated = names
        guard let name else {
            updated.removeValue(forKey: accessory.id)
            return updated
        }
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= maximumLength else { return names }
        if value == accessory.name { updated.removeValue(forKey: accessory.id) }
        else { updated[accessory.id] = value }
        return updated
    }
}

struct AccessoryProductImageVariant: Identifiable, Equatable, Sendable {
    let title: String
    let imageResource: String

    var id: String { imageResource }
}

struct AccessoryProductArtwork: Equatable, Sendable {
    let modelName: String
    let defaultImageResource: String
    let variants: [AccessoryProductImageVariant]
}

enum AccessoryDeviceCatalog {
    static func modelName(vendorID: Int, productID: Int) -> String? {
        guard vendorID == 0x3854, productID == 0x0302 || productID == 0x0201 else { return nil }
        return "MelGeek HORUS"
    }

    static func shouldReadInterface(vendorID: Int, productID: Int, usagePage: Int, usage: Int) -> Bool {
        guard modelName(vendorID: vendorID, productID: productID) != nil else { return true }
        return usagePage == 0xFF60 && usage == 0x61
    }
}

enum AccessoryProductCatalog {
    /// The model name comes from the peripheral's HID++ device-name feature or
    /// the system's own Product field. Only models with a matching supplied
    /// product image are listed here; unknown devices keep the generic icon.
    static func artwork(for modelName: String?) -> AccessoryProductArtwork? {
        guard let modelName else { return nil }
        let normalized = modelName
            .uppercased()
            .replacingOccurrences(of: "™", with: "")
            .replacingOccurrences(of: "®", with: "")

        if normalized.contains("HORUS") {
            return AccessoryProductArtwork(
                modelName: "MelGeek HORUS",
                defaultImageResource: "melgeek-horus-white",
                variants: [
                    .init(title: "白色", imageResource: "melgeek-horus-white")
                ]
            )
        }
        if normalized.contains("PRO 2 LIGHTSPEED") {
            return AccessoryProductArtwork(
                modelName: "PRO 2 LIGHTSPEED",
                defaultImageResource: "logitech-pro-2-lightspeed-black",
                variants: [
                    .init(title: "黑色", imageResource: "logitech-pro-2-lightspeed-black"),
                    .init(title: "白色", imageResource: "logitech-pro-2-lightspeed-white"),
                    .init(title: "粉色", imageResource: "logitech-pro-2-lightspeed-pink")
                ]
            )
        }
        if normalized.contains("PRO X SUPERLIGHT 2") { return nil }
        if normalized.contains("PRO X SUPERLIGHT") {
            return AccessoryProductArtwork(
                modelName: "PRO X SUPERLIGHT",
                defaultImageResource: "logitech-pro-x-superlight-black",
                variants: [
                    .init(title: "黑色", imageResource: "logitech-pro-x-superlight-black"),
                    .init(title: "白色", imageResource: "logitech-pro-x-superlight-white"),
                    .init(title: "粉色", imageResource: "logitech-pro-x-superlight-pink"),
                    .init(title: "红色", imageResource: "logitech-pro-x-superlight-red"),
                    .init(title: "黄色", imageResource: "logitech-pro-x-superlight-yellow")
                ]
            )
        }
        return nil
    }

    /// Use a color only when the peripheral's reported name explicitly
    /// includes one. Most Logitech devices report the model but not the shell
    /// finish, so those use the supplied black image as the safe default.
    static func detectedVariantID(for modelName: String?) -> String? {
        guard let artwork = artwork(for: modelName), let modelName else { return nil }
        let normalized = modelName.uppercased()
        let colorHints: [(title: String, terms: [String])] = [
            ("黑色", ["BLACK", "GRAPHITE", "ONYX", "黑色", "黑款"]),
            ("白色", ["WHITE", "SNOW", "白色", "白款"]),
            ("粉色", ["PINK", "ROSE", "粉色", "粉紅", "粉红"]),
            ("红色", ["RED", "红色", "紅色"]),
            ("黄色", ["YELLOW", "黄", "黃"])
        ]

        for hint in colorHints where hint.terms.contains(where: { normalized.contains($0) }) {
            if let variant = artwork.variants.first(where: { $0.title == hint.title }) {
                return variant.id
            }
        }
        return nil
    }

    static func displayVariantID(for modelName: String?, selectedVariantID: String?) -> String? {
        guard let artwork = artwork(for: modelName) else { return nil }
        if let selectedVariantID,
           artwork.variants.contains(where: { $0.id == selectedVariantID }) {
            return selectedVariantID
        }
        return detectedVariantID(for: modelName) ?? artwork.defaultImageResource
    }
}

/// User-selected accessory images are copied into Application Support so
/// they remain available after the original file is moved or deleted.
@MainActor
final class AccessoryImageStore: ObservableObject {
    static let shared = AccessoryImageStore()

    @Published private(set) var revision = 0
    private let selectedVariantsKey = "leaf.accessoryImageVariants"
    private var selectedVariants: [String: String]

    private static var imageDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Leaf/AccessoryImages", isDirectory: true)
    }

    private init() {
        selectedVariants = UserDefaults.standard.dictionary(forKey: selectedVariantsKey) as? [String: String] ?? [:]
    }

    func selectedVariant(for accessoryID: String) -> String? {
        selectedVariants[accessoryID]
    }

    func selectVariant(_ variantID: String, for accessoryID: String) {
        selectedVariants[accessoryID] = variantID
        UserDefaults.standard.set(selectedVariants, forKey: selectedVariantsKey)
        revision &+= 1
    }

    func image(for accessoryID: String) -> NSImage? {
        guard let url = imageURL(for: accessoryID) else { return nil }
        return ThumbnailImageCache.image(at: url)
    }

    func hasCustomImage(for accessoryID: String) -> Bool {
        guard let url = imageURL(for: accessoryID) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    @discardableResult
    func save(_ image: NSImage, for accessoryID: String) -> Bool {
        guard let directory = Self.imageDirectory,
              let url = imageURL(for: accessoryID) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let square = AdapterProfileStore.square(image, side: 512)
            guard let tiff = square.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else { return false }
            try png.write(to: url, options: .atomic)
            revision &+= 1
            return true
        } catch {
            return false
        }
    }

    func removeImage(for accessoryID: String) {
        guard let url = imageURL(for: accessoryID), hasCustomImage(for: accessoryID) else { return }
        try? FileManager.default.removeItem(at: url)
        revision &+= 1
    }

    private func imageURL(for accessoryID: String) -> URL? {
        guard let directory = Self.imageDirectory else { return nil }
        let digest = SHA256.hash(data: Data(accessoryID.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appendingPathComponent("\(digest).png")
    }
}
