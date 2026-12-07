import CoreAudio
import Foundation
import Observation

/// Observes device properties; it never opens an audio stream or captures audio.
@MainActor @Observable
final class AudioMonitor {
    private(set) var volume: Double = 0
    private(set) var isMuted = false
    private(set) var outputName = "No audio output"
    private(set) var canSetVolume = false
    /// Input streams active in a process, not the identity or state of a call.
    private(set) var isMicrophoneInUse = false
    private(set) var supportsInputActivity = false
    private(set) var inputName = "Microphone"
    var onChange: (() -> Void)?
    var onMicrophoneChange: (() -> Void)?

    @ObservationIgnored private var outputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var inputDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var audioProcesses: [AudioObjectID] = []
    @ObservationIgnored private var systemListeners: [Listener] = []
    @ObservationIgnored private var outputListeners: [Listener] = []
    @ObservationIgnored private var processListeners: [AudioObjectID: [Listener]] = [:]
    @ObservationIgnored private var volumeElements: [AudioObjectPropertyElement] = []
    @ObservationIgnored private var restoredVolume: Double = 0.5
    @ObservationIgnored private var isStopped = false

    init() {
        installSystemListeners()
        refreshOutputDevice(notify: false)
        refreshDefaultInput()
        refreshProcessList()
    }

    func setVolume(_ value: Double) {
        guard !isStopped, value.isFinite, canSetVolume else { return }
        var scalar = Float32(min(1, max(0, value)))
        for element in volumeElements {
            var address = Self.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
            AudioObjectSetPropertyData(outputDevice, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar)
        }
        if scalar > 0, isMuted { setHardwareMute(false) }
        readOutput(notify: true)
    }

    func toggleMute() {
        guard !isStopped else { return }
        var address = Self.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        if isSettable(outputDevice, address: &address) {
            setHardwareMute(!isMuted)
            readOutput(notify: true)
        } else if canSetVolume {
            if volume > 0 {
                restoredVolume = volume
                setVolume(0)
            } else {
                setVolume(restoredVolume)
            }
        }
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        removeListeners(systemListeners)
        removeListeners(outputListeners)
        processListeners.values.forEach(removeListeners)
        systemListeners.removeAll()
        outputListeners.removeAll()
        processListeners.removeAll()
        onChange = nil
        onMicrophoneChange = nil
    }

    private func installSystemListeners() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        systemListeners = [
            observe(system, address: Self.address(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in
                self?.refreshOutputDevice(notify: true)
            },
            observe(system, address: Self.address(kAudioHardwarePropertyDefaultInputDevice)) { [weak self] in
                self?.refreshDefaultInput()
            }
        ].compactMap { $0 }
        var processAddress = Self.address(kAudioHardwarePropertyProcessObjectList)
        supportsInputActivity = AudioObjectHasProperty(system, &processAddress)
        if supportsInputActivity,
           let listener = observe(system, address: processAddress, action: { [weak self] in self?.refreshProcessList() }) {
            systemListeners.append(listener)
        }
    }

    private func refreshOutputDevice(notify: Bool) {
        guard !isStopped else { return }
        let device = integer(AudioObjectID(kAudioObjectSystemObject), selector: kAudioHardwarePropertyDefaultOutputDevice)
            ?? AudioObjectID(kAudioObjectUnknown)
        // Registering listeners can itself deliver device notifications. Only a
        // changed identity warrants replacing device observers.
        guard device != outputDevice else { return }
        removeListeners(outputListeners)
        outputListeners.removeAll()
        outputDevice = device
        if outputDevice != kAudioObjectUnknown {
            let addresses = [0, 1, 2].map { element in
                Self.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: AudioObjectPropertyElement(element))
            } + [Self.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput), Self.address(kAudioObjectPropertyName)]
            outputListeners = addresses.compactMap { address in
                observe(outputDevice, address: address) { [weak self] in self?.readOutput(notify: true) }
            }
        }
        readOutput(notify: notify)
    }

    private func refreshDefaultInput() {
        guard !isStopped else { return }
        let device = integer(AudioObjectID(kAudioObjectSystemObject), selector: kAudioHardwarePropertyDefaultInputDevice)
            ?? AudioObjectID(kAudioObjectUnknown)
        guard device != inputDevice else { return }
        inputDevice = device
        readInput()
    }

    private func refreshProcessList() {
        guard !isStopped, supportsInputActivity else { return }
        let processes = objects(AudioObjectID(kAudioObjectSystemObject), address: Self.address(kAudioHardwarePropertyProcessObjectList)).sorted()
        guard processes != audioProcesses else { return }
        let previous = Set(audioProcesses)
        let current = Set(processes)
        audioProcesses = processes
        for process in previous.subtracting(current) {
            removeListeners(processListeners.removeValue(forKey: process) ?? [])
        }
        for process in current.subtracting(previous) {
            processListeners[process] = [
                observe(process, address: Self.address(kAudioProcessPropertyIsRunningInput)) { [weak self] in self?.readInput() },
                observe(process, address: Self.address(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)) { [weak self] in self?.readInput() }
            ].compactMap { $0 }
        }
        readInput()
    }

    private func readOutput(notify: Bool) {
        guard !isStopped else { return }
        let oldVolume = volume
        let oldMute = isMuted
        let oldName = outputName
        outputName = name(outputDevice) ?? "No audio output"
        let master = scalar(outputDevice, element: 0)
        let candidates: [AudioObjectPropertyElement] = master == nil ? [1, 2] : [0]
        let values = candidates.compactMap { scalar(outputDevice, element: $0) }
        volumeElements = candidates.filter { element in
            var address = Self.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
            return isSettable(outputDevice, address: &address)
        }
        canSetVolume = !volumeElements.isEmpty
        volume = values.isEmpty ? 0 : min(1, max(0, values.reduce(0, +) / Double(values.count)))
        let hardwareMuted = integer(outputDevice, selector: kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        isMuted = hardwareMuted.map { $0 != 0 } ?? (canSetVolume && volume == 0)
        if notify && (abs(oldVolume - volume) > 0.001 || oldMute != isMuted || oldName != outputName) {
            onChange?()
        }
    }

    private func readInput() {
        guard !isStopped else { return }
        let wasActive = isMicrophoneInUse
        let activeProcess = audioProcesses.first { (integer($0, selector: kAudioProcessPropertyIsRunningInput) ?? 0) != 0 }
        let activeDevice = activeProcess.flatMap {
            objects($0, address: Self.address(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)).first
        }
        inputName = name(activeDevice ?? inputDevice) ?? "Microphone"
        isMicrophoneInUse = activeProcess != nil
        if wasActive != isMicrophoneInUse { onMicrophoneChange?() }
    }

    private func objects(_ object: AudioObjectID, address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
        let status = result.withUnsafeMutableBytes {
            guard let baseAddress = $0.baseAddress else { return OSStatus(kAudioHardwareBadPropertySizeError) }
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, baseAddress)
        }
        guard status == noErr else { return [] }
        return Array(result.prefix(Int(size) / MemoryLayout<AudioObjectID>.stride))
    }

    private func setHardwareMute(_ mute: Bool) {
        var address = Self.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        guard isSettable(outputDevice, address: &address) else { return }
        var value: UInt32 = mute ? 1 : 0
        AudioObjectSetPropertyData(outputDevice, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    private func scalar(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Double? {
        var address = Self.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr, value.isFinite else { return nil }
        return Double(value)
    }

    private func integer(_ device: AudioObjectID, selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        guard device != kAudioObjectUnknown else { return nil }
        var address = Self.address(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func name(_ device: AudioObjectID) -> String? {
        guard device != kAudioObjectUnknown else { return nil }
        var address = Self.address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private func isSettable(_ device: AudioObjectID, address: inout AudioObjectPropertyAddress) -> Bool {
        guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private func observe(_ object: AudioObjectID, address: AudioObjectPropertyAddress, action: @escaping @MainActor () -> Void) -> Listener? {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return nil }
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            Task { @MainActor in action() }
        }
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return nil }
        return Listener(object: object, address: address, block: block)
    }

    private func removeListeners(_ listeners: [Listener]) {
        for var listener in listeners {
            AudioObjectRemovePropertyListenerBlock(listener.object, &listener.address, .main, listener.block)
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private struct Listener {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }
}
