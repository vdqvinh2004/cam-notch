# Cam Notch
<!-- impeccable:product-schema 1 -->

## Platform
Native macOS. This project's macOS platform requirements override web/mobile-only skill taxonomies.

## Stack
Swift 6, SwiftUI content and native Settings, AppKit panel/window ownership. Swift Package Manager with a local .app packaging script; CamKit (the Cam Group's shared package) and the bundled mediaremote-adapter are the only dependencies.

## Users and purpose
A notch utility that turns the MacBook camera housing into a Dynamic Island for live activities and system notices. Current priority is functional completeness and polish on the host macOS 27. Older macOS 15/26 runtime qualification is deferred, not a blocker for current development.

## Capabilities and constraints
Live activities first, after the Dynamic Island: on 2026-12-11 the owner removed the timer, the month calendar, the upcoming-events list, time-to-leave ETA and the Activity Window. No licensing and no backend of its own. Direct Apple services are allowed; credentials/entitlements still required where applicable. No copied app source, assets, sounds or branding. No automatic permission grants, audio capture, lock/sleep or update replacement during development.

## Operating context
Menu-bar utility; compact and expanded notch, persistent activities and transient status, multiple displays. Settings and all primary actions need native keyboard/accessibility alternatives. Unavailable/unknown is distinct from valid empty/off state.

## Brand commitments
The Dynamic Island on iPhone and native macOS Settings are the reference, not an invitation to invent a new visual metaphor. Cam Notch is a working product name, not a final brand decision. Use system typography, SF Symbols and native control conventions. No third-party screenshots, imagery or code ship in the app.

## Data
No fabricated media, weather or calendar data in production UI.

## Accessibility
Keyboard access via menu commands/Settings, semantic controls, labeled icon actions, Reduce Motion/Transparency, and system appearance for ordinary windows. Custom notch uses a readable dark surface; never impersonates login/password UI.

## Open decisions
Final branding, signing/distribution, update feed, Apple developer entitlement provisioning. None authorizes silently removing a retained feature.
