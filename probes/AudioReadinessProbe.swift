import Foundation
import CoreAudio
import CamNotchCore

// Read-only qualification of the production provider, not UI or setter acceptance.
@main
private enum AudioReadinessProbe {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.dropFirst().elementsEqual(["--read-only"]) else {
            throw NSError(domain: "CamNotch.AudioProbe", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Pass --read-only to run this probe."])
        }
        let provider = AudioProvider()
        provider.start()
        defer { provider.stop() }
        let state = provider.state
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
        var systemID: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &systemID)
        precondition(provider.outputs.count <= 512)
        precondition(Set(provider.outputs.map(\.id)).count == provider.outputs.count)
        precondition(provider.outputs.allSatisfy { !$0.uid.isEmpty && $0.uid.count <= 4096 && !$0.name.isEmpty })
        if let volume = state.volume { precondition(VolumeScalar.validated(Double(volume)) != nil) }
        if let output = state.output { precondition(provider.outputs.contains(output)) }
        var stereo = [UInt32](repeating: 0, count: 2)
        var stereoSize = UInt32(2 * MemoryLayout<UInt32>.size)
        var stereoProperty = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
                                                        mScope: kAudioDevicePropertyScopeOutput,
                                                        mElement: kAudioObjectPropertyElementMain)
        let stereoStatus = stereo.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(systemID, &stereoProperty, 0, nil, &stereoSize, $0.baseAddress!)
        }
        var validChannelScalars = 0
        if stereoStatus == noErr, stereoSize == 2 * MemoryLayout<UInt32>.size,
           stereo[0] > 0, stereo[1] > 0, stereo[0] != stereo[1] {
            for channel in stereo {
                var scalarProperty = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                                mScope: kAudioDevicePropertyScopeOutput, mElement: channel)
                var scalar: Float32 = 0
                var scalarSize = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(systemID, &scalarProperty, 0, nil, &scalarSize, &scalar) == noErr,
                   scalarSize == MemoryLayout<Float32>.size, VolumeScalar.validated(Double(scalar)) != nil {
                    validChannelScalars += 1
                }
            }
        }
        let record: [String: Any] = [
            "check": "production-coreaudio-read-only",
            "outputCount": provider.outputs.count,
            "defaultOutputAvailable": state.output != nil,
            "defaultMatchesIndependentSample": status == noErr && size == MemoryLayout<AudioObjectID>.size && state.output?.id == systemID,
            "preferredStereoPairAvailable": stereoStatus == noErr,
            "validPreferredChannelVolumeCount": validChannelScalars,
            "volumeAvailable": state.volume != nil,
            "volumeUsesStereoCalibration": state.volumeIsStereo,
            "volumeWritableReported": state.canSetVolume,
            "muteAvailable": state.muted != nil,
            "muteWritableReported": state.canSetMute,
            "identifiersOrNamesIncluded": false,
            "deviceWriteInvoked": false,
            "permissionRequested": false,
            "audioCaptured": false,
            "uiQualified": false,
            "settersQualified": false
        ]
        let data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
}
