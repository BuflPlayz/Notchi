import AudioToolbox
import CoreAudio
import Foundation

/// Output volume and mute state.
struct VolumeState: Equatable, Sendable {
    /// 0…1.
    var level: Double
    var isMuted: Bool
    /// False for outputs without software volume (some HDMI and USB devices).
    var canChange: Bool
    /// What the sound plays through, for the HUD's icon.
    var output: AudioOutput = .speakers

    /// What the HUD shows: muted reads as zero.
    var effectiveLevel: Double { isMuted ? 0 : level }
}

/// The kind of default output device, as far as the HUD's icon cares.
enum AudioOutput: Equatable, Sendable {
    /// Built-in speakers, displays, USB and everything else: the speaker icon.
    case speakers
    case airPods(AirPodsModel)

    /// Classifies a device from its CoreAudio name and model UID.
    static func identify(name: String?, modelUID: String?) -> AudioOutput {
        AirPodsModel.identify(name: name, modelUID: modelUID).map(AudioOutput.airPods) ?? .speakers
    }
}

/// AirPods models with their own SF Symbol.
enum AirPodsModel: Equatable, Sendable {
    case standard, gen3, gen4, pro, max

    var symbol: String {
        switch self {
        case .standard: "airpods"
        case .gen3: "airpods.gen3"
        case .gen4: "airpods.gen4"
        case .pro: "airpods.pro"
        case .max: "airpods.max"
        }
    }

    /// Apple's Bluetooth product IDs. CoreAudio reports them in the model UID as
    /// "<product> <vendor>" in hex: "2027 4c" is product 0x2027 from Apple (0x4c).
    private static let productIDs: [Int: AirPodsModel] = [
        0x2002: .standard, 0x200F: .standard,
        0x2013: .gen3,
        0x2019: .gen4, 0x201B: .gen4,
        0x200E: .pro, 0x2014: .pro, 0x2024: .pro, 0x2027: .pro,
        0x200A: .max, 0x201F: .max,
    ]
    private static let appleVendorID = 0x4C

    /// The model from the product ID when it's a known one, else from the name (which the user may
    /// have renamed, so it's only the fallback). Nil for anything that isn't AirPods.
    static func identify(name: String?, modelUID: String?) -> AirPodsModel? {
        if let parts = modelUID?.split(separator: " "), parts.count == 2,
           let product = Int(parts[0], radix: 16), Int(parts[1], radix: 16) == appleVendorID,
           let model = productIDs[product] {
            return model
        }
        guard let name = name?.lowercased(), name.contains("airpods") else { return nil }
        if name.contains("airpods max") { return .max }
        if name.contains("airpods pro") { return .pro }
        return .standard
    }
}

/// Reads and sets the default output device's volume, and reports every change, wherever it came
/// from (keys, Control Center, AirPods buttons, another app). Follows the default output device
/// when it switches.
@MainActor
final class VolumeController {
    var onChange: ((VolumeState) -> Void)?
    private(set) var state = VolumeState(level: 0, isMuted: false, canChange: false)

    private var deviceID = AudioDeviceID(kAudioObjectUnknown)
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    /// What the bound device is, read once when binding: it doesn't change while it's the default.
    private var output = AudioOutput.speakers

    func start() {
        guard defaultDeviceListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.bindDefaultDevice() }
        }
        defaultDeviceListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, listener)
        bindDefaultDevice()
    }

    func stop() {
        unbindDevice()
        if let defaultDeviceListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, defaultDeviceListener)
        }
        defaultDeviceListener = nil
    }

    /// Sets the level (0…1). Unmutes when raising from mute, like the system does.
    func setLevel(_ level: Double) {
        guard deviceID != kAudioObjectUnknown else { return }
        var value = Float32(min(max(level, 0), 1))
        AudioObjectSetPropertyData(deviceID, &Self.volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if state.isMuted && level > 0 { setMuted(false) }
    }

    func setMuted(_ muted: Bool) {
        guard deviceID != kAudioObjectUnknown else { return }
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(deviceID, &Self.muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    // MARK: Device binding

    private func bindDefaultDevice() {
        unbindDevice()
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, 0, nil, &size, &id)
        deviceID = id
        guard id != kAudioObjectUnknown else { return }
        output = AudioOutput.identify(
            name: Self.string(kAudioObjectPropertyName, of: id),
            modelUID: Self.string(kAudioDevicePropertyModelUID, of: id)
        )

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        deviceListener = listener
        AudioObjectAddPropertyListenerBlock(id, &Self.volumeAddress, .main, listener)
        AudioObjectAddPropertyListenerBlock(id, &Self.muteAddress, .main, listener)
        refresh()
    }

    private func unbindDevice() {
        if deviceID != kAudioObjectUnknown, let deviceListener {
            AudioObjectRemovePropertyListenerBlock(deviceID, &Self.volumeAddress, .main, deviceListener)
            AudioObjectRemovePropertyListenerBlock(deviceID, &Self.muteAddress, .main, deviceListener)
        }
        deviceListener = nil
        deviceID = AudioDeviceID(kAudioObjectUnknown)
        output = .speakers
    }

    /// A device's string property, or nil when it has none.
    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private func refresh() {
        let newState = read()
        guard newState != state else { return }
        state = newState
        onChange?(newState)
    }

    private func read() -> VolumeState {
        var level: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let hasVolume = AudioObjectHasProperty(deviceID, &Self.volumeAddress)
        if hasVolume { AudioObjectGetPropertyData(deviceID, &Self.volumeAddress, 0, nil, &size, &level) }

        var settable: DarwinBoolean = false
        if hasVolume { AudioObjectIsPropertySettable(deviceID, &Self.volumeAddress, &settable) }

        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(deviceID, &Self.muteAddress) {
            AudioObjectGetPropertyData(deviceID, &Self.muteAddress, 0, nil, &size, &muted)
        }
        return VolumeState(level: Double(level), isMuted: muted != 0, canChange: hasVolume && settable.boolValue, output: output)
    }
}

/// Volume and brightness keys move in 16 steps, or 64 with ⌥⇧, snapping to the grid like macOS.
enum LevelStep {
    static func next(from level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let current = (level * steps).rounded()
        return min(max((current + (up ? 1 : -1)) / steps, 0), 1)
    }
}
