import SwiftUI
import WidgetKit

@main
struct AfterlifeWidgets: WidgetBundle {
    var body: some Widget { TodayWidget() }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry).containerBackground(for: .widget) { WidgetSky() }
        }
        .configurationDisplayName("Today")
        .description("Your next plan, or a quick way to find one.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct TodayEntry: TimelineEntry {
    var date: Date
    var title: String?
    var minutes: Int
    var updatedAt: Date?
}

extension TodayTimeline {
    static func entry(from snapshot: WidgetSnapshot?, at date: Date, dayNumber: Int) -> TodayEntry {
        guard let snapshot else { return TodayEntry(date: date, title: nil, minutes: 15, updatedAt: nil) }
        guard isCurrent(snapshot, dayNumber: dayNumber) else { return TodayEntry(date: date, title: nil, minutes: snapshot.minutesChoice, updatedAt: snapshot.updatedAt) }
        return TodayEntry(date: date, title: snapshot.nextTitle, minutes: snapshot.nextMinutes ?? snapshot.minutesChoice, updatedAt: snapshot.updatedAt)
    }
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, title: nil, minutes: 15, updatedAt: nil) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : TodayTimeline.entry(from: load(), at: .now, dayNumber: Self.dayNumber(.now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now, snapshot = load()
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(43_200)
        // Yesterday's plan disappears at midnight even if the app isn't opened.
        completion(Timeline(entries: [TodayTimeline.entry(from: snapshot, at: now, dayNumber: Self.dayNumber(now)),
                                      TodayTimeline.entry(from: snapshot, at: midnight, dayNumber: Self.dayNumber(midnight))], policy: .after(midnight.addingTimeInterval(3600))))
    }

    private func load() -> WidgetSnapshot? { WidgetSnapshot.read(from: WidgetSnapshot.location(group: WidgetSnapshot.groupIdentifier)) }
    static func dayNumber(_ date: Date) -> Int { WidgetSnapshot.dayNumber(date, calendar: .current) }
}

struct TodayWidgetView: View {
    var entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var link: URL? { URL(string: entry.title == nil ? "\(WidgetSnapshot.scheme)://today?minutes=\(entry.minutes)" : "\(WidgetSnapshot.scheme)://plan") }
    private var heading: String { entry.title ?? String(localized: "I have \(entry.minutes) minutes") }

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title == nil ? "Afterlife" : "Next").font(.caption)
                    Text(heading).font(.headline).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)
                    Text(heading).font(family == .systemSmall ? .headline : .title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    HStack(alignment: .firstTextBaseline) {
                        if entry.title != nil { Text("\(entry.minutes) min").font(.subheadline) } else { Text("Find something").font(.subheadline) }
                        if let updated = entry.updatedAt, family == .systemMedium {
                            Spacer(minLength: 12)
                            Text("Updated \(updated.formatted(.dateTime.month(.abbreviated).day().hour().minute()))").font(.caption2).lineLimit(1)
                        }
                    }
                    .opacity(0.8)
                }
                .foregroundStyle(Color("WidgetInk"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .widgetURL(link)
        .accessibilityElement(children: .combine)
    }
}

/// A low sun and three lines. Decorative, and the same every day. It stays in the top third so it never
/// runs behind words, and steps aside when larger text needs the room.
struct WidgetSky: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize > .xLarge { Color("WidgetSky") } else { sky }
    }

    private var sky: some View {
        GeometryReader { space in
            let size = space.size
            ZStack {
                Color("WidgetSky")
                Circle().fill(Color(red: 0.97, green: 0.62, blue: 0.4)).frame(width: size.height * 0.27).position(x: size.width * 0.78, y: size.height * 0.2)
                ForEach(0..<3, id: \.self) { line in
                    Path { path in
                        let base = size.height * (0.21 + 0.055 * Double(line))
                        path.move(to: CGPoint(x: 0, y: base))
                        path.addCurve(to: CGPoint(x: size.width, y: base - 4), control1: CGPoint(x: size.width * 0.3, y: base - 11 + Double(line) * 4), control2: CGPoint(x: size.width * 0.65, y: base + 11 - Double(line) * 4))
                    }
                    .stroke([Color(red: 0.91, green: 0.56, blue: 0.36), Color(red: 0.47, green: 0.39, blue: 0.68), Color(red: 0.18, green: 0.55, blue: 0.48)][line], lineWidth: 2)
                }
            }
        }
    }
}
