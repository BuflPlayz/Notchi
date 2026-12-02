import AppKit
import SwiftUI

/// Where the Now Playing visualizer and progress bar take their color from.
enum MediaColorSource: String, CaseIterable, Identifiable, Sendable {
    /// The most vivid hue in the album artwork.
    case artwork
    /// The playing app's icon color: Spotify green, Music red.
    case app
    case white
    /// A color picked in Settings.
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .artwork: "Album Art"
        case .app: "Playing App"
        case .white: "White"
        case .custom: "Custom"
        }
    }

    /// The color for this source, given what's known about the music playing. Artwork and app
    /// fall back to white when they have no vivid color (grayscale artwork, a monochrome icon).
    func color(artworkAccent: RGB?, appAccent: RGB?, custom: RGB) -> Color {
        let rgb: RGB? = switch self {
        case .artwork: artworkAccent
        case .app: appAccent
        case .white: nil
        case .custom: custom
        }
        return rgb?.color ?? Theme.primary
    }
}

extension RGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// Parses "#RRGGBB" (the # is optional).
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// "#RRGGBB", for storing in UserDefaults.
    var hex: String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// The color in sRGB, or nil if it can't be converted (pattern colors).
    init?(_ color: Color) {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent))
    }
}

/// The accent of each app's icon, worked out once per app.
@MainActor
enum AppIconAccent {
    private static var cache: [String: RGB?] = [:]

    static func accent(forBundleID bundleID: String?) -> RGB? {
        guard let bundleID else { return nil }
        if let cached = cache[bundleID] { return cached }
        var accent: RGB?
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            var rect = CGRect(x: 0, y: 0, width: 64, height: 64)
            if let image = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                accent = ArtworkPalette.accent(from: image)
            }
        }
        cache[bundleID] = accent
        return accent
    }
}
