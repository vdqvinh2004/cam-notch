# Settings scrolling investigation

## Observation, not yet a confirmed product bug

Automated wheel and Page Down attempts did not move the Notices viewport, including attempts after the exact Settings window was independently confirmed foreground on the current Space. Lower controls exist in accessibility but remained clipped in captured viewports. Earlier off-Space attempts were inconclusive. No permission, Focus read, location fix, sound preview or device write was performed.

## Layout counter-evidence and rollback

The initial hypothesis that grouped `Form` lacked a scroll owner was incorrect. `probes/SettingsScrollLayoutProbe.swift` hosts a multi-section grouped Form in a fixed 530 × 520 offscreen window. AppKit hierarchy inspection finds one native `HostingScrollView`, a 1,832.5-point document, and a 520-point viewport. The fixture can move its native clip view to the lower content. This is synthetic layout evidence, not a real user wheel test.

An experimental outer `ScrollView` generated two nested native scroll owners and did not resolve the observed automated input behavior. It was removed rather than shipped as an unproven fix. All 85 production/test/configuration files match the retained notification-batch source manifest byte-for-byte. The experimental build and its 121 passing strict tests are historical, not a final repair claim.

## Remaining admission

The owner subsequently confirmed real mouse/trackpad scrolling reaches the end of both Notices and Focus. No product layout repair is required. The automated no-motion observation must not be treated as a confirmed app defect. This confirms scrolling reachability only, not activation of every control. Complete keyboard traversal and VoiceOver remain unqualified. No app behavior change or settings migration is claimed.
