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

    /// The color for this source, or nil for white. Artwork and app fall back to white when they
    /// have no vivid color (grayscale artwork, a monochrome icon).
    func rgb(artworkAccent: RGB?, appAccent: RGB?, custom: RGB) -> RGB? {
        switch self {
        case .artwork: artworkAccent
        case .app: appAccent
        case .white: nil
        case .custom: custom
        }
    }

    /// The visualizer's and progress bar's color.
    func color(artworkAccent: RGB?, appAccent: RGB?, custom: RGB) -> Color {
        rgb(artworkAccent: artworkAccent, appAccent: appAccent, custom: custom)?.color ?? Theme.primary
    }

    /// How the album art follows the color: its own colors for Album Art, gray for white, and
    /// shades of the color otherwise.
    func artworkTint(artworkAccent: RGB?, appAccent: RGB?, custom: RGB) -> ArtworkTint {
        if self == .artwork { return .original }
        return rgb(artworkAccent: artworkAccent, appAccent: appAccent, custom: custom).map(ArtworkTint.shades) ?? .gray
    }

    /// Colors offered as swatches for Custom, Apple's system colors on dark.
    static let presets = ["#FF375F", "#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#63E6E2", "#64D2FF", "#0A84FF", "#5E5CE6", "#BF5AF2"]
}

/// A filter on the album art: grayscale it, then multiply by a color, so its lights take the
/// color and its shadows stay dark. Both always apply (at no-op values for the original), so
/// changing the setting animates.
struct ArtworkTint: Equatable {
    var grayscale: Double
    var multiply: Color

    static let original = ArtworkTint(grayscale: 0, multiply: .white)
    static let gray = ArtworkTint(grayscale: 1, multiply: .white)
    static func shades(of rgb: RGB) -> ArtworkTint {
        // Lifted toward white a little, so dark colors still leave the art readable.
        let lifted = RGB(red: 0.25 + 0.75 * rgb.red, green: 0.25 + 0.75 * rgb.green, blue: 0.25 + 0.75 * rgb.blue)
        return ArtworkTint(grayscale: 1, multiply: lifted.color)
    }
}

extension View {
    func artworkTint(_ tint: ArtworkTint) -> some View {
        grayscale(tint.grayscale).colorMultiply(tint.multiply)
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
    init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent))
    }
}

/// Opens the system color panel for the custom color and stores what's picked.
///
/// Not SwiftUI's `ColorPicker`: its color well only hears from the panel while it stays the active
/// well, which it doesn't in Notchi's Settings (an agent app's window), so picks never arrived.
/// Here the panel reports straight to this object.
@MainActor
final class CustomColorPanel: NSObject {
    static let shared = CustomColorPanel()

    func show() {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.showsAlpha = false
        panel.isContinuous = true
        let current = Preferences.mediaCustomColor
        panel.color = NSColor(srgbRed: current.red, green: current.green, blue: current.blue, alpha: 1)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard let rgb = RGB(sender.color) else { return }
        UserDefaults.standard.set(rgb.hex, forKey: Preferences.Key.mediaCustomColor)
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
