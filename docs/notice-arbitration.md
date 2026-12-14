# Notch notice arbitration

CamNotch's own policy for which notice shows when several arrive.

- Priority: low battery (Mac or peripheral) > calendar start > connectivity > all other notices (volume, brightness, audio output, power, media, focus, transfer, general).
- Same-priority arrival becomes visible immediately. Same-kind arrival replaces its predecessor, including a suspended predecessor.
- At most one notice per kind is retained. A higher-priority notice cannot be displaced by repeated hardware changes.
- Preempted notices normally retain their original absolute deadlines. On expiry/dismissal, show the highest-priority still-valid notice; newest wins a tie. Never restart stale volume/brightness durations.
- Exception requested by the owner: audio-output notices arriving during a connection HUD wait until the connection HUD finishes, then receive their own display duration. If connection preempts an already-visible output notice, preserve its remaining duration for resumption. Repeated output notices coalesce to the latest. Deferred output entries have a 60-second maximum queue lifetime; dismissal still honors identity. Battery/calendar can interrupt both.
- Invalid durations are rejected without changing visible state. Identity-checked dismissal cannot dismiss a newer replacement.
- Notices do not change the selected activity, pinned state or expanded state. Expanded panels show notices below the activity; expiry removes only that notice area.
- Panel geometry observes notice presence directly. Repeated level updates do not trigger redundant frame animations or a 250ms polling delay. Existing Reduce Motion frame behavior is retained.

Verification: deterministic arbitration tests cover hardware bursts, coalescing, stale dismissal, priority, resumption and expired queues. An isolated app test exercises the production timer-completion caller while an activity is pinned. An offscreen production `NotchView` probe renders Files with a volume footer, timer preemption, resumed brightness, then Files alone; all four captures were inspected. Native packaged-shell open/collapse/reopen preserved Files. The centered connectivity/output queue revision passes 84 core + 13 app tests in binary `ea99d8c6…`. Centered production-view animation samples differ by 4176 then 3440 pixels; corrected probe uses the whole capture rather than the obsolete left-only illustration region. Real AirPods queue timing still needs owner acceptance. Synthetic rendering and native shell checks are not simultaneous physical-key, VoiceOver or lock/sleep acceptance. The timer was removed on 2026-12-11; the timer-completion test and timer-preemption capture above are historical.
