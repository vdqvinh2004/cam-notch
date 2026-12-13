import Foundation
import CoreAudio
import CamNotchCore

// Read-only reproduction of the production stereo-volume planner's boundaries.
@main
private enum StereoPlanProbe {
    static func address(_ selector: AudioObjectPropertySelector, channel: UInt32 = 0) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: channel)
    }

    static func read<T: BitwiseCopyable>(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress, as: T.Type) throws -> T {
        var property = address
        var size = UInt32(MemoryLayout<T>.size)
        let storage = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { storage.deallocate() }
        let status = AudioObjectGetPropertyData(device, &property, 0, nil, &size, storage)
        guard status == noErr, size == MemoryLayout<T>.size else { throw NSError(domain: "StereoPlanProbe.read", code: Int(status)) }
        return storage.load(as: T.self)
    }

    static func main() throws {
        guard CommandLine.arguments.dropFirst().elementsEqual(["--read-only"]) else { throw NSError(domain: "StereoPlanProbe.argument", code: 2) }
        var defaultAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, 0, nil, &size, &device) == noErr else { throw NSError(domain: "StereoPlanProbe.default", code: 2) }
        var stereoAddress = address(kAudioDevicePropertyPreferredChannelsForStereo)
        var channels: [UInt32] = [0, 0]
        size = 8
        let status = channels.withUnsafeMutableBytes { AudioObjectGetPropertyData(device, &stereoAddress, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr, size == 8, channels[0] > 0, channels[1] > 0, channels[0] != channels[1] else { throw NSError(domain: "StereoPlanProbe.stereo", code: Int(status)) }
        let scalars = try channels.map { try read(device, address(kAudioDevicePropertyVolumeScalar, channel: $0), as: Float32.self) }
        let decibels: [Float32?] = try zip(channels, scalars).map { channel, scalar in
            scalar == 0 ? nil : try read(device, address(kAudioDevicePropertyVolumeDecibels, channel: channel), as: Float32.self)
        }
        let ranges: [ClosedRange<Float32>] = try channels.map { channel in
            let range = try read(device, address(kAudioDevicePropertyVolumeRangeDecibels, channel: channel), as: AudioValueRange.self)
            guard range.mMinimum.isFinite, range.mMaximum.isFinite, range.mMinimum <= range.mMaximum else { throw NSError(domain: "StereoPlanProbe.range", code: 2) }
            return Float32(range.mMinimum)...Float32(range.mMaximum)
        }
        guard scalars.allSatisfy({ VolumeScalar.validated(Double($0)) != nil }), let peak = scalars.max(), let reference = scalars.firstIndex(of: peak) else { throw NSError(domain: "StereoPlanProbe.peak", code: 2) }
        var directStackDecibels: [Any] = []
        var mappedCurrentDecibels: [Any] = []
        for (channel, scalar) in zip(channels, scalars) {
            var direct = Float32.nan
            var directSize = UInt32(MemoryLayout<Float32>.size)
            var directProperty = address(kAudioDevicePropertyVolumeDecibels, channel: channel)
            let directStatus = AudioObjectGetPropertyData(device, &directProperty, 0, nil, &directSize, &direct)
            directStackDecibels.append(directStatus == noErr && directSize == 4 && direct.isFinite ? direct as Any : NSNull())
            var mapped = scalar
            var mappedSize = UInt32(MemoryLayout<Float32>.size)
            var mappedProperty = address(kAudioDevicePropertyVolumeScalarToDecibels, channel: channel)
            let mappedStatus = AudioObjectGetPropertyData(device, &mappedProperty, 0, nil, &mappedSize, &mapped)
            mappedCurrentDecibels.append(mappedStatus == noErr && mappedSize == 4 && mapped.isFinite ? mapped as Any : NSNull())
        }
        var finalDevice: AudioObjectID = 0
        var finalSize = UInt32(MemoryLayout<AudioObjectID>.size)
        let finalStatus = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, 0, nil, &finalSize, &finalDevice)
        var plans: [[String: Any]] = []
        for delta: Float32 in [-1.0 / 64, 1.0 / 64, -0.02, 0.02] {
            let target = min(1, max(0, peak + delta))
            var converted = target
            var conversion = address(kAudioDevicePropertyVolumeScalarToDecibels, channel: channels[reference])
            var conversionSize = UInt32(MemoryLayout<Float32>.size)
            let conversionStatus = AudioObjectGetPropertyData(device, &conversion, 0, nil, &conversionSize, &converted)
            let targets = conversionStatus == noErr && conversionSize == 4 ? VolumeScalar.decibelTargets(decibels, reference: reference, target: converted, ranges: ranges) : nil
            plans.append(["delta": delta, "targetScalar": target, "conversionStatus": conversionStatus,
                          "conversionSize": conversionSize, "convertedDecibels": converted,
                          "planAvailable": targets != nil])
        }
        let report: [String: Any] = ["mode": "read-only", "channelScalars": scalars,
                                    "directStackDecibels": directStackDecibels, "mappedCurrentDecibels": mappedCurrentDecibels,
                                    "defaultDeviceStable": finalStatus == noErr && finalSize == 4 && finalDevice == device,
                                    "channelDecibels": decibels.map { $0 as Any? ?? NSNull() },
                                    "ranges": ranges.map { [$0.lowerBound, $0.upperBound] }, "plans": plans]
        print(String(decoding: try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
    }
}
