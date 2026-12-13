import SwiftUI

struct CalendarSelectionSheet: View {
    let provider: CalendarProvider
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Choose Calendars")).font(.title2)
            if provider.selectionInvalid {
                Text(tr("The saved selection could not be read. Events are hidden until you choose how to recover."))
                    .foregroundStyle(.secondary)
                Button(tr("Show All Calendars")) { provider.resetCalendarSelection() }
            } else if provider.calendars.isEmpty {
                ContentUnavailableView("No calendars available", systemImage: "calendar")
            } else {
                List(provider.calendars) { calendar in
                    Toggle(isOn: Binding(
                        get: { provider.isCalendarIncluded(calendar.id) },
                        set: { provider.setCalendar(calendar.id, included: $0) }
                    )) {
                        HStack {
                            Circle().fill(Color(nsColor: calendar.color)).frame(width: 10, height: 10).accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(calendar.title)
                                Text(calendar.account).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if let error = provider.error { Text(error).foregroundStyle(.orange) }
            HStack {
                Text(tr("After changing the selection, new calendars stay hidden until selected. Calendar identifiers are saved locally; event details are not saved."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 430, minHeight: 350)
    }
}
