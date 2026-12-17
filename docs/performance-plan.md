# CamNotch performance plan — baseline v1.2.1

Aim for 100× fewer avoidable operations in specific paths. Keep all features, permission boundaries, privacy indicator freshness, signing, accessibility and visual identity. A 100× smaller entire app would require at most 48,398 bytes, less than the current fallback icon alone. Do not count Debug-to-Release savings, turning off features, or moving files out of the bundle as optimizations.

## Baseline and first experiment

Local release archive `dist/CamNotch-1.2.1-macos-arm64.zip`, tag `v1.2.1` (`7a93e81`), matched its SHA-256 sidecar. App bytes count regular files once, excluding symlinks, not APFS allocation. The installed 1.2.0 executable matches the local Debug UUID and differs from the published 1.2.0 binary. Neither the installation nor `build/CamNotch.app` is a release baseline.

| Item | Bytes | Compressed bytes in ZIP |
| --- | ---: | ---: |
| Release application | 4,839,815 | 3,147,665 (whole archive) |
| Executable | 2,373,728 | 950,210 |
| Assets.car | 2,111,976 | 2,057,629 |
| MediaRemoteAdapter | 190,432 | 49,040 |
| Fallback icon | 60,896 | 60,448 |

The installed 1.2.0 Debug application measures 11,176,087 bytes versus 4,800,865 for its same-version release. An isolated SDK 27.2 `actool` comparison on the original icon produced 2,111,976 bytes normally and 1,933,704 with `--optimization space` (−8.44%). Fallback icon bytes matched. No candidate archive or icon visual equivalence established yet.

### Running installation: exploratory sample only

One 30.01 s observation of installed **1.2.0 Debug**, with no controlled workload. CPU is the mean percentage of one core; memory is the end sample, not the peak. Wakeups are process counter deltas, not energy use.

| Process | CPU | RSS (MiB) | Physical footprint (MiB) | Interrupt wakeups | Package-idle wakeups |
| --- | ---: | ---: | ---: | ---: | ---: |
| CamNotch | 0.6563% | 44.22 | 22.53 | 67 | 7 |
| Media adapter (Perl) | 0.0000% | 11.31 | 5.89 | 0 | 0 |

The helper accounted for about 21% of summed footprints but no measurable CPU in this interval. Profile the main process first. Do not use this sample to claim release savings or infer which code caused the wakeups.

## Work in order

1. **Record a like-for-like release baseline.** Use the tag and candidate with the same SDK, arm64, signing, machine, power state, displays and preferences. Build to separate temporary `CAMNOTCH_APP` paths with `CONFIGURATION=release sh scripts/build-app.sh`. No `release.sh`, installation, permissions, production profile writes or live lock/sleep actions. Separate QA instrumentation from shipping bytes. Count CamNotch and the persistent media child separately; record transient children for command tests.
2. **Reduce packaged bytes.** In `scripts/build-app.sh` compare `actool --optimization space`, then Swift `-Osize` versus `-O` and adapter `-Os`, one at a time. The release linker already passes `-S -x`. Keep the macOS 15 fallback, languages, licenses and framework. Check icon appearance, launch, media commands, signature and extracted ZIP before accepting. First goals: app −8%, ZIP −6% versus 1.2.1, without startup or interaction regression.
3. **Eliminate idle work.** Instrument `AppModel.tick()` before replacing its 1 s loop. Use one-shot notice expiry, minute/hour boundaries and next-due work. Keep active transfers, ringing and in-call updates at their required cadences. In `CaptureProvider`, skip screen queries only when no consumer needs them, including the combined read. Preserve the existing 2 s indicator check while needed; don't slow privacy signals to meet power targets. Test toggles, cancellation, late callbacks, sleep/wake and time changes using fixtures.
4. **Move repeated calendar work out of the hot path.** `CalendarProvider.refresh()` queries seven days on the main actor every minute. Cache the projection for milestones by effective event changes; schedule alerts from actual boundaries. Coalesce store notifications and maintain a bounded reconciliation path for rolling windows. Preserve prompt revocation cleanup and never show stale private data. If measurements justify background reads, confine EventKit objects to one owner and pass value snapshots only. Test time zones, DST, edits and selection changes.
5. **Share display and layout work.** `NativeShell` currently scans the window list per controller at activation/Space changes and again after 800 ms. Skip when unused, share a snapshot across displays, merge overlapping follow-ups without losing the final check. Compute live candidates and wing geometry once per layout pass. Preserve existing on-demand pointer monitors, display-link shutdown and compositor-driven progress. Test 1/2 displays, full-screen transitions with and without AX, hover between bubble and notch, drag and keyboard focus.
6. **Bound media memory and main-thread work.** Measure `MediaProvider.receive` parsing, buffer high-water mark, retained artwork and helper lifetime. Preserve the existing 256 px thumbnail and stream protocol. Drop superseded decode work, limit concurrent decodes and avoid repeat parsing of unchanged artwork if profiling warrants it. Only stop the stream when no consumer needs it, including expanded controls and lock widgets. Verify rapid changes, pause, seek, reconnect, malformed input and no stale artwork.
7. **Check results after each change.** Run `swift test`, CamKit checks, `codesign --verify --deep --strict` before and after `ditto -c -k --keepParent` and extraction. Check light/dark, Reduce Motion, keyboard and accessibility in isolated scenes. Reject misleading savings, lost notifications, delayed permission handling or visible regressions.

## Implementation tickets and acceptance gates

Each row is a separate decision. The first batch is 1a, 2a, 4a and 6a. Freeze the release archive and use 1a to compare it with a separately built candidate; don't compare the changing working tree with itself. The coordinator owns this plan, integration, cross-cutting changes, the build directory and serialized SwiftPM checks. Workers get exclusive paths, not permission to install, publish or change user settings. Keep changes uncommitted for review.

| ID | Small change and owner boundary | Proof required before proceeding |
| --- | --- | --- |
| 1a | Add an offline ZIP inventory probe in `probes/` for baseline and candidate. | Reproduce the table above. Cover links, missing entries, zero differences and a changed fixture. Reject invalid inputs; do not extract or execute payloads. |
| 1b | Coordinator: pin release hashes and collect timing counters for the touched paths in isolated fixtures. | Record configuration, repetitions, input sizes, correct output and raw paired results. Keep the uncontrolled 1.2.0 observation separate. |
| 2a | Change release icon compilation in `scripts/build-app.sh` only. | Compare the two catalogs from identical sources, verify matching fallback, unchanged Debug and valid shell syntax. Visual/signature checks belong to 7b. |
| 2b | After 1a and 2a, test compiler flags individually on isolated builds, never by changing the published tag. | Keep a flag only with a measurable net gain and no failed tests, degraded interaction or dropped symbols required by the adapter. |
| 3a | After 4a review, gate unused screen indicator reads, both periodic and combined, in `AppModel` and `CaptureProvider`. | Test screen off with calls on, on/off/on during an in-flight read and suspended/resumed sessions. No stale screen state, missing mic/call updates or new permissions. |
| 3b | After 3a, measure remaining idle callbacks. Extract only the deadlines that actually save wakeups. | Fake clock: expiry, back-to-back notices, ringing, transfers, minute/hour rollover and clock jumps. Never remove the tick until all its clients have a tested wake path. |
| 4a | Cache the calendar milestone input projection on effective change in the calendar provider; consume in `AppModel.tick`. | Unchanged 100-event fixture over 600 ticks including 10 equivalent refreshes; compare outputs with the old calculation. Revocation, invalid selection, changed dates and all-day transitions invalidate correctly. |
| 4b | Only after 4a, measure store refresh cost and duplicate events; decide if coalescing is justified. | Keep immediate revocation handling, rolling seven-day coverage and correct alerts across edits, wake and clock changes. No live EventKit access in fixtures. |
| 5a | Coalesce overlapping 800 ms full-screen follow-ups in `NativeShell`; avoid scans when hiding is disabled. | Fake scheduler: burst, final delayed check, stop, and re-enable. Do not skip the first necessary check or let stale callbacks update a replaced controller. |
| 5b | Profile duplicate window snapshots and candidate/wing layout evaluation before broader sharing. | Compare single and multiple displays, immediate and final states, detached pill and live/hidden activities. Keep sharing local to a pass unless invalidation is proven. |
| 6a | Bound media line framing in `MediaProvider` and exercise the parser with synthesized chunks. | Preserve all valid lines and order. Discard an oversized frame through its newline, accept the next frame, reset on relaunch and avoid rescanning a growing prefix. |
| 6b | Measure thumbnail work under burst changes before limiting it to one current and one latest pending decode. | No obsolete result after stop, reconnect or clearing artwork. Preserve stream deltas, controls and bounded thumbnail dimensions. |
| 7a | After each batch, coordinator reviews the scoped diff and runs offline tests; independent review of changed paths follows integration. | List passing, failing and unavailable checks separately. Hold changes whose correctness or performance cannot be substantiated. |
| 7b | Compare clean Release builds and ZIP contents, verify signatures and inspect native QA scenes in isolation. | Publish a before/after report with measurements and gaps, not a release. Defer real permission, hardware and lock/sleep trials unless separately authorized. |

## Offline results against v1.2.1

These are component measurements, not whole-app multipliers. No installation, user media, live calendar, or lock/sleep trial is needed for these comparisons.

| Workload | Before | Candidate | Interpretation |
| --- | ---: | ---: | --- |
| Timed calendar projection, 100 entries, 600 simulated ticks, 10 equivalent refreshes | 600 builds | 1 build | Same alert outputs; cache stores ordered timed IDs and dates, not titles or links. |
| `CalendarMilestones.observe`, 600 ticks, no deadlines in range | 29.622 ms | 8.356 ms | Median thread CPU, −71.8%. |
| Same with 300 alerts | 30.697 ms | 9.721 ms | Median thread CPU, −68.3%. |
| 1 MiB media line, 4 KiB chunks | 245.417 ms | 1.980 ms | Framing median, 124×; p95 256.621 vs 2.201 ms. |
| 1 MiB media line, 16 KiB chunks | 65.613 ms | 1.959 ms | Framing median, 33.5×. |
| 256 KiB media line, 4 KiB chunks | 17.515 ms | 0.503 ms | Framing median, 34.8×. |
| 300-byte single frame | 631.0 ns | 593.4 ns | Framing median, 1.06×. |
| 20 rapid artwork changes, gated fake decoder | 20 starts | 2 starts | Peak concurrency 20 vs 1. Only the final requested image delivered. Not an RSS measurement. |
| Screen activity hidden, calls enabled, startup plus 30 periodic checks | 31 expected reads | 0 observed | Fake readers; all 31 reads preserved when enabled. A previously started system read may finish, but its stale screen result is dropped. |
| Five Space/app changes inside 800 ms | 5 delayed checks | 1 delayed check | Per controller; immediate checks retained. No scans while full-screen hiding is disabled. |

**Method.** Apple M5, Swift 6.4.2, `-O`, five alternating pairs. Calendar: three warm-up pairs, prime then 600 one-second steps with 100 prepared events. Deadline keys now format only inside the time window and below the 2,048-entry limit. A separate 114,800-step differential found no alert count/stage differences. At capacity, retained key membership can differ because dictionary iteration order varies even between two baseline instances. The 1 s tick remains in place for expiry, permission checks and timing-sensitive clients. No wakeup reduction is claimed from the calendar timings.

Media: one warm-up, separate Swift module, identical counts, byte totals and FNV checksums. Medians are per-operation batch timings (20 batches for 1 MiB, 40 for 256 KiB and 200 for the 300-byte case). Excludes transport, JSON, artwork and UI. Newline framing skips an entire line over 16 MiB even if the delimiter arrives in a later read. The next valid frame recovers. Layout formula comparison covered 245,760 synthetic cases without mismatch; this does not test live AppKit or cross-display timing.

**Flags held back.** Swift `-Osize` reduced the isolated baseline executable from 2,368,648 to 2,104,840 bytes, but estimated total ZIP savings were only 2.4%, and some Core microbenchmarks slowed by up to 8% over three rounds. Keep `-O`. Adapter `-Os` saved 33,408 bytes before release signing, about 0.3% estimated ZIP savings. Keep current adapter flags until loader, callback and command behavior are verified on supported systems. Do not count either experiment as shipped savings.

### Integrated candidate and remaining checks

The local QA build keeps version 1.2.1 (9) for comparison and must not replace the published artifact. The baseline is the release ZIP above, not the installed Debug build. `probes/compare-release-size.py` reported:

| Item | Baseline bytes | Candidate bytes | Change |
| --- | ---: | ---: | ---: |
| ZIP | 3,147,665 | 2,963,587 | −5.85% |
| Regular app files | 4,839,815 | 4,698,407 | −2.92% |
| Executable | 2,373,728 | 2,410,592 | +1.55% |
| Asset catalog | 2,111,976 | 1,933,704 | −8.44% |

Both package goals were missed. Icon compression more than offset the 36,864-byte executable increase. The fallback icon was unchanged. Candidate archive SHA-256: `5917403a3bef2d87d4c0dc0383823bc8b8d35e90b198731467fbf34b9e1d8fd2`.

- 182 tests passed in Debug and the same 182 in Release. CamKit source and app checks passed, as did strict deep signature checks before and after ZIP extraction. Both inventories matched (36 entries including 3 internal symlinks).
- Cross-review caught stale capture reads across off/on, a mixed-optimization Swift default-closure crash and duplicate artwork storage. The final stream keeps only decoded artwork across deltas. An isolated check of the integrated code passed 100 unchanged-artwork updates and reconnect with one image delivery and shared storage. No whole-process memory claim follows.
- No `-Osize` or adapter flag change, no shared cross-display cache and no general scheduler replacement. The QA scene starts real providers before staging; the candidate was not launched against the owner's profile. Live visuals, keyboard/AX, device behavior, startup and interaction latency, idle CPU, wakeups, power and process footprint remain unmeasured on the candidate. Use isolated profiles or separately authorized trials before claiming these improvements.

## Measurement and decision rules

- Alternate 5 paired runs per scenario after warm-up. Use 5 minutes for steady-state counters; repeat interactions at least 100 times per build for p50/p95. Include idle closed, music playing/paused, track changes, expanded panel, transfer, calendar with 100 events, notice bursts, display changes and synthetic capture transitions. Separate intentional hover delays and animation duration from input-to-first-frame work. Use no personal media, calendar contents or window titles in logs.
- Record CPU seconds per minute, interrupt and package-idle wakeups, RSS and physical footprint, peak memory and retained memory after repeated cycles, main-thread stalls and missed frames. Measure power separately; wakeups are not joules. Initial goals: −50% idle CPU and interrupt wakeups, −20% media peak footprint, −30% p95 processing time. No p95 latency regression over 5% in other workloads; investigate noise before accepting small gains.
- **100× test:** in a stable 10-minute fixture with authorized, unchanged calendar entries, count milestone projection builds, not alerts. Current loop nominally rebuilds ~600 times. Target ≤6 including the initial projection; verify actual baseline and require identical alert output including boundary cases. For unused screen checks with call monitoring on and screen activity off, target zero if no other consumer needs the signal. Report eliminated work as counts, not a whole-app speedup.
