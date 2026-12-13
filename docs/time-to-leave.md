# Optional time-to-leave notices

Time-to-leave starts only from **Notices → Enable with One Location Fix**. Opening Settings or starting the app does not create a location manager, request permission, obtain a fix or contact Apple Maps. Enable may request macOS Location permission. The feature is session-only and stops on lock/sleep or app shutdown.

The source is the next selected, non-all-day Calendar event with an EventKit structured geographic location. Plain addresses are not guessed or sent to a geocoder. Calendar selection/authorization gates still apply. A one-shot location fix must be at most 60 seconds old when accepted and is usable for at most 15 minutes; Refresh Location is explicit. Stop clears coordinates and cancels work. Location and routing deadlines are 45 and 30 seconds respectively.

Apple Maps receives the origin and event destination to calculate the selected driving/walking/transit ETA. This does not use WeatherKit, an application backend or a paid WeatherKit entitlement. Network/privacy acceptance is not implied by unit tests. Unsupported routes, denied/revoked access and unavailable estimates remain unavailable.

Only one route calculation can be in flight. The selected event/destination/start/mode identifies the calculation; generation checks reject late results after cancellation. ETA refresh is at most once per five minutes. A valid estimate lasts five minutes. A warning occurs when the current time reaches event start minus ETA minus the selected buffer (0–60 minutes), never after the event has started, once per event/start within the running episode. No title/address/coordinate is persisted or included in the notification. The gate is bounded to 128 retained event keys with two-day pruning.

Lock/sleep clears the live location and route. There is no automatic location restart on wake. System notification delivery follows existing macOS authorization; custom panels obey calendar Focus rules.

## Qualification

`TravelAlertTests` exercises valid/fresh ETA admission, threshold timing, duplicate suppression, stale/invalid estimates, already-started events and coordinate validation. Production-model fixtures verify that the provider starts disabled and does not request location. These are not real EventKit, location-permission or Apple Maps network acceptance.
