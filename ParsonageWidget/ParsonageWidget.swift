import SwiftUI
import WidgetKit

@main
struct ParsonageWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NewJournalEntryWidget()
    }
}

/// A Home Screen (and Lock Screen) button that opens Parsonage straight to a
/// new family journal entry. It shows today's date and needs no sign-in of its
/// own: the app does the rest.
struct NewJournalEntryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NewJournalEntry", provider: TodayProvider()) { day in
            NewJournalEntryView(day: day)
                .widgetURL(URL(string: "parsonage://journal/new"))
        }
        .configurationDisplayName("New Journal Entry")
        .description("Tap to write in the family journal and add photos.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date
}

/// One entry a day, so the date on the widget turns over at midnight.
struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
        completion(Timeline(entries: [TodayEntry(date: .now)], policy: .after(midnight)))
    }
}

struct NewJournalEntryView: View {
    let day: TodayEntry
    @Environment(\.widgetFamily) private var family

    private static let green = Color(red: 0.11, green: 0.38, blue: 0.27)

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "square.and.pencil").font(.title2)
            }
            .accessibilityLabel("New journal entry")
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Journal", systemImage: "book").font(.headline)
                Text("New entry")
                Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .foregroundStyle(.secondary)
            }
            .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "square.and.pencil")
                    .font(.title)
                Spacer(minLength: 0)
                Text(day.date, format: .dateTime.weekday(.wide))
                    .font(.caption.weight(.semibold))
                    .opacity(0.8)
                Text("New journal entry")
                    .font(.headline)
                Label("Add photos", systemImage: "camera")
                    .font(.caption)
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(Self.green.gradient, for: .widget)
        }
    }
}

#Preview(as: .systemSmall) {
    NewJournalEntryWidget()
} timeline: {
    TodayEntry(date: .now)
}
