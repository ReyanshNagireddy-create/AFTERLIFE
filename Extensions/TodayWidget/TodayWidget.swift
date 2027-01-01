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

/// The lake at twilight, drawn from plain shapes because widgets can't run the live one. The words sit on
/// the dark water, and the picture steps aside when larger text needs the room.
struct WidgetSky: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize > .xLarge { Color("WidgetSky") } else { Canvas { context, size in draw(context, size) } }
    }

    private static let far: [(Double, Double)] = [(0, 0.60), (0.10, 0.42), (0.16, 0.48), (0.25, 0.28), (0.36, 0.72), (0.50, 0.90), (0.64, 0.74), (0.74, 0.44), (0.79, 0.52), (0.88, 0.20), (0.94, 0.38), (1, 0.32)]
    private static let near: [(Double, Double)] = [(0, 0.78), (0.10, 0.70), (0.26, 0.90), (0.50, 0.98), (0.72, 0.88), (0.84, 0.72), (0.92, 0.78), (1, 0.66)]
    private static let stars: [(Double, Double, Double)] = [(0.16, 0.30, 2), (0.34, 0.16, 2.8), (0.52, 0.26, 2.2), (0.72, 0.10, 4)]

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let shore = size.height * 0.50
        func color(_ red: Double, _ green: Double, _ blue: Double) -> Color { Color(red: red / 255, green: green / 255, blue: blue / 255) }
        let sky = Gradient(stops: [.init(color: color(20, 28, 70), location: 0), .init(color: color(75, 63, 140), location: 0.6), .init(color: color(214, 146, 150), location: 1)])
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: shore)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: shore)))
        for (points, tone) in [(Self.far, color(58, 47, 102)), (Self.near, color(20, 26, 56))] {
            var ridge = Path()
            ridge.move(to: CGPoint(x: 0, y: shore))
            for point in points { ridge.addLine(to: CGPoint(x: size.width * point.0, y: shore * point.1)) }
            ridge.addLine(to: CGPoint(x: size.width, y: shore))
            ridge.closeSubpath()
            context.fill(ridge, with: .color(tone))
        }
        let water = Gradient(stops: [.init(color: color(52, 43, 96), location: 0), .init(color: color(16, 22, 47), location: 0.45), .init(color: color(7, 11, 20), location: 1)])
        context.fill(Path(CGRect(x: 0, y: shore, width: size.width, height: size.height - shore)), with: .linearGradient(water, startPoint: CGPoint(x: 0, y: shore), endPoint: CGPoint(x: 0, y: size.height)))
        var line = Path()
        for (index, star) in Self.stars.enumerated() {
            let spot = CGPoint(x: size.width * star.0, y: shore * star.1)
            if index == 0 { line.move(to: spot) } else { line.addLine(to: spot) }
        }
        context.stroke(line, with: .color(.white.opacity(0.4)), lineWidth: 1)
        for star in Self.stars { context.fill(Path(ellipseIn: CGRect(x: size.width * star.0 - star.2, y: shore * star.1 - star.2, width: star.2 * 2, height: star.2 * 2)), with: .color(.white)) }
    }
}
