import SwiftUI

/// Settings › Now Playing.
struct MediaSettingsView: View {
    let module: MediaModule

    @AppStorage(Preferences.Key.realAudioVisualizer) private var realAudioVisualizer = true
    @AppStorage(Preferences.Key.showAllMediaSources) private var showAllMediaSources = false
    @AppStorage(Preferences.Key.mediaColorSource) private var colorSource = MediaColorSource.artwork
    @AppStorage(Preferences.Key.mediaCustomColor) private var customColorHex = Preferences.Default.mediaCustomColor

    var body: some View {
        Section {
            Toggle("Show media from browsers and video apps", isOn: $showAllMediaSources)
            LabeledContent("Source", value: module.sourceName)
        } header: {
            Text("Sources")
        } footer: {
            SettingsFootnote("By default only music apps appear: \(Self.musicAppNames). Turn this on to include YouTube and other browser or video media.")
        }

        Section {
            Toggle("Visualizer follows the music", isOn: $realAudioVisualizer)
        } header: {
            Text("Visualizer")
        } footer: {
            SettingsFootnote("Listens to what your Mac plays, only while music plays, to move the bars. macOS asks for permission once and shows its recording indicator meanwhile. Nothing is recorded or saved. Off: the bars use a gentle animation instead.")
        }

        Section {
            Picker("Color", selection: $colorSource) {
                ForEach(MediaColorSource.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if colorSource == .custom {
                LabeledContent("Custom color") {
                    CustomColorSwatches(hex: $customColorHex)
                }
            }
        } header: {
            Text("Color")
        } footer: {
            SettingsFootnote("Colors the visualizer bars, the progress bar and the album art. Album Art keeps the cover as it is and takes its most vivid color; Playing App takes the color of its icon (Spotify green, Music red); White turns the cover gray; Custom uses a color of your choice. The other choices show the cover in shades of their color. With no clear color in the cover or icon, it falls back to white.")
        }
    }

    private static var musicAppNames: String {
        let names = MediaSourceFilter.musicApps.compactMap { bundleID -> String? in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return names.isEmpty ? "Music and Spotify" : names.sorted().formatted(.list(type: .and))
    }
}

/// The preset colors as swatches, then one that opens the color panel for any other color.
private struct CustomColorSwatches: View {
    @Binding var hex: String

    private var current: String { RGB(hex: hex)?.hex ?? Preferences.Default.mediaCustomColor }
    private var isPreset: Bool { MediaColorSource.presets.contains(current) }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MediaColorSource.presets, id: \.self) { preset in
                Button { hex = preset } label: {
                    swatch(RGB(hex: preset)!.color, isSelected: current == preset)
                }
                .help(preset)
            }
            Button { CustomColorPanel.shared.show() } label: {
                ZStack {
                    if isPreset {
                        swatch(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center), isSelected: false)
                    } else {
                        swatch(RGB(hex: current)!.color, isSelected: true)
                    }
                }
            }
            .help("More colors…")
        }
        .buttonStyle(.plain)
    }

    private func swatch(_ fill: some ShapeStyle, isSelected: Bool) -> some View {
        Circle()
            .fill(fill)
            .frame(width: 18, height: 18)
            .padding(2)
            .overlay(Circle().strokeBorder(isSelected ? Color.primary : .clear, lineWidth: 2))
            .contentShape(Circle())
    }
}

#Preview("Media settings") {
    SettingsPane { MediaSettingsView(module: MediaModule(provider: MockNowPlayingProvider())) }
        .frame(width: 500)
}
