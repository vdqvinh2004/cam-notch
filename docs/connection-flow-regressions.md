# Connection and peripheral-warning integration regressions

Production callbacks for connectivity and audio are exercised through `AppModel` without calling `start()`. Fixtures use unique defaults suites, temporary tray paths, synthetic device identities and an injected notification counter; no Bluetooth manager, hardware enumeration, permission prompt or source provider is started.

`ConnectionFlowTests.swift` covers:

- Initial audio baseline remains silent.
- A Bluetooth connection notice stays ahead of its queued audio output, retaining a display interval for that output.
- A disconnect followed by an unknown route and then the Mac route preserves the disconnect notice and queues the Mac icon/name without an initialization volume gesture.
- Session suspension clears current and queued content; empty connectivity updates do not invent a notice.
- Repeated low peripheral samples notify once.
- A warning device disappearing must retract both visible and queued battery warnings, even if other connected devices remain. Unrelated devices must not keep a disconnected device's cached warning alive.

## Reproduced defect and correction

Before the correction, disconnecting the warning device while another device remained connected left its battery notice visible; a warning queued behind a timer could also resume after disconnect. Both cases failed the production-model regression fixtures.

The model now retains the IDs associated with the displayed warning payload (memory-only, at most the three displayed warning lines). Every sample revalidates those IDs against connected devices and retires that notice kind, including queued content, if a referenced device disappears. An unrelated disconnection does not retract a valid warning. Disabling warnings or changing their threshold clears the previous warning; suspension/shutdown clears presentation tracking. Episode deduplication remains owned by `PeripheralLowAlerts`.

These are production-model integration contracts, not actual AirPods, reading-freshness, route timing, acoustic, TCC or native notification-delivery acceptance. Do not change system routes or reconnect hardware just to run these tests.
