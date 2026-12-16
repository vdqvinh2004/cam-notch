# Notch notice arbitration

CamNotch's own policy for which notice shows when several arrive.

- Announcements (everything except volume and brightness levels) wait their turn in one queue (owner's decision, 2026-12-16). None interrupts the one showing; when it ends or is dismissed, the next comes up and gets its whole display interval.
- Queue order: low battery (Mac or peripheral) > calendar > connectivity > all other announcements (audio output, power, media, focus, transfer, hourly, general); arrival order within a priority.
- A newer announcement about the same thing (same kind, and for connectivity the same device, for a finished file the same file) replaces the older one: in place when queued, at once with a fresh interval when showing. Different devices and different files each get their own turn.
- An announcement that waited 60 seconds is dropped as old news. Dismissal honors identity.
- Volume and brightness HUDs answer a gesture, so they show at once and replace each other. The announcement they interrupt goes back to the head of the queue with the time it had left (at least 1 second). A HUD never interrupts a low-battery warning and is never queued: a stale level is dropped.
- An audio-output notice for the device whose connection is showing or queued is not shown; a connection drops a queued or showing output notice for the same device.
- Invalid durations are rejected without changing visible state. Identity-checked dismissal cannot dismiss a newer replacement.
- Notices do not change the selected activity, pinned state or expanded state. Expanded panels show notices below the activity; expiry removes only that notice area.
- Panel geometry observes notice presence directly. Repeated level updates do not trigger redundant frame animations or a 250ms polling delay. Existing Reduce Motion frame behavior is retained.

Verification: deterministic arbitration tests cover hardware bursts, coalescing, stale dismissal, priority, resumption and expired queues. An isolated app test exercises the production timer-completion caller while an activity is pinned. An offscreen production `NotchView` probe renders Files with a volume footer, timer preemption, resumed brightness, then Files alone; all four captures were inspected. Native packaged-shell open/collapse/reopen preserved Files. The centered connectivity/output queue revision passes 84 core + 13 app tests in binary `ea99d8c6…`. Centered production-view animation samples differ by 4176 then 3440 pixels; corrected probe uses the whole capture rather than the obsolete left-only illustration region. Real AirPods queue timing still needs owner acceptance. Synthetic rendering and native shell checks are not simultaneous physical-key, VoiceOver or lock/sleep acceptance. The timer was removed on 2026-12-11; the timer-completion test and timer-preemption capture above are historical.
