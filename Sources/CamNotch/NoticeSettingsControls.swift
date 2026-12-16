import SwiftUI
import CamNotchCore

struct NoticeSettingsControls: View {
    @Bindable var model: AppModel
    var body: some View {
        Section {
            Toggle(tr("Low-battery notices"), isOn: $model.preferences.batteryAlerts)
            Toggle(tr("Power and accessory battery notices"), isOn: $model.noticePreferences.powerNotices)
        } header: {
            Text(tr("Mac and peripherals"))
        } footer: {
            Text(tr("Warnings come when macOS warns of low battery, about 20 minutes before it runs out. Power notices cover charging, Low Power Mode, a full battery and low accessory batteries. Accessory levels may be out of date; an unknown level never means 0%."))
        }
        Section {
            Toggle(tr("Calendar event starting"), isOn: $model.calendarAlertsEnabled)
            Toggle(tr("Calendar event upcoming"), isOn: $model.noticePreferences.calendarUpcoming)
            Stepper(trf("Lead time: %lld min", model.noticePreferences.calendarLeadMinutes), value: $model.noticePreferences.calendarLeadMinutes, in: 1...120)
            Toggle(tr("Hourly chime"), isOn: $model.noticePreferences.hourlyChime)
            Toggle(tr("Now Playing track changes"), isOn: $model.noticePreferences.mediaChanges)
        } header: {
            Text(tr("Calendar and media"))
        } footer: {
            Text(tr("Calendar notices show counts, never event names. Chimes missed during sleep are not played later."))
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
            Text(tr("Reads the Mac's local Focus files only when you ask, and keeps mode names in memory. Changes nothing and asks for no extra access. Off at every launch. While a Focus is on, only battery, power, connection, volume and brightness notices show."))
        }
    }
}
