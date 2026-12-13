# Mac low-battery alerts

- Default threshold: 20%. Alert when reported integer percentage is strictly below the configured threshold, not at exactly 20%.
- A valid first low sample on battery power alerts immediately, including startup at 19%. A prior above-threshold reading is not required.
- Show the shared low-battery bar/percentage notice for 8 seconds, at battery priority, plus the existing authorized-only system notification path. No new permission request, playback or hardware action.
- No alerts on AC or while charging. Missing percentage is unknown, not zero. Repeated low/unknown samples do not re-alert in the same running episode.
- Rearm when AC/charging is observed or the percentage reaches at least threshold + 3. Disabling/re-enabling alerts also rearms; enable/threshold edits reevaluate the current sample.
- Deduplication is per running app instance, not a persistent across-relaunch latch. A fresh app launch while already low may alert again.
- Saved thresholds are preserved rather than silently migrated. The owner's current threshold can be changed to 20% through native Settings.

Proof: `Tests/CamNotchAppTests/LowBatteryNoticeTests.swift` exercises the production snapshot application path with isolated defaults/tray and an injected notification closure. Fixtures do not mutate physical battery state or deliver real system notifications. Native discharge-low acceptance is distinct; during QA the host was 6% then 11% charging on AC, so no false discharging warning was forced. Binary `29b4f064…` was relaunched; native Settings AX text confirms “Warn below 20%” (no setting mutation needed; defaults active). All 104 strict tests pass.
