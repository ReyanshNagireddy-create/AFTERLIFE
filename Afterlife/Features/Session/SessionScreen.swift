import PhotosUI
import SwiftUI

/// Everything between Start and Save, in one unbroken place. Reads the time from stored readings;
/// the ticking is display only.
struct SessionScreen: View {
    @Environment(AppModel.self) private var model
    @State private var savesBattery = false
    /// The last open session. It stays on screen while the page fades away.
    @State private var last: SessionRecord?

    var body: some View {
        ZStack {
            if let session = model.workspace.openSession ?? (model.arrivingStar == nil && !model.showsSession ? last : nil) {
                if session.status == .awaitingReview { ReviewView(session: session).transition(.opacity) }
                else { TimerView(session: session, savesBattery: $savesBattery).transition(.opacity) }
            } else if let star = model.arrivingStar {
                ArrivalView(starID: star).transition(.opacity)
            } else {
                Color.clear.onAppear { model.showsSession = false }
            }
        }
        .animation(Motion.screen, value: model.workspace.openSession?.status)
        .onChange(of: model.workspace.openSession, initial: true) { _, now in if let now { last = now } }
        .foregroundStyle(Palette.ink).background { Palette.canvas.ignoresSafeArea() }
        .environment(\.isOnSky, true).preferredColorScheme(.dark)
    }
}

/// Where the ring sits, shared by the drawing here and the light in the landscape.
private struct RingPlace {
    var center: CGPoint
    var radius: CGFloat
    static let waterline: Float = 0.40

    init(_ size: CGSize) {
        let ring = SkyRing()
        center = CGPoint(x: size.width * CGFloat(ring.center.x), y: size.height * CGFloat(1 - ring.center.y))
        radius = size.height * CGFloat(ring.radius)
    }
}

// MARK: - The time itself

private struct TimerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var session: SessionRecord
    @Binding var savesBattery: Bool
    @State private var confirmsCancel = false

    var body: some View {
        // Paused sessions don't tick at all. Running ones step once a second and the landscape does the rest.
        TimelineView(.periodic(from: .now, by: session.status == .running ? 1 : 3600)) { _ in
            let left = SessionEngine.remaining(session, at: model.clock.read()), done = 1 - Double(left) / Double(max(1, session.budgetSeconds))
            content(left: left, done: done)
                .onChange(of: left == 0, initial: true) { _, isOver in if isOver { model.settleSession() } }
        }
        .sensoryFeedback(Touch.complete, trigger: session.status) { _, now in now == .awaitingReview }
        .sensoryFeedback(Touch.choose, trigger: session.status) { _, now in now != .awaitingReview }
        .confirmationDialog("Stop without logging?", isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Stop without logging", role: .destructive) { model.cancelSession() }
            Button("Keep going", role: .cancel) {}
        } message: { Text("No time is saved. To keep what you’ve done, choose Finish instead.") }
    }

    private func content(left: Int, done: Double) -> some View {
        GeometryReader { space in
            // The picture fills the whole screen, so the ring is placed on the whole screen too.
            let full = CGSize(width: space.size.width, height: space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom), ring = RingPlace(full)
            let isPaused = session.status == .paused, isLarge = typeSize.isAccessibilitySize
            ZStack(alignment: .top) {
                if savesBattery { Color.black.ignoresSafeArea() }
                else {
                    // The ring's light on the water grows as the time passes.
                    SkyView(waterline: RingPlace.waterline, ring: SkyRing(progress: Float(done), strength: isPaused ? 0.3 : 0.6 + 0.4 * Float(done), sparks: isPaused || reduceMotion ? 0 : 14)).ignoresSafeArea()
                    LinearGradient(stops: [.init(color: Palette.canvas.opacity(0.5), location: 0), .init(color: Palette.canvas.opacity(0), location: 0.22), .init(color: Palette.canvas.opacity(0), location: 0.45), .init(color: Palette.canvas.opacity(0.7), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
                if !savesBattery { ClockDusk(radius: ring.radius).position(x: ring.center.x, y: ring.center.y - space.safeAreaInsets.top) }
                TimeRing(progress: done, isPaused: isPaused, isDim: savesBattery).frame(width: ring.radius * 2 + 40, height: ring.radius * 2 + 40)
                    .position(x: ring.center.x, y: ring.center.y - space.safeAreaInsets.top)
                VStack(spacing: 2) {
                    Text(Phrase.countdown(left)).font(.numeral(ring.radius * (left >= 3600 ? 0.40 : 0.52)))
                        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true)).lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("Time left").accessibilityValue(Phrase.spokenDuration(max(60, left))).accessibilityIdentifier("timeLeft")
                    Text(isPaused ? "Paused" : "left").font(.subheadline.weight(.medium)).accessibilityHidden(!isPaused)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .shadow(color: savesBattery ? .clear : Palette.canvas.opacity(0.6), radius: 12)
                .frame(width: ring.radius * 1.7).position(x: ring.center.x, y: ring.center.y - space.safeAreaInsets.top)
                VStack(spacing: 0) {
                    bar
                    if !isLarge { Text(session.activity.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).padding(.horizontal, 36).accessibilityAddTraits(.isHeader) }
                    Color.clear.frame(height: 1)
                }
                VStack(spacing: 14) {
                    if !savesBattery || isLarge { steps(isLarge) } else { Spacer() }
                    controls
                }
                .padding(.horizontal, Metrics.margin).padding(.bottom, 10)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.top, ring.center.y + ring.radius + 26 - space.safeAreaInsets.top)
            }
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            Button("Hide timer", systemImage: "chevron.down") { model.showsSession = false }.accessibilityIdentifier("hideTimer")
            Spacer()
            Button(savesBattery ? "Show the landscape" : "Save battery", systemImage: savesBattery ? "mountain.2" : "battery.50percent") { withAnimation(Motion.screen) { savesBattery.toggle() } }.accessibilityIdentifier("saveBattery")
            Button("Stop", systemImage: "xmark") { confirmsCancel = true }.accessibilityIdentifier("cancelSession")
        }
        .labelStyle(.iconOnly).font(.body.weight(.medium)).foregroundStyle(Palette.ink).buttonStyle(BarButtonStyle()).padding(.horizontal, 10)
    }

    @ViewBuilder private func steps(_ isLarge: Bool) -> some View {
        let activity = session.activity
        if activity.steps.isEmpty && activity.doneWhen.isEmpty && !isLarge { Spacer(minLength: 0) } else {
            ViewThatFits(in: .vertical) {
                VStack { Spacer(minLength: 0); stepList(isLarge) }
                ScrollView { stepList(isLarge) }.scrollIndicators(.visible)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func stepList(_ isLarge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if isLarge { Text(session.activity.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader) }
            ForEach(Array(session.activity.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(index + 1, format: .number).font(.time(.subheadline, weight: .semibold)).foregroundStyle(Palette.category(session.activity.area.category)).accessibilityHidden(true)
                    Text(step).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !session.activity.doneWhen.isEmpty { Label(session.activity.doneWhen, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .surface(padding: 18)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if session.status == .paused { Button("Resume") { model.resumeSession() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("resume") }
            else { Button("Pause") { model.pauseSession() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("pause") }
            HStack(spacing: 10) {
                Button("Add 5 min") { model.extendSession() }.buttonStyle(SkyButtonStyle(fills: true)).accessibilityIdentifier("addFive")
                Button("Finish") { model.finishSession() }.buttonStyle(SkyButtonStyle(fills: true)).accessibilityIdentifier("finish")
            }
        }
    }
}

private struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.frame(width: 48, height: 44).contentShape(.rect).opacity(configuration.isPressed ? 0.5 : 1) }
}

/// The crisp part of the ring. Its glow, sparks and reflection belong to the landscape.
private struct TimeRing: View {
    var progress: Double
    var isPaused: Bool
    var isDim: Bool

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(isDim ? 0.10 : 0.24), lineWidth: 2)
            Circle().trim(from: 0, to: max(0.002, progress)).stroke(isDim ? Palette.aurora.opacity(0.55) : isPaused ? .white.opacity(0.6) : Palette.aurora, style: StrokeStyle(lineWidth: isDim ? 2.5 : 4.5, lineCap: .round)).rotationEffect(.degrees(-90))
            GeometryReader { space in
                let angle = progress * 2 * .pi - .pi / 2, r = space.size.width / 2
                Circle().fill(.white.opacity(isDim ? 0.6 : 1)).frame(width: isDim ? 7 : 12, height: isDim ? 7 : 12).position(x: r + cos(angle) * r, y: r + sin(angle) * r)
            }
        }
        .padding(20).animation(isDim ? nil : .linear(duration: 0.9), value: progress).accessibilityHidden(true)
    }
}

// MARK: - Afterwards

/// Answers given so far. Kept while the app is open, so leaving the screen loses nothing.
struct ReviewDraft: Equatable {
    var sessionID: UUID
    var step = 0
    var outcome: Outcome?
    var rating: WorthRating?
    var minutes = 0
    var editedMinutes = false
    var note = ""
    var photo: Data?
}

/// One question at a time. Save is there from the first answer on.
private struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var session: SessionRecord
    @State private var draft: ReviewDraft
    @State private var picked: PhotosPickerItem?
    @State private var photoProblem = false
    @State private var isSaving = false

    init(session: SessionRecord) {
        self.session = session
        _draft = State(initialValue: ReviewDraft(sessionID: session.id, minutes: Int((session.accumulated / 60).rounded()), note: session.note))
    }

    private var tracked: Int { Int(session.accumulated.rounded()) }
    private var lastStep: Int { 2 }

    var body: some View {
        ZStack {
            SkyView(waterline: RingPlace.waterline, ring: SkyRing(progress: 1, strength: 0.55, sparks: 0)).ignoresSafeArea()
            Rectangle().fill(.ultraThinMaterial).opacity(0.30).ignoresSafeArea()
            Palette.canvas.opacity(0.38).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if draft.step > 0 { Button("Back", systemImage: "chevron.left") { go(draft.step == lastStep && draft.outcome == .skipped ? 0 : draft.step - 1) }.labelStyle(.iconOnly).buttonStyle(BarButtonStyle()) }
                    else { Button("Hide", systemImage: "chevron.down") { model.showsSession = false }.labelStyle(.iconOnly).buttonStyle(BarButtonStyle()) }
                    Spacer()
                    HStack(spacing: 7) { ForEach(0...lastStep, id: \.self) { Capsule().fill(.white.opacity($0 == draft.step ? 0.95 : 0.3)).frame(width: $0 == draft.step ? 20 : 7, height: 7) } }.accessibilityElement().accessibilityLabel("Question \(draft.step + 1) of \(lastStep + 1)")
                    Spacer()
                    Color.clear.frame(width: 48, height: 44)
                }
                .padding(.horizontal, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text(session.activity.title).font(.body).foregroundStyle(Palette.ink.opacity(0.9))
                        question.id(draft.step).transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: -60).combined(with: .opacity)))
                    }
                    .padding(.horizontal, Metrics.margin).padding(.top, 34).padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                footer
            }
        }
        .onAppear { if let kept = model.reviewDraft, kept.sessionID == session.id { draft = kept } }
        .onChange(of: draft) { _, now in model.reviewDraft = now }
        .onChange(of: picked) { _, item in Task { draft.photo = try? await item?.loadTransferable(type: Data.self); photoProblem = item != nil && draft.photo == nil } }
        .sensoryFeedback(Touch.keep, trigger: isSaving) { _, now in now }
        .sensoryFeedback(Touch.choose, trigger: draft.step)
    }

    @ViewBuilder private var question: some View {
        switch draft.step {
        case 0:
            VStack(alignment: .leading, spacing: 18) {
                title("How did it go?")
                if session.clockAnomaly { Label("Your phone’s clock changed during this session, so check the time before you save.", systemImage: "clock.badge.questionmark").font(.subheadline) }
                else if session.endedWhileAway { Text("That session ended while you were away. You can change the time on the last step.").font(.subheadline) }
                ForEach(Outcome.allCases) { option in
                    AnswerButton(title: option.title, detail: option.detail, symbol: option.symbol, isSelected: draft.outcome == option) { draft.outcome = option; go(option == .skipped ? 2 : 1) }.accessibilityIdentifier("outcome.\(option.rawValue)")
                }
            }
        case 1:
            VStack(alignment: .leading, spacing: 18) {
                title("Was it worth your time?")
                ForEach(WorthRating.allCases) { option in
                    AnswerButton(title: option.title, detail: nil, symbol: option.symbol, isSelected: draft.rating == option) { draft.rating = option; go(2) }.accessibilityIdentifier("worth.\(option.rawValue)")
                }
                Button("I’d rather not say") { draft.rating = nil; go(2) }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("skipWorth")
            }
        default:
            VStack(alignment: .leading, spacing: 18) {
                title("Anything to keep?")
                if draft.outcome != .skipped {
                    MinuteStepper(title: "Time spent", minutes: Binding(get: { draft.minutes }, set: { draft.minutes = $0; draft.editedMinutes = true }), range: 0...720, step: 1).surface(padding: 16)
                }
                TextField("Note", text: $draft.note, prompt: Text("A few words, if you like").foregroundStyle(Palette.ink.opacity(0.6)), axis: .vertical).lineLimit(3...6).padding(18).glass(in: .rect(cornerRadius: 22, style: .continuous)).accessibilityIdentifier("reviewNote")
                let hasPhoto = draft.photo != nil
                PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .compatible) { Label(hasPhoto ? "Photo added" : "Add a photo", systemImage: hasPhoto ? "checkmark" : "photo") }.buttonStyle(SkyButtonStyle(fills: true))
                if photoProblem { Text("That photo couldn’t be loaded. You can still save.").font(.subheadline) }
            }
        }
    }

    private func title(_ text: LocalizedStringKey) -> some View { Text(text).font(.largeTitle.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }

    private var footer: some View {
        VStack(spacing: 2) {
            if draft.outcome != nil {
                Button("Save") { save() }.buttonStyle(PrimaryButtonStyle()).disabled(isSaving).accessibilityIdentifier("saveReview").transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            AdaptiveRow {
                Button("Keep going 5 min") { model.extendSession() }.buttonStyle(TextButtonStyle())
                Spacer()
                Button("Don’t log") { model.cancelSession() }.buttonStyle(TextButtonStyle())
            }
        }
        .padding(.horizontal, Metrics.margin).padding(.bottom, 8)
    }

    private func go(_ step: Int) { withAnimation(reduceMotion ? nil : Motion.settle) { draft.step = step } }

    private func save() {
        guard let outcome = draft.outcome, !isSaving else { return }
        isSaving = true
        // Seconds stay exact unless the person changed the minutes.
        let seconds = draft.editedMinutes ? draft.minutes * 60 : tracked, done = draft
        Task { await model.confirmSession(session.id, outcome: outcome, seconds: seconds, rating: outcome == .skipped ? nil : done.rating, note: done.note, photo: done.photo, celebrates: !reduceMotion) }
    }
}

private struct AnswerButton: View {
    var title: String
    var detail: String?
    var symbol: String
    var isSelected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: isSelected ? "checkmark" : symbol).font(.title3.weight(.medium)).foregroundStyle(isSelected ? Palette.onPrimary : Palette.ink).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.medium))
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(isSelected ? Palette.onPrimary.opacity(0.75) : Palette.ink.opacity(0.72)) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Palette.onPrimary : Palette.ink).padding(.horizontal, 20).padding(.vertical, 14).frame(minHeight: 72)
            .background { if isSelected { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.primary) } }
            .modifier(OptionalGlass(isOn: !isSelected)).contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct OptionalGlass: ViewModifier {
    var isOn: Bool
    func body(content: Content) -> some View { if isOn { content.glass(in: .rect(cornerRadius: 24, style: .continuous), interactive: true) } else { content } }
}

private struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View { configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1).opacity(configuration.isPressed ? 0.8 : 1).animation(Motion.press, value: configuration.isPressed) }
}

extension Outcome {
    var detail: String? { switch self { case .done: nil; case .partly: String(localized: "Some of it still counts"); case .skipped: String(localized: "Nothing is added, and that’s fine") } }
}

extension WorthRating {
    var symbol: String { switch self { case .yes: "sun.max"; case .unsure: "cloud.sun"; case .no: "cloud" } }
}

// MARK: - The new star

/// Deepens the sky inside the ring, more by day than by night, so the time reads over bright cloud.
private struct ClockDusk: View {
    @Environment(AppModel.self) private var model
    var radius: Double
    var body: some View {
        let shade = 0.36 + 0.26 * SkyConfiguration.at(minute: model.skyMinute).glare
        RadialGradient(stops: [.init(color: Palette.canvas.opacity(shade), location: 0), .init(color: Palette.canvas.opacity(shade * 0.92), location: 0.55),
                               .init(color: Palette.canvas.opacity(shade * 0.5), location: 0.82), .init(color: Palette.canvas.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: radius * 1.06)
            .frame(width: radius * 2.2, height: radius * 2.2).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The record is already saved when this begins. The ring gives up one star, which finds its place
/// among this week's. A tap skips it.
private struct ArrivalView: View {
    @Environment(AppModel.self) private var model
    var starID: UUID
    @State private var travel = 0.0

    var body: some View {
        let week = DayRange.week(containing: model.today, startingOn: model.weekStart), sky = ConstellationEngine.make(model.workspace, filter: StarFilter(range: week))
        let star = sky.stars.first { $0.id == starID }
        GeometryReader { space in
            let full = CGSize(width: space.size.width, height: space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom), ring = RingPlace(full)
            ZStack {
                SkyView(waterline: RingPlace.waterline, ring: SkyRing(progress: 1, strength: Float(1 - travel) * 0.9, sparks: 24, burst: Float(travel))).ignoresSafeArea()
                Palette.canvas.opacity(0.25).ignoresSafeArea()
                LinearGradient(colors: [Palette.canvas.opacity(0), Palette.canvas.opacity(0.78)], startPoint: UnitPoint(x: 0.5, y: 0.58), endPoint: .bottom).ignoresSafeArea()
                ArrivalCanvas(sky: sky, starID: starID, center: ConstellationEngine.center(ofWeek: ConstellationEngine.weekNumber(week.first, startingOn: model.weekStart)), from: ring.center, travel: travel).ignoresSafeArea()
                VStack(spacing: 6) {
                    Text("Saved").font(.largeTitle.weight(.semibold))
                    if let star { Text(star.minutes > 0 ? "\(star.title), \(Phrase.duration(star.minutes * 60))" : star.title).foregroundStyle(Palette.ink.opacity(0.8)) }
                    Text(Phrase.momentsThisWeek(sky.stars.count)).font(.subheadline).foregroundStyle(Palette.ink.opacity(0.82))
                }
                .multilineTextAlignment(.center).padding(.horizontal, 30).opacity(min(1, travel * 2)).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 90)
            }
        }
        .contentShape(.rect).onTapGesture { finish() }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("arrival")
        .sensoryFeedback(Touch.complete, trigger: travel > 0)
        .task {
            withAnimation(.smooth(duration: 1.25)) { travel = 1 }
            try? await Task.sleep(for: .seconds(1.9))
            finish()
        }
    }

    private func finish() {
        // The star's page is still needed while it fades, so the cover forgets it afterwards.
        model.showsSession = false
    }
}

private struct ArrivalCanvas: View, Animatable {
    var sky: Constellation
    var starID: UUID
    var center: CGPoint
    var from: CGPoint
    var travel: Double
    nonisolated var animatableData: Double { get { travel } set { travel = newValue } }

    var body: some View {
        Canvas { context, size in
            let scale = size.width / ConstellationEngine.week.width * 0.95, middle = CGPoint(x: size.width / 2, y: size.height * 0.30)
            func point(_ star: Star) -> CGPoint { CGPoint(x: middle.x + (star.place.x - center.x) * scale, y: middle.y + (star.place.y - center.y) * scale * 0.8) }
            let byID = Dictionary(sky.stars.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var old = context
            old.opacity = min(1, travel * 1.6)
            for link in sky.links {
                guard let a = byID[link.from], let b = byID[link.to] else { continue }
                var line = Path(); line.move(to: point(a)); line.addLine(to: point(b))
                let isNew = a.id == starID || b.id == starID, drawn = isNew ? max(0, travel - 0.72) / 0.28 : 1
                old.stroke(a.id == starID ? line.trimmedPath(from: 1 - drawn, to: 1) : line.trimmedPath(from: 0, to: drawn), with: .color(.white.opacity(0.34)), lineWidth: 1)
            }
            for star in sky.stars where star.id != starID { StarPainter.draw(star.category, at: point(star), size: StarPainter.size(star) * 1.5, glow: 0.2, in: old, hasPhoto: star.hasPhoto) }
            guard let star = byID[starID] else { return }
            let end = point(star), t: Double = min(1, travel / 0.8)
            let curve = CGPoint(x: (from.x + end.x) / 2 + 60, y: min(from.y, end.y) - 80)
            func along(_ t: Double) -> CGPoint {
                let a: CGFloat = (1 - t) * (1 - t), b: CGFloat = 2 * (1 - t) * t, c: CGFloat = t * t
                let x: CGFloat = a * from.x + b * curve.x + c * end.x
                let y: CGFloat = a * from.y + b * curve.y + c * end.y
                return CGPoint(x: x, y: y)
            }
            for step in 1...10 where t < 1 {
                let fade: Double = 1 - Double(step) / 11, spot = along(max(0, t - Double(step) * 0.022)), r: CGFloat = 3.2 * fade
                let dot = Path(ellipseIn: CGRect(x: spot.x - r, y: spot.y - r, width: r * 2, height: r * 2))
                context.fill(dot, with: .color(Palette.category(star.category).opacity(0.5 * fade)))
            }
            StarPainter.draw(star.category, at: along(t), size: StarPainter.size(star) * (2.6 - 0.7 * t), glow: 1.4 - 0.7 * t, in: context, hasPhoto: star.hasPhoto)
        }
        .accessibilityHidden(true)
    }
}

/// Correct or delete something already saved.
struct SessionEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID
    @State private var outcome = Outcome.done
    @State private var rating: WorthRating?
    @State private var minutes = 0
    @State private var note = ""
    @State private var confirmsDelete = false
    @State private var editedMinutes = false

    var body: some View {
        NavigationStack {
            JournalForm {
                if let session = model.workspace.sessions[id: id] {
                    Section {
                        Text(session.activity.title).font(.headline)
                        LabeledContent("Day", value: Phrase.mediumDate(session.day))
                        if session.isManual { LabeledContent("Added", value: String(localized: "By hand")) }
                    }
                    Section {
                        Picker("Outcome", selection: $outcome) { ForEach(Outcome.allCases) { Text($0.title).tag($0) } }
                        if outcome != .skipped {
                            MinuteStepper(title: "Time spent", minutes: Binding(get: { minutes }, set: { minutes = $0; editedMinutes = true }), range: 0...720, step: 1)
                            WorthPicker(rating: $rating)
                        }
                        TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical).lineLimit(1...6).accessibilityIdentifier("sessionNote")
                    }
                    Section {
                        Button("Save as a memory") { model.sheet = .memory(nil, sessionID: id) }
                        Button("Delete entry", role: .destructive) { confirmsDelete = true }.destructive().accessibilityIdentifier("deleteEntry")
                    }
                }
            }
            .journalList().navigationTitle("Edit entry").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let exact = model.workspace.sessions[id: id]?.confirmedSeconds ?? 0
                        model.editSession(id, seconds: editedMinutes || exact == 0 ? minutes * 60 : exact, outcome: outcome, rating: outcome == .skipped ? nil : rating, note: note)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveEntry")
                }
            }
            .alert("Delete this entry?", isPresented: $confirmsDelete) {
                Button("Delete", role: .destructive) { dismiss(); model.deleteSession(id) }
                Button("Keep it", role: .cancel) {}
            } message: { Text("Its minutes leave your totals, charts and skill path. Linked memories stay.") }
        }
        .onAppear {
            guard let session = model.workspace.sessions[id: id] else { return }
            outcome = session.outcome ?? .done
            rating = session.rating
            minutes = Int((Double(session.credit) / 60).rounded())
            note = session.note
        }
    }
}
