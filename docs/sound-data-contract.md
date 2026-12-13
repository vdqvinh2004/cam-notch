# Sound provider — current implementation and qualification

Scope H01/H03; macOS 27 host first. No process tap, microphone capture, native media-key event tap, permission request or automatic device write is part of these probes.

## Source

`AudioProvider` reads CoreAudio default output, available output devices, UID/name, scalar volume and mute. HAL callbacks schedule a MainActor task before touching observable state. Listener cleanup retains the exact callback/address used to register. Setters are user-triggered only, validate values and recheck active output ID/UID; UI never optimistically asserts a hardware change succeeded.

SDK authority: current `AudioHardwareBase.h` documents caller-owned CF strings for name/UID. The provider reads `Unmanaged<CFString>?` and consumes the +1 return with `takeRetainedValue`. Generic scalar reads are limited to BitwiseCopyable. Dynamic arrays and AudioBufferList metadata have size/count limits; buffers' audio data pointers are not dereferenced.

## Native read-only evidence, before stereo fallback

- Strict build/package and **33 Swift tests PASS**; signed executable SHA-256 `d47130266729ee61f39a7713c66eae01b67122988d7d9d2fe82667c1280bd093`.
- `read-only-result.json`: production provider saw **4 outputs**; default ID matched an independent CoreAudio sample, mute available/writable reported, master volume unavailable. No setter executed.
- `channel-read-only-result.json`: preferred stereo pair exists; **both channels expose valid scalar values**. This refutes the interpretation that absent master scalar means no software volume.
- Initial UI session encountered AX-unresolved and missing action-capture context. No permissions were changed or desktop/shell UI bypass used. A later fresh read recovered AX; the native Sound sidebar was selected normally. `master-only-baseline.png` shows that **old master-only build**, not the pending stereo version. Selected-device name is covered by an opaque rectangle `[1000,245,1278,298]` in the 1366×1126 capture; raw screenshot was overwritten. It is research evidence, not a shipping asset.
- No output picker choice, mute toggle or volume control was actuated. Old app quit through native menu; zero windows confirmed before replacement.

## Stereo fallback — code/tests and read-only native check complete

- Prefer real master scalar. Otherwise use the preferred stereo pair **only when total output channel count is exactly two**; do not silently change a pair on a multichannel device.
- Read both channel levels and driver dB ranges. Convert each channel's current scalar using that channel's driver scalar-to-dB mapping, validate the result against its range, then retain the mapped dB difference. Do not trust a finite direct dB getter alone: during live HUD QA it returned ~3.455832e30 with noErr despite a -100…0 range; the same driver's conversion yielded -54 dB. The production planning probe reproduced failure before the fix and produced valid fine-step plans afterward without any hardware writes. Scaling normalized percentages is not a substitute for device calibration.
- Known silent channels stay silent. At full silence, only a remembered calibration for the same UID and channel pair permits restoration; no guessed equal balance.
- Reject targets outside channel ranges instead of flattening/clipping balance. Hardware quantizes levels; actual readback, not the requested scalar, drives UI.
- Writes to two channels are not atomic. Recheck the original device before each write; on a failure attempt to restore already-written channels only while that device is still current. Report partial/uncertain outcomes rather than claiming atomic rollback. No automatic retry.
- Native setters, partial-failure rollback and acoustic balance **remain unqualified** until explicitly attended hardware checks. The read-only probe cannot establish them.

**37 strict Swift tests + package PASS.** Production-source probe now reports `volumeAvailable: true`, `volumeUsesStereoCalibration: true`, `volumeWritableReported: true`; independent default-device sample still matches. No device write or capture invoked. Exact new binary SHA-256 `d838bbfacd6e3aa36989ef9592a213a3937de111a9cbecff8f2430c12b4fa474`.

Native app pid 42739, Settings window 19022: fresh AX/screenshot shows stereo volume slider and **49%**, mute and output controls. Only the Sound sidebar was selected; controls were not actuated. Redacted images were opened and inspected. Both background and foreground scroll attempts over blank form content did not establish scrolling; last notice description is partly outside viewport, so Settings layout/scroll remains an open UI finding. This is not full H01/H03 acceptance. The older master-only receipt is historical.

## Remaining acceptance

Native stereo UI, hardware quantization/balance, zero→raise restoration, panned silence, devices that expose only per-channel mute, multichannel-only outputs, hot-plug/ID reuse, driver failure and partial writes, transport/output interaction, live HUD timing/styling, native-HUD suppression, brightness and light/dark/accessibility behavior. Retained scope is unchanged; passing scalar fixtures is not full H01/H03 acceptance.
