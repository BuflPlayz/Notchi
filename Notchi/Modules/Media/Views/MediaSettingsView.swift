import SwiftUI

/// Settings › Now Playing.
struct MediaSettingsView: View {
    let module: MediaModule

    @AppStorage(Preferences.Key.realAudioVisualizer) private var realAudioVisualizer = true
    @AppStorage(Preferences.Key.showAllMediaSources) private var showAllMediaSources = false
    @AppStorage(Preferences.Key.mediaColorSource) private var colorSource = MediaColorSource.artwork
    @AppStorage(Preferences.Key.mediaCustomColor) private var customColorHex = Preferences.Default.mediaCustomColor

    private var customColor: Binding<Color> {
        Binding(
            get: { (RGB(hex: customColorHex) ?? Preferences.mediaCustomColor).color },
            set: { if let rgb = RGB($0) { customColorHex = rgb.hex } }
        )
    }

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
                ColorPicker("Custom color", selection: customColor, supportsOpacity: false)
            }
        } header: {
            Text("Color")
        } footer: {
            SettingsFootnote("Colors the visualizer bars and the progress bar. Album Art takes the most vivid color in the cover, Playing App the color of its icon (Spotify green, Music red); either falls back to white when there's no clear color.")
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

#Preview("Media settings") {
    SettingsPane { MediaSettingsView(module: MediaModule(provider: MockNowPlayingProvider())) }
        .frame(width: 500)
}
