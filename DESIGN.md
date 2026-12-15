---
name: Cam Notch native utility
description: Current implemented native utility system, not full parity approval
colors:
  notch-solid: "#000000"
  notch-overlay: "rgba(0,0,0,0.94)"
typography:
  body:
    fontFamily: "system-ui"
rounded:
  notch-expanded: "32pt"
  artwork: "20% of size"
  drop-target: "14pt"
spacing:
  tight: "8pt"
  group: "12pt"
  related: "16pt"
  work-area: "20pt"
components:
  notch-surface:
    backgroundColor: "{colors.notch-overlay}"
  artwork:
    rounded: "{rounded.artwork}"
    width: "52pt"
    height: "52pt"
  page-dot:
    size: "6pt"
    hitArea: "14pt x 18pt"
---

Shared look and behaviour follow CamKit's [DESIGN.md](https://github.com/vdqvinh2004/cam-kit/blob/main/DESIGN.md), the
standard for every Cam app (owner decision, 2026-12-15). This file adds the notch's own rules and never overrides it.

# Design System: Cam Notch

## Overview

Native macOS utility, grounded in the owner's notch brief. Idle means no visible software panel and no window intercepting menu-bar input. With hover enabled, deliberate pointer entry over the physical camera can reveal a preview; displays without a camera have no idle hotspot. A transient alert or a live activity (call, recording, transfer, capture, an event about to start, the playing track, held files) can surface the island; the user can explicitly open it from the menu bar. A disabled notch stays disabled. Ordinary windows use platform controls and appearance rather than a web dashboard skin. These are extracted current implementation rules, not a declaration of complete visual/functional parity.

## Colors

The notch is dark over native ultra-thin material; Reduce Transparency or the opaque preference makes the overlay solid. Semantic primary/secondary text, accent, warning orange and Low Power yellow come from SwiftUI/system colors. Do not replace those semantic colors with hex approximations from inactive screenshots. Settings and Activity Window inherit the system appearance.

## Typography

System text styles: callout for the expanded leading wing and row titles, caption for metadata, headline for the track title, title2 for the play/pause glyph, a 34-point rounded medium face with monospaced digits for a running countdown. No bundled web font or custom display face. Font sizes and language metrics remain platform-defined, not inferred from scaled captures.

## Layout

AppKit owns the island's frame. On a camera display the two header wings reserve the measured camera gap. On a display without a cutout a visible activity is a capsule inset 4 points from the top. There is no resting island. A notice with a wing form (see the wing rule) takes the compact wings; any other opens a 64-point band and expands compact width to at least 320 points. The workspace is normally 520 points wide, with room for larger camera gaps, and fits the current activity: a short strip for the event, extra room for artwork, the forecast, files and recovery messages. Dimensions are bounded by the selected screen.

Expanded composition is content only, after the expanded Dynamic Island: the leading wing names the activity (source app, calendar name, Files count), the trailing wing holds at most one accessory (playing waveform, minutes to the event, a spinner while the weather refreshes on open, Add Files), and the body holds the activity. No navigation bar, no chevrons, no Settings gear. Pages are the running activities in priority order, then Weather, always last (`PanelPresentation.pages`); expanding opens the page of what the closed notch showed. Six-point page dots under the body show where the page sits and switch on click (one page shows none); swipes and ← / → switch too. Collapse is Escape, a click outside, pointer exit (hover mode) or an accessibility action; Settings and the activity list are in the context menu. Body heights are per state (`ActivityLayout.bodyHeight`): a 60-point status line for anything not yet content, 96 for the player, 64 for the event, 164 for the forecast (the days in columns, as the hours), 112 for files. Not-content states (not connected, unavailable, empty) are one line: a secondary symbol, a title and a caption, and a small capsule action on the right; no tinted icon tiles. There is no persistent battery readout; power events use the ordinary timed notice policy. The notch is always on and opens by hover, click or a swipe down; the menu bar's Enable Notch and Open Notch (⌥⌘N) were removed at the owner's request (2026-12-13), so there is no keyboard-only way to open it (VoiceOver still reaches the island's controls). Settings uses NavigationSplitView with a 170-point sidebar and grouped Forms; native chrome/insets remain system-owned. Its resizing remains unqualified and is not a normative fixed-size rule.

## Elevation & Depth

Native material supplies depth; the custom panel has no extra shadow. No copied imagery or sound. Cam Notch uses a screen-synchronized, critically damped frame spring for entry, hover, expansion and exit. The pointer gets an immediate small widening; a 220 ms dwell opens details when enabled. The panel starts and ends at the camera, without a persistent idle island. Retargeting preserves velocity; Reduce Motion and session suspension settle immediately.

## Shapes

Camera displays have square upper corners and no top outline, so the notch joins the bezel across its full width; displays without a cutout use matching upper and lower radii. The lower curve grows from half the idle height to a maximum of 32 points. Artwork is square, cropped and rounded; decoding uses an ImageIO thumbnail with a bounded pixel size. Ordinary buttons, pickers, lists and Form containers retain native platform shapes.

## Components

- **Wing rule (compact header, activities and notices alike):** the left wing is the activity's mark and its name: the activity's own name or its content (the track's title, the file, the device, the app, the Focus); the right wing is its state and values (a timer, the waveform, minutes to the event, a level as a ring with its number inside and no "%", a word such as Connected, On or Muted, a check). The right wing is optional: an activity or notice with no state or value worth showing has the left wing alone, and the right side stays closed rather than repeating the left or padding it out. The compact-island setting drops the name, never the right wing. Each wing's width fits its content as laid out (measured, 12 points on both sides), never a size set per activity or notice, up to 160 points (a third of the menu bar beside the camera when that is less): a longer name is cut short with an ellipsis (a file's in the middle, to keep its extension). An empty side stays closed. The right wing is short by design: a number, a ring, a timer, one short word (On, Tắt tiếng) or a symbol (✓, ✕), never a sentence. A notice that needs more than this (volume and brightness bars, several devices, an event, a new track) keeps its 64-point row or opens its page.
- **Compact header:** the most important live activity, or a timed notice. An event outranks the track until it starts; a paused track stays five minutes with low, dim bars. The right wing shows the activity (call time, waveform, minutes to the event, file count). Escape, a swipe up and an accessibility action hide it without stopping playback; its page stays. Ended/hidden items do not leave an idle bar. This uses the [iPhone Live Activities](https://support.apple.com/guide/iphone/view-live-activities-in-the-dynamic-island-iph28f50d10d/ios) distinction between alerts and ongoing work,, not a replica of iOS gestures.
- **Expanded surface:** activity identity in the leading wing, one accessory in the trailing wing, the activity, page dots. VoiceOver gets Next/Previous activity, Collapse and Open Settings as actions on the workspace.
- **Player:** 52-point artwork (opens the source app), title and artist — album on one line, transport on the right of the same row, scrubber with the times beside it.
- **Event:** the live event only — calendar-colour bar, title, time range, green Join capsule for meetings or Open Calendar; it appears from the lead time until the event ends.
- **File Tray:** the stack (up to three fanned icons, "Drag to a folder") drags every held file out as a Move, or on click asks for a folder; beside it a horizontal shelf of file-type icons with names; click reveals in Finder, the hover ✕, Delete, the context menu and a named AX action remove the reference. Empty: a dashed drop outline, the platform's own drop cue, with Add Files….
- **Recovery:** native unavailable/permission state, actionable retry/connect where implemented. Missing providers are not represented by working-looking fake controls.

## Do's and Don'ts

- Do keep custom panel ownership in AppKit and controls/text semantics in native SwiftUI.
- Do honor appearance/accessibility settings and retain explicit unavailable/unknown states.
- Do give icon actions meaningful labels and keyboard/window alternatives.
- Don't ship third-party screenshots, imagery, sounds or code.
- Don't canonize current count-localization, Settings-resize or unqualified focus behavior as design decisions.
