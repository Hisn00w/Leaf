import AppKit
import Foundation
import SwiftUI

@MainActor
struct IconArtwork: View {
    var body: some View {
        ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 224, style: .continuous).fill(.white)
            Image(systemName: "leaf.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color(red: 0.24, green: 0.42, blue: 0.29))
                .frame(width: 544, height: 496)
                .offset(y: 8)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
func renderIcon(to output: URL) throws {
    let renderer = ImageRenderer(content: IconArtwork())
    renderer.scale = 1
    renderer.isOpaque = false
    guard let cgImage = renderer.cgImage else {
        throw NSError(domain: "LeafIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not render the app icon."])
    }
    let bitmap = NSBitmapImageRep(cgImage: cgImage)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "LeafIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not encode the app icon."])
    }
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: output, options: .atomic)
}

guard CommandLine.arguments.count > 1 else {
    fputs("usage: generate-app-icon.swift OUTPUT.png\n", stderr)
    exit(2)
}

try await MainActor.run {
    try renderIcon(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}

