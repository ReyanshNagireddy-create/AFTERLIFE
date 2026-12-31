import SwiftUI

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Palette.onAction : Palette.secondary)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isEnabled ? Palette.action : Palette.control, in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var fills = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 48)
            .background(Palette.control, in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// A text-only action with a full-size target.
struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Palette.action)
            .frame(minWidth: Metrics.target, minHeight: Metrics.target)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A row that becomes a column at the accessibility text sizes, where two things side by side stop fitting.
struct AdaptiveRow<Content: View>: View {
    var alignment = VerticalAlignment.center
    var spacing: CGFloat? = nil
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing ?? 6)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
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
            .foregroundStyle(isSelected ? Palette.onAction : Palette.ink)
            .background(isSelected ? Palette.action : Palette.control, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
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
    func surface(padding: CGFloat = 20) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: Metrics.corner, style: .continuous))
    }

    func pageBackground() -> some View { background(Palette.canvas.ignoresSafeArea()) }

    /// Lets a picture reach the top of the screen, then brings the system's bar back once words scroll under the clock.
    @ViewBuilder func openTop(_ isOpen: Bool) -> some View {
        if #available(iOS 26.0, *) { scrollEdgeEffectHidden(isOpen, for: .top) }
        else { toolbarBackground(isOpen ? .hidden : .visible, for: .navigationBar) }
    }

    /// Standard look for native lists on the journal canvas.
    func journalList() -> some View { scrollContentBackground(.hidden).background(Palette.canvas.ignoresSafeArea()) }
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
