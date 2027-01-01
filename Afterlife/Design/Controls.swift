import SwiftUI

/// The one main thing on a screen. A bright capsule, not a colored block.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Palette.onPrimary : Palette.secondary)
            .padding(.horizontal, 24).padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isEnabled ? Palette.primary : Palette.control, in: .rect(cornerRadius: 27, style: .continuous))
            .contentShape(.rect(cornerRadius: 27))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var fills = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isOnSky) private var isOnSky
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Palette.ink : Palette.secondary)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 48)
            .background(isOnSky ? AnyShapeStyle(.white.opacity(0.13)) : AnyShapeStyle(Palette.control), in: .rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect(cornerRadius: 24))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// A clear control that floats on the landscape.
struct SkyButtonStyle: ButtonStyle {
    var fills = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium)).multilineTextAlignment(.center).foregroundStyle(Palette.ink)
            .padding(.horizontal, 18).padding(.vertical, 11).frame(maxWidth: fills ? .infinity : nil, minHeight: 48)
            .glass(in: .rect(cornerRadius: 24, style: .continuous), interactive: true)
            .contentShape(.rect(cornerRadius: 24))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1).opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// System glass where it exists, frosted material before that, and a solid surface for Reduce Transparency.
private struct Glass<S: InsettableShape>: ViewModifier {
    var shape: S
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(Palette.surface, in: shape).overlay { shape.strokeBorder(Palette.hairline, lineWidth: 1) }
        } else if #available(iOS 26.0, *) {
            // A little of the surface color inside the glass keeps words readable on bright snow and cloud.
            content.glassEffect(.regular.tint(Palette.canvas.opacity(0.42)).interactive(interactive), in: shape)
        } else {
            content.background { shape.fill(.ultraThinMaterial).overlay { shape.fill(Palette.canvas.opacity(0.42)) } }.overlay { shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.7) }
        }
    }
}

extension View {
    func glass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View { modifier(Glass(shape: shape, interactive: interactive)) }
}

/// A text-only action with a full-size target.
struct TextButtonStyle: ButtonStyle {
    @Environment(\.isOnSky) private var isOnSky
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            // The sky can be any color, so only ink is sure to be readable on it.
            .foregroundStyle(isOnSky ? Palette.ink : Palette.action)
            .frame(minWidth: Metrics.target, minHeight: Metrics.target)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A bare symbol with a full-size target. The size belongs to the label: a frame around the button doesn't widen what can be tapped.
struct IconButtonStyle: ButtonStyle {
    var tint = Palette.ink
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).foregroundStyle(isEnabled ? tint : Palette.secondary.opacity(0.5))
            .frame(minWidth: Metrics.target, minHeight: Metrics.target).contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A row that becomes a column at the accessibility text sizes, where two things side by side stop fitting.
/// SwiftUI puts no space beside a `Spacer`, so without a gap of its own a long name would touch its value.
struct AdaptiveRow<Content: View>: View {
    var alignment = VerticalAlignment.center
    var spacing: CGFloat? = nil
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing ?? 6)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing ?? 6))
        layout { content }
    }
}

/// A stepper whose name and value stack at the accessibility text sizes.
struct ValueStepper<Value: Strideable>: View {
    var title: LocalizedStringKey
    var shown: String
    @Binding var value: Value
    var range: ClosedRange<Value>
    var step: Value.Stride

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 0)
                Text(shown).font(.time(.body)).foregroundStyle(Palette.ink)
            }
        }
    }
}

/// A selectable choice. Selection shows as a fill and a checkmark, never color alone.
struct ChoiceChip: View {
    var title: String
    var symbol: String?
    var isSelected: Bool
    var fills = false
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected { Image(systemName: "checkmark").imageScale(.small).fontWeight(.bold) }
                else if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).lineLimit(typeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .font(.body.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 46)
            .foregroundStyle(isSelected ? Palette.onPrimary : Palette.ink)
            .background(isSelected ? Palette.primary : Palette.control, in: .rect(cornerRadius: 23, style: .continuous))
            .contentShape(.rect(cornerRadius: 23)).animation(Motion.quick, value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.init(width: bounds.width, height: nil)).capped(bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .init(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: width, height: nil)).capped(width)
            let extra = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty { rows.append(Row()) }
            let first = rows[rows.count - 1].items.isEmpty
            rows[rows.count - 1].items.append(index)
            rows[rows.count - 1].width += first ? size.width : size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

private extension CGSize {
    func capped(_ width: CGFloat) -> CGSize { CGSize(width: min(self.width, width), height: height) }
}

struct SectionTitle: View {
    var title: LocalizedStringKey
    var body: some View {
        Text(title).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

/// An empty or unavailable state: what is true, then what to do about it.
struct EmptyNote<Actions: View>: View {
    var title: LocalizedStringKey
    var message: LocalizedStringKey
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(Palette.ink)
            Text(message).font(.body).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension EmptyNote where Actions == EmptyView {
    init(title: LocalizedStringKey, message: LocalizedStringKey) {
        self.init(title: title, message: message) { EmptyView() }
    }
}

struct AreaLabel: View {
    var area: Area
    var title: String?
    var body: some View {
        Label { Text(title ?? area.title) } icon: { Image(systemName: area.symbol).foregroundStyle(Palette.area(area)) }
            .font(.subheadline).foregroundStyle(Palette.secondary)
    }
}

extension View {
    func surface(padding: CGFloat = 20) -> some View { self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).modifier(Panel()) }

    func pageBackground() -> some View { background { PageBackdrop() } }

    /// Lets a picture reach the top of the screen, then brings the system's bar back once words scroll under the clock.
    @ViewBuilder func openTop(_ isOpen: Bool) -> some View {
        if #available(iOS 26.0, *) { scrollEdgeEffectHidden(isOpen, for: .top) }
        else { toolbarBackground(isOpen ? .hidden : .visible, for: .navigationBar) }
    }

    /// Standard look for native lists on the journal canvas.
    /// Turns a toolbar button off and shows it. Sheets set their own ink, which hides the system's dimming.
    func unavailable(_ isOff: Bool) -> some View { disabled(isOff).foregroundStyle(isOff ? Palette.secondary.opacity(0.55) : Palette.ink) }

    func journalList() -> some View { scrollContentBackground(.hidden).background { PageBackdrop() } }
}

extension EnvironmentValues {
    /// True on top of the landscape, where panels are glass instead of a solid color.
    @Entry var isOnSky = false
}

private struct Panel: ViewModifier {
    @Environment(\.isOnSky) private var isOnSky
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
        if isOnSky { content.glass(in: shape) } else { content.background(Palette.surface, in: shape) }
    }
}

/// The quiet ground behind every page that isn't the landscape: the top of the same night sky.
struct PageBackdrop: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Palette.surface, location: 0), .init(color: Palette.canvas, location: 0.36)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

/// Whole minutes with buttons, so nothing depends on dragging.
struct MinuteStepper: View {
    var title: LocalizedStringKey
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 1...180
    var step = 5

    var body: some View {
        ValueStepper(title: title, shown: Phrase.duration(minutes * 60), value: $minutes, range: range, step: minutes < 10 ? 1 : step)
        .accessibilityValue(Phrase.minutes(minutes))
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>
    var weekStart: Weekday
    var body: some View {
        FlowLayout {
            ForEach(Weekday.ordered(startingOn: weekStart)) { day in
                ChoiceChip(title: day.shortName, isSelected: selection.contains(day)) {
                    if selection.contains(day) { selection.remove(day) } else { selection.insert(day) }
                }
                .accessibilityLabel(day.name)
            }
        }
    }
}

private struct RoomyPrompt: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize
    func body(content: Content) -> some View { content.lineLimit(textSize.isAccessibilitySize ? 3...8 : 1...8) }
}

extension View {
    /// A growing field starts one line tall, which cuts its hint short at accessibility sizes. This leaves room for all of it.
    func roomyPrompt() -> some View { modifier(RoomyPrompt()) }
}

/// A native form whose rows use the app's own surface in every appearance.
struct JournalForm<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { Form { Group { content }.listRowBackground(Palette.surface) }.roomyRows() }
}

struct JournalList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { List { Group { content }.listRowBackground(Palette.surface) }.roomyRows() }
}

private struct RoomyRows: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize
    func body(content: Content) -> some View {
        // At accessibility sizes the words get the whole row: decorative icons go, and choices open on
        // their own page instead of being shortened.
        if textSize.isAccessibilitySize { content.labelStyle(.titleOnly).pickerStyle(.navigationLink).multilineTextAlignment(.leading) } else { content }
    }
}

private extension View {
    func roomyRows() -> some View { modifier(RoomyRows()) }
}

private struct Destructive: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.foregroundStyle(isEnabled ? Palette.danger : Palette.secondary) }
}

extension View {
    /// The color for a button that deletes. Goes before `disabled`.
    func destructive() -> some View { modifier(Destructive()) }
}

/// Goes over a landscape page, under the tab bar, so a bright button passing behind the glass can't blur its
/// labels. It also keeps the bar dark at night. Glass turns light when something bright passes behind it, and only
/// turns back when the picture behind it changes to something truly dark. Moonlit rock wasn't dark enough, and a
/// still sky never changes, so the bar could stay white. The shade deepens a little on arrival to settle it.
struct BarShade: View {
    @State private var isSettled = false
    var body: some View {
        let night = Color(uiColor: UIColor(hex: 0x070B14))
        LinearGradient(stops: [.init(color: night.opacity(0), location: 0), .init(color: night.opacity(0.88), location: 0.30), .init(color: night.opacity(0.96), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: 98).opacity(isSettled ? 1 : 0.86).frame(maxHeight: .infinity, alignment: .bottom).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            .task {
                isSettled = false
                try? await Task.sleep(for: .seconds(0.1))
                withAnimation(.linear(duration: 1.5)) { isSettled = true }
            }
    }
}

/// Keeps the tab bar dark over the landscape, whatever the phone's own appearance is.
struct NightTabBar: UIViewRepresentable {
    var isNight: Bool
    func makeUIView(context: Context) -> Probe {
        // Set before it joins the window, or the bar shows its light self for a moment.
        let probe = Probe()
        probe.isNight = isNight
        return probe
    }
    func updateUIView(_ view: Probe, context: Context) { view.isNight = isNight; view.apply() }

    final class Probe: UIView {
        var isNight = false
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        func apply() {
            var next: UIResponder? = self
            while let here = next {
                if let tabs = (here as? UIViewController)?.tabBarController { tabs.tabBar.overrideUserInterfaceStyle = isNight ? .dark : .unspecified; return }
                next = here.next
            }
        }
    }
}
