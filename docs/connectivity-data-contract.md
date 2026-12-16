# Connectivity and peripheral battery contract

## Sources and consent

- Public `IOBluetoothDevice.pairedDevices`, `isConnected`, `name` and `addressString` provide paired-device identity and connection state. macOS pairing records can be machine-wide; only connected entries are shown, names/addresses remain memory-only.
- Explicit **Enable Monitoring** saves owner opt-in and creates a CoreBluetooth manager to request authorization/read power state. At launch, monitoring resumes only if opt-in is saved and Bluetooth authorization is already allowed. Missing/denied permission never triggers an automatic request. Names, addresses and battery values are not persisted. No BLE scan, inquiry, pairing, connection or output switch is performed.
- Authorization and powered-on state are checked before every sample. Stop Monitoring clears saved opt-in and runtime state; ordinary app shutdown tears down runtime state but preserves the preference. Teardown removes the manager delegate, cancels polling, clears devices and resets transition history. Callback identity prevents a superseded manager from updating a newer session.
- Sample every 2 seconds, capped at 64 paired records. This is bounded paired-device observation, not comprehensive discovery of all nearby/BLE/AirPlay devices.

## Connection notices

- First sample is a baseline: existing connections do not become new-connect notices.
- An identity-set change must remain present across samples for at least one second before announcement. Transient disconnect/reconnect cycles are suppressed; a stable cycle can produce one disconnect and one connect.
- A gap over 10 seconds or clock rollback rebaselines without replay. Power/authorization transitions reset history.
- Battery or name changes alone never produce connect notices. Multiple changes in one sample become an aggregate notice. Notice kind `connectivity` queues behind battery/calendar warnings and ahead of other announcements (see `notice-arbitration.md`). An output switch to a Bluetooth device that monitoring has not yet reported connected is left to its connection notice, so connecting AirPods shows one notice.
- Connection state is independent of current audio route. Existing CoreAudio output notices remain separate; this provider never claims a connected device is the active output.

## Connection presentation

The owner reported that the connection HUD appeared with real AirPods on the earlier binary. This is not battery or animation qualification. New source carries a typed connection payload, showing name/status and available battery channels (no cached battery values on disconnect). Bluetooth Assigned Numbers class metadata selects an independent symbolic two-earbud illustration for headset/hands-free/headphones classes; all other devices use a generic SF Symbol. It does not identify AirPods generation/model from a name.

The illustration/text cluster and its name/status/battery lines are centered, rather than left-pinned across the notice width. The 2D illustration enters with a short scale/rotation/translation spring on connect, a softer ease-out on disconnect, then stops. There is no repeating animation. Each distinct connection notice owns its entrance task; removal cancels stale work. Reduce Motion displays the settled state immediately. Packaged animation binary: `fc72c990…`, relaunched compact with monitoring off.

## Audio-route initialization versus volume gestures

Owner reported an unexpected volume bar during AirPods connection. A deterministic production `AppModel.handleAudioChange` fixture reproduced a concrete path: a new output initially has unknown level/mute, then publishes its baseline and synchronized level. The old callback emitted volume notices for both. This synthetic path explains a possible source; the real CoreAudio callback sequence was not captured.

The shared audio callback now remembers the last known output across temporary nil samples, so headphones → no output → built-in speakers still emits an output notice, while a transient outage of the same route does not invent a switch. Initial startup remains silent. It treats unknown→known volume/mute samples as baselines and suppresses passive volume notices for one second after output identity changes. Route notices remain distinct. Known→known volume and mute changes after that interval still produce HUD notices; hardware actions are never suppressed by this policy. Deliberate volume changes within the one-second interval can therefore lack the app HUD (system controls still apply). This is a bounded settling policy, not proof that every delayed driver update is distinguishable from a user gesture.

## Audio-output icon presentation

Audio-output notices now retain the device name but replace the generic text heading with an icon. Built-in outputs use a Mac symbol unless a headphone terminal is reported. Other outputs prefer the native device icon URL supplied by public CoreAudio `kAudioDevicePropertyIcon`; this lets macOS supply an AirPods-specific image without parsing a personal device name or guessing a model. If no supported local icon is available, terminal metadata selects headphones/speaker; unknown devices use a generic output symbol.

Icon loading accepts local regular files only, reads at most 4 MiB plus a sentinel byte, and decodes a thumbnail capped at 128 pixels. Missing/invalid/remote/oversized resources fall back to SF Symbols. CoreAudio's returned CFURL is caller-owned and released after use. No icon asset is bundled from another app. The typed icon/name payload survives the connection-before-output queue; accessibility retains Audio output plus the device name. Binary `49e0ff1e…` passes 86 core + 16 app strict tests and was relaunched compact; fallback production-view renders inspected. Actual AirPods-specific system icon availability remains to be checked.

## Battery boundary

The installed runtime class metadata exposes `batteryPercentSingle`, `batteryPercentLeft`, `batteryPercentRight`, `batteryPercentCase` as unsigned-byte getters (`C16@0:8`). These are **private APIs**, not documented support guarantees. A small Objective-C boundary invokes only this allowlist, only when the selector exists and method signature is exactly a zero-argument unsigned-byte getter. Exceptions and signature mismatches yield no value.

- Only 1…100 is accepted. Zero is conservatively unavailable because missing values may be represented as zero; 255 and all out-of-range data remain unavailable. A genuinely empty battery may therefore be shown as unavailable until the ABI is hardware-qualified.
- Do not convert headset scales, infer a model from its name, invent a case reading, or treat missing channels as zero.
- Values may be cached. No verified age is available; UI explicitly states freshness cannot be verified. No explicit active battery request is made. Private getter internals and cache behavior are not hardware-qualified.
- No device name, address or battery state is persisted or logged by the provider. No telemetry/backend.

## Qualification limits

Strict verification now passes 80 core + 12 app tests. Production-view synthetic animation samples differ at 3887 then 3804 illustration pixels, with Reduce Motion off on the host; this demonstrates component animation, not physical-key/full-panel or Reduce Motion comparison acceptance. Native default-off Connectivity Settings fits 740×610 in binary `47a77e55…`; Enable was not clicked. Owner checklist: [attended check](connectivity-attended-check.md).

Pure transition tests and synthetic Objective-C getter fixtures are not AirPods/hardware acceptance. Real AirPods single/left/right/case mapping, freshness, disconnect/reconnect, authorization denial/revocation and Bluetooth off/on remain to be attended-tested. No such hardware actions are authorized by a build or fixture PASS. Low-peripheral-battery notices are now implemented (see [connection-flow regressions](connection-flow-regressions.md)); custom/3D assets and comprehensive route coverage remain in B02 scope, not implemented here.

Persisted opt-in and nil-route-gap revision: binary `40c40063…`, 84 core + 14 app tests pass; Connectivity Settings checked at 740×610 with monitoring off and saved-choice copy visible. Enable was not clicked. Authorized auto-resume and actual AirPods return-to-speakers remain native acceptance tasks.

Primary public references:
- https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice
- https://developer.apple.com/documentation/corebluetooth/cbmanager/authorization
- Installed SDK `IOBluetooth.framework/Headers/objc/IOBluetoothDevice.h` documents machine-wide pairing records and connection notification semantics. Local class metadata inspection did not enumerate devices or invoke battery getters.

## Model from the Device ID record

AirPods, Beats, Magic Mouse and Magic Trackpad models are told by the public Bluetooth Device ID record (SDP service `0x1200`), read through `IOBluetoothDevice.services`: vendor ID source `1` (Bluetooth SIG) with vendor `0x004C` (Apple) yields `ConnectedPeripheral.appleProductID`. A connected device with no cached records gets one `performSDPQuery`; the next refresh reads them. Names are never parsed for a model, so a renamed pair keeps its symbol. Apple publishes no product ID list: the table in `Connectivity.swift` (`0x2013` and `0x2024` checked on a Mac) is extended as models ship, and an unknown ID falls back to the Bluetooth class symbol. Audio outputs find their device by the address that starts a Bluetooth output's Core Audio UID, then draw the same model symbol; the Core Audio icon still comes first. The notice queue ties an output to its connection the same way, so a renamed pair is not announced twice and a namesake is not swallowed.
