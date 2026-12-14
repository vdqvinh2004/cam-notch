import SwiftUI
import CamNotchCore

struct NoticeSettingsControls: View {
    @Bindable var model: AppModel
    var body: some View {
        Section {
            Toggle(tr("Low-battery notices"), isOn: $model.preferences.batteryAlerts)
            Stepper(trf("Warn below %lld%%", model.preferences.lowBatteryThreshold), value: $model.preferences.lowBatteryThreshold, in: 5...50, step: 5)
                .enabled(model.preferences.batteryAlerts)
            Toggle(tr("Power connected / battery power"), isOn: $model.noticePreferences.powerChanges)
            Toggle(tr("Low Power Mode changes"), isOn: $model.noticePreferences.lowPowerChanges)
            Toggle(tr("Battery fully charged"), isOn: $model.noticePreferences.fullyCharged)
            Toggle(tr("Peripheral low-battery warnings"), isOn: $model.noticePreferences.peripheralLowBattery)
            Stepper(trf("Peripheral threshold: %lld%%", model.noticePreferences.peripheralThreshold), value: $model.noticePreferences.peripheralThreshold, in: 5...50, step: 5)
                .enabled(model.noticePreferences.peripheralLowBattery)
        } header: {
            Text(tr("Mac and peripherals"))
        } footer: {
            Text(tr("Peripheral readings may be cached. Unknown channels never mean 0%. Bluetooth access and device batteries are in Devices."))
        }
        Section {
            Toggle(tr("Calendar event starting"), isOn: $model.calendarAlertsEnabled)
            Toggle(tr("Calendar event upcoming"), isOn: $model.noticePreferences.calendarUpcoming)
            Stepper(trf("Lead time: %lld min", model.noticePreferences.calendarLeadMinutes), value: $model.noticePreferences.calendarLeadMinutes, in: 1...120)
            Toggle(tr("Calendar event ended"), isOn: $model.noticePreferences.calendarEnded)
            Toggle(tr("Hourly chime"), isOn: $model.noticePreferences.hourlyChime)
            Toggle(tr("Now Playing track changes"), isOn: $model.noticePreferences.mediaChanges)
        } header: {
            Text(tr("Calendar and media"))
        } footer: {
            Text(tr("Calendar notices show counts, never event names. Chimes missed during sleep are not played later."))
        }
        Section(tr("Presentation")) {
            // Volume and brightness keep their own short time; every other notice shares one.
            duration(tr("Volume / brightness duration"), value: $model.noticePreferences.hudDuration)
            duration(tr("Other notices duration"), value: Binding(get: { model.noticePreferences.statusDuration }, set: { value in
                model.noticePreferences.statusDuration = value
                model.noticePreferences.calendarDuration = value
                model.noticePreferences.mediaDuration = value
            }))
            Picker(tr("Level style"), selection: $model.noticePreferences.style) {
                Text(tr("White")).tag(NoticePreferences.Style.white)
                Text(tr("Accent")).tag(NoticePreferences.Style.accent)
                Text(tr("Glow")).tag(NoticePreferences.Style.glow)
                Text(tr("Decibel (volume)")).tag(NoticePreferences.Style.decibel)
            }
            Picker(tr("Level animation"), selection: $model.noticePreferences.speed) {
                Text(tr("Smooth")).tag(NoticePreferences.Speed.smooth)
                Text(tr("Fast")).tag(NoticePreferences.Speed.fast)
                Text(tr("Instant")).tag(NoticePreferences.Speed.instant)
            }
            Toggle(tr("Show level percentage"), isOn: $model.noticePreferences.showPercentage)
            Toggle(tr("Show level symbol"), isOn: $model.noticePreferences.showHUDSymbol)
            Toggle(tr("Show audio-output name"), isOn: $model.noticePreferences.showOutputName)
            Toggle(tr("Notice sounds"), isOn: $model.noticePreferences.sounds)
        }
    }
    private func duration(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            // The locale writes the unit (1.5s, 1,5 giây); VoiceOver reads it whole.
            let seconds = Measurement(value: value.wrappedValue, unit: UnitDuration.seconds)
            Text(seconds, format: .measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(1)))).monospacedDigit()
            Stepper(title, value: value, in: 0.5...15, step: 0.5).labelsHidden()
                .accessibilityValue(Text(seconds, format: .measurement(width: .wide)))
        }
    }
}

struct FocusSettingsControls: View {
    @Bindable var model: AppModel
    var body: some View {
        Section {
            Text(model.focus.status)
            if model.focus.requested {
                Button(tr("Stop Focus Observation")) { model.stopFocusObservation() }
            } else {
                Button(tr("Read Local Focus State")) { model.startFocusObservation() }
            }
        } header: {
            Text(tr("Focus observation — optional"))
        } footer: {
            Text(tr("Reads the Mac's local Focus files only when you ask, and keeps mode names in memory. Changes nothing and asks for no extra access. Off at every launch."))
        }
        Section {
            Group {
                Toggle(tr("Mac and peripheral battery"), isOn: $model.noticePreferences.focusBattery)
                Toggle(tr("Bluetooth connections"), isOn: $model.noticePreferences.focusConnectivity)
                Toggle(tr("Brightness"), isOn: $model.noticePreferences.focusDisplay)
                Toggle(tr("Volume and audio output"), isOn: $model.noticePreferences.focusSound)
                Toggle(tr("Calendar"), isOn: $model.noticePreferences.focusCalendar)
                Toggle(tr("Track changes"), isOn: $model.noticePreferences.focusMedia)
            }
            .enabled(model.focus.requested)
        } header: {
            Text(tr("Allow while Focus is active or unknown"))
        } footer: {
            Text(tr("Applies only while Focus observation is on. An unknown Focus state counts as on."))
        }
    }
}
