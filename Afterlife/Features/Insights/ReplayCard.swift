import SwiftUI

/// The way into Weekly Replay, drawn with this week's own records.
struct ReplayCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let zone = model.clock.timeZone(), now = model.clock.read(), range = ReportEngine.week(containing: model.today, model.workspace)
        let week = ReplayEngine.week(model.workspace, range: range, zone: zone, now: now.wall)
        let hasRecords = week.days.contains { !$0.spans.filter { $0.lane != .routine }.isEmpty }
        VStack(spacing: 0) {
            Button { model.replayDay = model.today } label: {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Weekly Replay").font(.title2.weight(.semibold))
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.body.weight(.medium)).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                    }
                    RibbonPreview(week: week).frame(height: 150)
                    Text(hasRecords ? ReportEngine.make(model.workspace, range: range, zone: zone, now: now).headline : String(localized: "Set a time before you open an app, and your week draws itself here."))
                        .font(.body).foregroundStyle(Palette.ink.opacity(0.9)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("openReplay")
            Rectangle().fill(.white.opacity(0.10)).frame(height: 1).padding(.horizontal, 20).accessibilityHidden(true)
            VStack(spacing: 0) {
                NavigationLink { ButterflyView() } label: { row("Butterfly Effect", butterfly(zone, now)) }.accessibilityIdentifier("openButterfly")
                NavigationLink { MirrorView() } label: { row("Algorithm Mirror", String(localized: "What Afterlife has learned about your reminders")) }.accessibilityIdentifier("openMirror")
                NavigationLink { SchoolView(isPushed: true) } label: { row("Schoolwork", String(localized: "\(model.workspace.tasks.filter { $0.archivedAt == nil && $0.currentSubmission == nil }.count) assignments not turned in")) }.accessibilityIdentifier("openSchoolwork")
            }
            .padding(.horizontal, 20).padding(.vertical, 6)
        }
        .background {
            LinearGradient(colors: [Color(uiColor: UIColor(hex: 0x15203A)), Color(uiColor: UIColor(hex: 0x0A101D))], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).foregroundStyle(Palette.ink)
        // Always night, like the screen it opens.
        .environment(\.colorScheme, .dark)
    }

    private func butterfly(_ zone: TimeZone, _ now: ClockReading) -> String {
        let count = SlipEngine.compare(model.workspace, zone: zone, now: now).pairs.count
        return count == 0 ? String(localized: "What was going on before a late start") : String(localized: "\(count) pairs of similar days compared")
    }

    private func row(_ title: LocalizedStringKey, _ detail: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.medium)); Text(detail).font(.subheadline).foregroundStyle(Palette.secondary) }.multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 60).contentShape(.rect)
    }
}

/// Seven thin lines, one for each day, that draw themselves once.
private struct RibbonPreview: View {
    var week: ReplayWeek
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = 0.0

    var body: some View {
        Lines(week: week, drawn: reduceMotion ? 1 : drawn).accessibilityHidden(true)
            .onAppear { withAnimation(.easeOut(duration: 1.1).delay(0.1)) { drawn = 1 } }
    }

    private struct Lines: View, Animatable {
        var week: ReplayWeek
        var drawn: Double
        nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

        var body: some View { Canvas { context, size in draw(context, size) } }

        private func draw(_ context: GraphicsContext, _ size: CGSize) {
            let row = size.height / CGFloat(max(1, week.days.count)), first = RibbonHours.first(week)
            for (index, day) in week.days.enumerated() {
                // Each day starts a moment after the one above it.
                let share = min(1, max(0, drawn * 1.5 - Double(index) * 0.08))
                var lit = context
                lit.clip(to: Path(CGRect(x: -8, y: -8, width: (size.width + 16) * share, height: size.height + 16)))
                RibbonLight.draw(day, from: first, y: row * (CGFloat(index) + 0.5) + 2, thick: 8, width: size.width, showsPlans: false, in: lit)
            }
        }
    }
}
