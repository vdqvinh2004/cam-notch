# Optional attended AirPods check

Use only when the owner has AirPods available. This checklist does not authorize an agent to pair, connect, disconnect, grant access, change Bluetooth power or alter audio routing.

1. Owner opens **Settings → Connectivity → Enable Monitoring** and handles any Bluetooth consent prompt. Already-connected devices form a silent baseline.
2. Check the connected device name. Battery channels show only accepted system readings; unavailable is legitimate. The AirPods or Beats model symbol comes from the Bluetooth Device ID record (Apple vendor `0x004C` plus product ID), never from the name; rename the pair and check the symbol stays. Compare reported left/right/case values with macOS, noting that both may be cached. Do not interpret missing case data or ambiguous zero as a dead case.
3. Owner performs a normal disconnect/reconnect. Leave each state stable for at least 4 seconds. Expect one notice per stable transition, not repeated notices from the two-second sampling. Quick flaps may be intentionally suppressed.
4. If macOS changes the audio route, distinguish the existing audio-output notice from Bluetooth connection status. The connectivity provider never selects that route.
5. **Stop Monitoring** should clear the connected-device list and stop future connectivity notices. After Stop Monitoring, relaunch should remain off. If monitoring was left enabled, relaunch should restore it only while Bluetooth permission remains granted; it must not request missing permission automatically.
6. If a value/channel is wrong or absent, retain only a redacted description and OS/build identifiers. Never copy Bluetooth addresses or personal device names into evidence. Real failure should remain unavailable; do not guess percentages or add a permission bypass.

Still separate: permission denial/revocation, Bluetooth power changes, sleep/wake and VoiceOver qualification. Hardware observations do not automatically qualify all of B02.
