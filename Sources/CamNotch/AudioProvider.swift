import CoreAudio
import Foundation
import Observation
import CamNotchCore

struct AudioOutput: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    var appearance: AudioOutputAppearance = .generic
    var iconURL: URL?
    var bluetooth = false
}

struct AudioState: Equatable {
    var output: AudioOutput?
    var volume: Float32?
    var muted: Bool?
    var decibels: Double?
    var canSetVolume = false
    var volumeIsStereo = false
    var canSetMute = false
}

@MainActor @Observable
final class AudioProvider {
    private(set) var outputs: [AudioOutput] = []
    private(set) var state = AudioState()
    var error: String?
    @ObservationIgnored var changed: ((AudioState, AudioState) -> Void)?
    @ObservationIgnored private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var running = false
    @ObservationIgnored private var observedDevice: AudioObjectID = 0
    @ObservationIgnored private var observedChannels: [UInt32] = []
    @ObservationIgnored private var balance: (uid: String, channels: [UInt32], decibels: [Float32?], reference: Int)?

    func start() {
        guard !running else { return }
        running = true
        observe(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultOutputDevice))
        observe(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDevices))
        refresh()
    }

    func refresh() {
        let previous = state
        outputs = readOutputs()
        var current = AudioState()
        if let id: AudioObjectID = readScalar(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultOutputDevice)),
           let output = outputs.first(where: { $0.id == id }) {
            current.output = output
            let volumeAddress = address(kAudioDevicePropertyVolumeScalar, output: true)
            let muteAddress = address(kAudioDevicePropertyMute, output: true)
            var channels: [UInt32] = []
            if let raw: Float32 = readScalar(id, volumeAddress), VolumeScalar.percentage(raw) != nil {
                current.volume = raw
                current.canSetVolume = settable(id, volumeAddress)
            } else if let stereo = stereoVolume(id) {
                channels = stereo.channels
                current.volumeIsStereo = true
                current.volume = stereo.levels.max()
                rememberBalance(output: output, channels: channels, levels: stereo.levels)
                var conversionAvailable = false
                if let calibration = balance, calibration.uid == output.uid, calibration.channels == channels {
                    var conversion = channelAddress(channels[calibration.reference], selector: kAudioDevicePropertyVolumeScalarToDecibels)
                    conversionAvailable = AudioObjectHasProperty(id, &conversion)
                }
                current.canSetVolume = conversionAvailable && decibelRanges(id, channels: channels) != nil && channels.allSatisfy {
                        settable(id, channelAddress($0)) && settable(id, channelAddress($0, selector: kAudioDevicePropertyVolumeDecibels))
                    }
            }
            current.decibels = verifiedDecibels(id, channels: channels.isEmpty ? [0] : channels)
            if let raw: UInt32 = readScalar(id, muteAddress), raw <= 1 { current.muted = raw == 1 }
            current.canSetMute = current.muted != nil && settable(id, muteAddress)
            if running && (observedDevice != id || previous.output?.uid != output.uid || observedChannels != channels) {
                removeDeviceListeners()
                observedDevice = id
                observedChannels = channels
                observe(id, volumeAddress)
                observe(id, muteAddress)
                observe(id, address(kAudioDevicePropertyPreferredChannelsForStereo, output: true))
                observe(id, address(kAudioDevicePropertyStreamConfiguration, output: true))
                for channel in channels {
                    observe(id, channelAddress(channel))
                    observe(id, channelAddress(channel, selector: kAudioDevicePropertyVolumeDecibels))
                }
            }
        } else {
            removeDeviceListeners()
            observedDevice = 0
        }
        state = current
        if previous != current { changed?(previous, current) }
    }

    func setVolume(_ value: Double) {
        guard var scalar = VolumeScalar.validated(value), let output = verifiedCurrentOutput(), state.canSetVolume else { return }
        if state.volumeIsStereo {
            setStereoVolume(Double(scalar), output: output)
        } else {
            var property = address(kAudioDevicePropertyVolumeScalar, output: true)
            completeWrite(AudioObjectSetPropertyData(output.id, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar))
        }
    }

    func setMuted(_ muted: Bool) {
        guard let output = verifiedCurrentOutput(), state.canSetMute else { return }
        var value: UInt32 = muted ? 1 : 0
        var property = address(kAudioDevicePropertyMute, output: true)
        completeWrite(AudioObjectSetPropertyData(output.id, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value))
    }

    func selectOutput(_ id: AudioObjectID) {
        guard let selected = outputs.first(where: { $0.id == id }),
              readOutputs().contains(where: { $0.id == selected.id && $0.uid == selected.uid && $0.name == selected.name }) else { error = tr("This output is no longer available. Refresh the device list."); refresh(); return }
        var property = address(kAudioHardwarePropertyDefaultOutputDevice)
        guard settable(AudioObjectID(kAudioObjectSystemObject), property) else { error = tr("The system output cannot be changed from this app."); return }
        var value = id
        completeWrite(AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value))
    }

    private func channelAddress(_ channel: UInt32, selector: AudioObjectPropertySelector = kAudioDevicePropertyVolumeScalar) -> AudioObjectPropertyAddress {
        var property = address(selector, output: true)
        property.mElement = channel
        return property
    }

    private func stereoVolume(_ id: AudioObjectID) -> (channels: [UInt32], levels: [Float32])? {
        guard outputChannelCount(id) == 2 else { return nil }
        var property = address(kAudioDevicePropertyPreferredChannelsForStereo, output: true)
        var channels = [UInt32](repeating: 0, count: 2)
        var size = UInt32(2 * MemoryLayout<UInt32>.size)
        let status = channels.withUnsafeMutableBytes { AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr, size == 2 * MemoryLayout<UInt32>.size,
              channels[0] > 0, channels[1] > 0, channels[0] != channels[1] else { return nil }
        let levels: [Float32] = channels.compactMap { readScalar(id, channelAddress($0)) }
        guard levels.count == 2, levels.allSatisfy({ VolumeScalar.validated(Double($0)) != nil }) else { return nil }
        return (channels, levels)
    }

    private func outputChannelCount(_ id: AudioObjectID) -> Int? {
        var property = address(kAudioDevicePropertyStreamConfiguration, output: true)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioBufferList>.size, size <= 65_536 else { return nil }
        let capacity = size
        let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, storage) == noErr,
              size <= capacity, size >= MemoryLayout<AudioBufferList>.size else { return nil }
        let count = Int(storage.load(as: UInt32.self))
        let headerSize = MemoryLayout<AudioBufferList>.size - MemoryLayout<AudioBuffer>.stride
        guard count > 0, count <= 32, headerSize + count * MemoryLayout<AudioBuffer>.stride <= Int(size) else { return nil }
        var total = 0
        for index in 0..<count {
            let buffer = storage.load(fromByteOffset: headerSize + index * MemoryLayout<AudioBuffer>.stride, as: AudioBuffer.self)
            guard buffer.mNumberChannels <= 32 else { return nil }
            total += Int(buffer.mNumberChannels)
            guard total <= 32 else { return nil }
        }
        return total
    }

    private func rememberBalance(output: AudioOutput, channels: [UInt32], levels: [Float32]) {
        guard let peak = levels.max(), peak > 0, let reference = levels.firstIndex(of: peak) else { return }
        guard let ranges = decibelRanges(output.id, channels: channels) else { balance = nil; return }
        var decibels: [Float32?] = []
        for ((channel, scalar), range) in zip(zip(channels, levels), ranges) {
            if scalar == 0 { decibels.append(nil); continue }
            // Some drivers report success but return out-of-range direct dB values; use their scalar mapping.
            guard let value = mappedDecibels(scalar, device: output.id, channel: channel),
                  range.contains(value) else { balance = nil; return }
            decibels.append(value)
        }
        balance = (output.uid, channels, decibels, reference)
    }

    private func mappedDecibels(_ scalar: Float32, device: AudioObjectID, channel: UInt32) -> Float32? {
        guard VolumeScalar.validated(Double(scalar)) != nil else { return nil }
        var value = scalar
        var property = channelAddress(channel, selector: kAudioDevicePropertyVolumeScalarToDecibels)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &property),
              AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<Float32>.size, value.isFinite else { return nil }
        return value
    }

    private func verifiedDecibels(_ id: AudioObjectID, channels: [UInt32]) -> Double? {
        guard let ranges = decibelRanges(id, channels: channels) else { return nil }
        var values: [Float32] = []
        for (channel, range) in zip(channels, ranges) {
            guard let scalar: Float32 = readScalar(id, channelAddress(channel)), scalar > 0,
                  let value = mappedDecibels(scalar, device: id, channel: channel), range.contains(value) else { return nil }
            values.append(value)
        }
        return values.max().map(Double.init)
    }

    private func decibelRanges(_ id: AudioObjectID, channels: [UInt32]) -> [ClosedRange<Float32>]? {
        var ranges: [ClosedRange<Float32>] = []
        for channel in channels {
            guard let range: AudioValueRange = readScalar(id, channelAddress(channel, selector: kAudioDevicePropertyVolumeRangeDecibels)) else { return nil }
            let lower = Float32(range.mMinimum), upper = Float32(range.mMaximum)
            guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
            ranges.append(lower...upper)
        }
        return ranges
    }

    struct StereoVolumePlan {
        let channels: [UInt32]
        let originalLevels: [Float32]
        let levels: [Float32?]
        let selector: AudioObjectPropertySelector
    }

    func stereoVolumePlan(_ value: Double, output: AudioOutput) -> StereoVolumePlan? {
        guard VolumeScalar.validated(value) != nil else { return nil }
        guard let stereo = stereoVolume(output.id) else { error = tr("Channel volume is no longer available."); refresh(); return nil }
        rememberBalance(output: output, channels: stereo.channels, levels: stereo.levels)
        guard let balance, balance.uid == output.uid, balance.channels == stereo.channels,
              let ranges = decibelRanges(output.id, channels: stereo.channels) else {
            error = tr("Channel calibration is unavailable. Use the system controls to establish a level first.")
            return nil
        }
        let planned: [Float32?]
        let selector: AudioObjectPropertySelector
        if value == 0 {
            selector = kAudioDevicePropertyVolumeScalar
            planned = Array(repeating: 0, count: stereo.channels.count)
        } else {
            guard let target = mappedDecibels(Float32(value), device: output.id, channel: stereo.channels[balance.reference]),
                  let targets = VolumeScalar.decibelTargets(balance.decibels, reference: balance.reference, target: target, ranges: ranges) else {
                error = tr("That level cannot preserve the calibrated channel balance. Use the system or device controls.")
                return nil
            }
            selector = kAudioDevicePropertyVolumeDecibels
            planned = targets
        }
        return StereoVolumePlan(channels: stereo.channels, originalLevels: stereo.levels, levels: planned, selector: selector)
    }

    private func setStereoVolume(_ value: Double, output: AudioOutput) {
        guard let plan = stereoVolumePlan(value, output: output) else { return }
        let stereo = (channels: plan.channels, levels: plan.originalLevels)
        let planned = plan.levels
        let selector = plan.selector
        var written: [Int] = []
        for index in stereo.channels.indices {
            guard var level = planned[index] else { continue }
            guard verifiedCurrentOutput() == output else {
                if !written.isEmpty { error = tr("Output changed during adjustment. Some channels may have changed; check the previous output's balance.") }
                return
            }
            var property = channelAddress(stereo.channels[index], selector: selector)
            let status = AudioObjectSetPropertyData(output.id, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &level)
            guard status == noErr else {
                // Channel writes are not atomic; restore only while the original device remains current.
                for changed in written where verifiedCurrentOutput() == output {
                    var previous = stereo.levels[changed]
                    var restore = channelAddress(stereo.channels[changed])
                    AudioObjectSetPropertyData(output.id, &restore, 0, nil, UInt32(MemoryLayout<Float32>.size), &previous)
                }
                error = trf("Could not finish the volume change (%lld). Prior channels were restored where possible; check the system balance.", Int(status))
                refresh()
                return
            }
            written.append(index)
        }
        completeWrite(noErr)
    }

    private func verifiedCurrentOutput() -> AudioOutput? {
        guard let output = state.output,
              let current: AudioObjectID = readScalar(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultOutputDevice)),
              current == output.id,
              string(output.id, kAudioDevicePropertyDeviceUID) == output.uid else {
            error = tr("The active output changed. Try the control again on the current device.")
            refresh()
            return nil
        }
        return output
    }

    private func completeWrite(_ status: OSStatus) {
        error = status == noErr ? nil : trf("The audio device rejected the change (%lld).", Int(status))
        refresh()
    }

    private func address(_ selector: AudioObjectPropertySelector, output: Bool = false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: output ? kAudioDevicePropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func readScalar<T: BitwiseCopyable>(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) -> T? {
        var property = property
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &property) else { return nil }
        let storage = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, storage) == noErr,
              size == MemoryLayout<T>.size else { return nil }
        return storage.load(as: T.self)
    }

    private func settable(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Bool {
        var property = property
        var writable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &property, &writable) == noErr && writable.boolValue
    }

    private func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        // CoreAudio's name/UID properties return a caller-owned (+1) CF object.
        let string = value.takeRetainedValue()
        guard size == MemoryLayout<Unmanaged<CFString>?>.size,
              CFGetTypeID(string) == CFStringGetTypeID(), CFStringGetLength(string) <= 4096 else { return nil }
        return string as String
    }

    static func appearance(transport: UInt32?, terminals: [UInt32]) -> AudioOutputAppearance {
        if terminals.contains(kAudioStreamTerminalTypeHeadphones) { return .headphones }
        if transport == kAudioDeviceTransportTypeBuiltIn { return .mac }
        if terminals.contains(kAudioStreamTerminalTypeSpeaker) || terminals.contains(kAudioStreamTerminalTypeLFESpeaker) {
            return .speaker
        }
        return .generic
    }

    private func iconURL(_ id: AudioObjectID) -> URL? {
        var property = address(kAudioDevicePropertyIcon)
        var value: Unmanaged<CFURL>?
        var size = UInt32(MemoryLayout<Unmanaged<CFURL>?>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr, let value else { return nil }
        let url = value.takeRetainedValue() // CoreAudio icon property returns a caller-owned CFURL.
        guard size == MemoryLayout<Unmanaged<CFURL>?>.size, CFGetTypeID(url) == CFURLGetTypeID() else { return nil }
        let result = url as URL
        return result.isFileURL ? result : nil
    }

    private func outputTerminals(_ id: AudioObjectID, byteCount: UInt32) -> [UInt32] {
        guard byteCount > 0, byteCount <= 64 * MemoryLayout<AudioStreamID>.size,
              byteCount % UInt32(MemoryLayout<AudioStreamID>.size) == 0 else { return [] }
        var streams = [AudioStreamID](repeating: 0, count: Int(byteCount) / MemoryLayout<AudioStreamID>.size)
        var property = address(kAudioDevicePropertyStreams, output: true)
        var size = byteCount
        let status = streams.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr, size <= byteCount, size % UInt32(MemoryLayout<AudioStreamID>.size) == 0 else { return [] }
        return streams.prefix(Int(size) / MemoryLayout<AudioStreamID>.size).compactMap {
            readScalar($0, address(kAudioStreamPropertyTerminalType)) as UInt32?
        }
    }

    private func readOutputs() -> [AudioOutput] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr,
              size > 0, size <= 512 * MemoryLayout<AudioObjectID>.size,
              size % UInt32(MemoryLayout<AudioObjectID>.size) == 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let capacity = size
        let status = ids.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(system, &property, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr, size <= capacity, size % UInt32(MemoryLayout<AudioObjectID>.size) == 0 else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, output: true)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0,
                  let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
            let transport: UInt32? = readScalar(id, address(kAudioDevicePropertyTransportType))
            return AudioOutput(id: id, uid: uid, name: string(id, kAudioObjectPropertyName) ?? tr("Unknown output"),
                               appearance: Self.appearance(transport: transport, terminals: outputTerminals(id, byteCount: streamSize)),
                               iconURL: iconURL(id),
                               bluetooth: transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func observe(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) {
        var property = property
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in if self?.running == true { self?.refresh() } }
        }
        if AudioObjectAddPropertyListenerBlock(id, &property, .main, block) == noErr {
            listeners.append((id, property, block))
        }
    }

    private func removeDeviceListeners() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for (id, property, block) in listeners where id != system {
            var property = property
            AudioObjectRemovePropertyListenerBlock(id, &property, .main, block)
        }
        listeners.removeAll { $0.0 != system }
    }

    func stop() {
        running = false
        for (id, property, block) in listeners {
            var property = property
            AudioObjectRemovePropertyListenerBlock(id, &property, .main, block)
        }
        listeners.removeAll()
        observedDevice = 0
        observedChannels = []
        balance = nil
    }
}
