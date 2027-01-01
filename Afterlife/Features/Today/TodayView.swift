import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isScrolled = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        TodayHeader()
                        TimeQuestion()
                        VStack(alignment: .leading, spacing: 18) {
                            // The extra room keeps the panel clear of the tab bar when the page moves to it.
                            IntentPanel().padding(.bottom, 16).id("plan").padding(.bottom, -16)
                            SuggestionPanel()
                            Offers()
                            PlanSection()
                            ExperimentStrip()
                            WeekSkyPanel()
                            ReflectionStrip()
                        }
                        .padding(.horizontal, Metrics.margin).padding(.top, 18)
                    }
                    .padding(.bottom, 32)
                    .background(alignment: .top) { Dusk(glare: SkyConfiguration.at(minute: model.skyMinute).glare) }
                    .background {
                        GeometryReader { page in
                            Color.clear.onChange(of: page.frame(in: .scrollView).minY < -48) { _, now in isScrolled = now }
                        }
                    }
                }
                // On a small phone the clock would start behind the tab bar.
                .onChange(of: model.workspace.activeIntent?.id) { _, now in
                    guard now != nil else { return }
                    Task {
                        try? await Task.sleep(for: .seconds(0.35))
                        withAnimation(reduceMotion ? nil : Motion.settle) { reader.scrollTo("plan") }
                    }
                }
            }
            .openTop(!isScrolled)
            .overlay { BarShade() }
            .background { SkyView(waterline: 0.50, isVisible: !model.showsSession && model.tab == .today && model.replayDay == nil).ignoresSafeArea() }
            .background { NightTabBar(isNight: model.showsNight).frame(width: 0, height: 0) }
            .toolbar { SettingsButton() }
            .navigationTitle(isScrolled ? "Today" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        // The landscape is always deep enough for light words, by day too.
        .foregroundStyle(Palette.ink).environment(\.colorScheme, .dark).environment(\.isOnSky, true)
    }
}

/// Deepens the landscape behind the words, more by day than by night. It scrolls with them, so the view opens again at the top.
private struct Dusk: View {
    var glare: Double
    var body: some View {
        let top = 0.42 + 0.16 * glare, open = 0.10 + 0.40 * glare
        LinearGradient(stops: [.init(color: Palette.canvas.opacity(top), location: 0), .init(color: Palette.canvas.opacity(open), location: 0.16),
                               .init(color: Palette.canvas.opacity(open), location: 0.24), .init(color: Palette.canvas.opacity(0.74), location: 0.52), .init(color: Palette.canvas.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
            .padding(.top, -160).padding(.bottom, -400).allowsHitTesting(false)
    }
}

private struct TodayHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let hour = Int(model.skyMinute) / 60
        VStack(alignment: .leading, spacing: 6) {
            let greeting = TodayEngine.greeting(hour: hour, name: model.workspace.profile.displayName)
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Text(Phrase.mediumDate(model.today)).font(.body)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: greeting + " " + Phrase.mediumDate(model.today))).accessibilityAddTraits(.isHeader)
            Text(TodayEngine.observation(model.workspace, today: model.today)).font(.subheadline).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("weekCount")
        }
        .shadow(color: Palette.canvas.opacity(0.55), radius: 10)
        .padding(.horizontal, Metrics.margin).padding(.top, 4)
    }
}

/// "How much time do you have?" with energy and place underneath.
private struct TimeQuestion: View {
    @Environment(AppModel.self) private var model
    @State private var showsCustom = false

    var body: some View {
        let choices = model.choices
        VStack(alignment: .leading, spacing: 10) {
            Text("How much time do you have?").font(.title3.weight(.semibold)).shadow(color: Palette.canvas.opacity(0.6), radius: 8)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Metrics.margin).accessibilityAddTraits(.isHeader)
            TimeArc(minutes: Binding(get: { choices.minutes }, set: { value in model.changeChoices { $0.minutes = value } })) { showsCustom = true }
                // Snow and pale rock are brightest right behind the number.
                .background {
                    let shade = 0.42 * SkyConfiguration.at(minute: model.skyMinute).glare
                    EllipticalGradient(stops: [.init(color: Palette.canvas.opacity(shade), location: 0), .init(color: Palette.canvas.opacity(shade * 0.8), location: 0.6), .init(color: Palette.canvas.opacity(0), location: 1)]).padding(.vertical, -26).allowsHitTesting(false)
                }
                .shadow(color: Palette.canvas.opacity(0.45), radius: 10)
            FlowLayout(spacing: 8) {
                Menu {
                    Picker("Energy", selection: Binding(get: { choices.energy }, set: { value in model.changeChoices { $0.energy = value } })) {
                        Text("Any energy").tag(EnergyLevel?.none)
                        ForEach(EnergyLevel.allCases) { Text($0.title).tag(EnergyLevel?.some($0)) }
                    }
                } label: { menuLabel(choices.energy.map { String(localized: "\($0.title) energy") } ?? String(localized: "Any energy")) }
                    .accessibilityIdentifier("energy")
                Menu {
                    Picker("Place", selection: Binding(get: { choices.place }, set: { value in model.changeChoices { $0.place = value } })) {
                        ForEach(PlaceContext.allCases) { Text($0.title).tag($0) }
                    }
                } label: { menuLabel(choices.place.title) }
                    .accessibilityIdentifier("place")
            }
            .padding(.horizontal, Metrics.margin)
        }
        .padding(.top, 26)
        .sheet(isPresented: $showsCustom) { CustomMinutes().presentationDragIndicator(.visible) }
    }

    private func menuLabel(_ text: String) -> some View {
        HStack(spacing: 5) {
            Text(text)
            Image(systemName: "chevron.down").imageScale(.small)
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).padding(.horizontal, 15).frame(minHeight: Metrics.target)
        .glass(in: .capsule, interactive: true)
    }
}

private struct CustomMinutes: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var minutes = 20
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                MinuteStepper(title: "I have", minutes: $minutes).font(.title3.weight(.semibold))
                Button("Use this") { model.changeChoices { $0.minutes = minutes }; dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(Metrics.margin).padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { minutes = model.choices.minutes }
        .foregroundStyle(Palette.ink).presentationBackground(Palette.canvas).environment(\.isOnSky, false)
        .presentationDetents(textSize.isAccessibilitySize ? [.medium, .large] : [.height(200), .medium])
    }
}

private struct SuggestionPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var leavesLeft = true

    var body: some View {
        if let open = model.workspace.openSession {
            VStack(alignment: .leading, spacing: 14) {
                AreaLabel(area: open.activity.area)
                Text(open.activity.title).font(.title2.weight(.semibold))
                Text(open.status == .awaitingReview ? "It’s finished. How did it go?" : open.status == .paused ? "Paused. Pick it up whenever you like." : "In progress.")
                    .foregroundStyle(Palette.secondary)
                Button(open.status == .awaitingReview ? "Say how it went" : "Return to it") { model.showsSession = true }.buttonStyle(PrimaryButtonStyle())
            }
            .surface()
        } else if let pick = model.suggestion {
            suggestion(pick)
        } else {
            nothingFits
        }
    }

    private func suggestion(_ pick: RankedActivity) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveRow(alignment: .firstTextBaseline) {
                    AreaLabel(area: pick.activity.area, title: pick.goal?.title)
                    Spacer(minLength: 0)
                    Text(Phrase.duration(pick.minutes * 60)).font(.time(.subheadline)).accessibilityLabel(Phrase.minutes(pick.minutes)).accessibilityIdentifier("suggestionMinutes")
                }
                Text(pick.activity.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("suggestionTitle")
                Text(pick.reason(minutes: model.choices.minutes)).font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .id(pick.id).offset(x: pull).opacity(1.0 - min(0.5, Double(abs(pull)) / 300.0))
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .offset(x: leavesLeft ? 90 : -90).combined(with: .opacity), removal: .offset(x: leavesLeft ? -90 : 90).combined(with: .opacity)))
            Button("Start") { model.startSuggestion() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("start")
            HStack(spacing: 10) {
                Button("Another idea") { next() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("anotherIdea")
                Menu {
                    if model.canGoBack { Button("Previous idea", systemImage: "arrow.left") { back() } }
                    Button("Too hard", systemImage: "arrow.down.right") { model.anotherIdea(because: .tooHard) }
                    Button("Wrong time", systemImage: "clock") { model.anotherIdea(because: .wrongTime) }
                    Button("Hide this idea", systemImage: "eye.slash") { model.hideSuggestion() }
                    Divider()
                    Button("Plan for today", systemImage: "text.badge.plus") { model.planSuggestion(day: model.today) }
                    Button("Plan for tomorrow", systemImage: "calendar") { model.planSuggestion(day: model.today + 1) }
                    Divider()
                    Button("Why this?", systemImage: "questionmark.circle") { model.sheet = .reason }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Palette.ink).frame(width: 54, height: 48)
                        .background(.white.opacity(0.13), in: .capsule)
                }
                .accessibilityLabel("More choices").accessibilityIdentifier("suggestionMenu")
            }
        }
        .surface()
        .contentShape(.rect)
        .simultaneousGesture(swipe)
        // VoiceOver uses the "Another idea" button. An action here would be repeated on every line of the card.
        .animation(reduceMotion ? nil : Motion.settle, value: pick.id)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24).onChanged { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.4 else { return }
            let wants = drag.translation.width
            pull = wants > 0 && !model.canGoBack ? wants / 5 : wants / 1.6
        }.onEnded { drag in
            let reach = drag.predictedEndTranslation.width, isSideways = abs(drag.translation.width) > abs(drag.translation.height) * 1.4
            if isSideways, reach < -110 { next() } else if isSideways, reach > 110, model.canGoBack { back() }
            withAnimation(Motion.settle) { pull = 0 }
        }
    }

    private func next() { leavesLeft = true; withAnimation(reduceMotion ? nil : Motion.settle) { model.anotherIdea() } }
    private func back() { leavesLeft = false; withAnimation(reduceMotion ? nil : Motion.settle) { model.previousIdea() } }

    private var nothingFits: some View {
        EmptyNote(title: "Nothing fits those choices", message: "Try a shorter activity, add your own, or choose to rest. All three count.") {
            VStack(spacing: 10) {
                Button("Show ideas for anywhere") { model.changeChoices { $0.place = .anywhere; $0.energy = nil; $0.minutes = max($0.minutes, 5) } }.buttonStyle(PrimaryButtonStyle())
                Button("Rest on purpose") {
                    model.begin(ActivitySnapshot(activityID: "catalog.rest.nothing", title: String(localized: "Do nothing on purpose"), minutes: model.choices.minutes, area: .rest, goalID: nil), minutes: model.choices.minutes)
                }
                .buttonStyle(QuietButtonStyle())
                Button("Add your own activity") { model.sheet = .activities }.buttonStyle(QuietButtonStyle())
            }
            .padding(.top, 8)
        }
        .surface()
    }
}

/// Time-sensitive things the person may want. Each one can be waved away.
private struct Offers: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let leftovers = model.leftovers
        let due = model.workspace.capsules.first { $0.openedAt == nil && $0.revealDay <= model.today }
        if model.offeredRecap != nil || due != nil || !leftovers.isEmpty {
            VStack(spacing: 12) {
                if let recap = model.offeredRecap {
                    row("Last week’s recap is ready", symbol: "sparkles", primary: "Watch") { model.markRecapSeen(recap.range); model.sheet = .recap(.week, recap.range) } secondary: { model.markRecapSeen(recap.range) }
                }
                if let due {
                    row("A note you wrote is ready to open", symbol: "envelope", primary: "Open") { model.sheet = .capsule(due.id) }
                }
                if !leftovers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Still want these?").font(.headline)
                        ForEach(leftovers.prefix(3)) { Text($0.activity.title).foregroundStyle(Palette.secondary) }
                        AdaptiveRow(spacing: 10) {
                            Button("Move to today") { model.resolveLeftovers(moveToToday: true) }.buttonStyle(QuietButtonStyle())
                            Button("Let go") { model.resolveLeftovers(moveToToday: false) }.buttonStyle(QuietButtonStyle())
                        }
                    }
                    .surface()
                }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, symbol: String, primary: LocalizedStringKey, action: @escaping () -> Void, secondary: (() -> Void)? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Palette.action).accessibilityHidden(true)
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Button(primary, action: action).buttonStyle(TextButtonStyle())
            if let secondary {
                Button("Dismiss", systemImage: "xmark", action: secondary).buttonStyle(IconButtonStyle(tint: Palette.secondary))
            }
        }
        .surface(padding: 14)
    }
}

/// This week's corner of the constellation. A tap opens the whole sky.
private struct WeekSkyPanel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let week = DayRange.week(containing: model.today, startingOn: model.weekStart)
        let sky = ConstellationEngine.make(model.workspace, filter: StarFilter(range: week))
        let kinds = StarCategory.allCases.filter { kind in sky.stars.contains { $0.category == kind } }
        Button { model.memoriesPlace = .sky; model.tab = .memories } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("This week’s stars").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.secondary)
                }
                if sky.stars.isEmpty {
                    Text("Each thing you finish becomes a star. Rest counts the same as anything else.").font(.subheadline).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).padding(.top, 6)
                } else {
                    WeekStars(constellation: sky, center: ConstellationEngine.center(ofWeek: ConstellationEngine.weekNumber(week.first, startingOn: model.weekStart)), newest: model.newestStar).frame(height: 190)
                    FlowLayout(spacing: 14) {
                        ForEach(kinds) { kind in HStack(spacing: 6) { StarMark(category: kind, size: 11); Text(kind.title) }.font(.footnote).foregroundStyle(Palette.secondary) }
                    }
                }
            }
            .surface()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(sky.stars.isEmpty ? Text("This week’s stars. None yet.") : Text("This week’s stars. \(Phrase.moments(sky.stars.count))")).accessibilityHint("Opens your constellation").accessibilityIdentifier("weekSky")
    }
}

private struct ReflectionStrip: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Look back")
            AdaptiveRow(spacing: 10) {
                Button { model.sheet = .logActivity } label: { Label("Log an activity", systemImage: "plus") }.buttonStyle(SkyButtonStyle(fills: true)).accessibilityIdentifier("logActivity")
                Button { model.sheet = .reflection(nil) } label: { Label("Phone time", systemImage: "iphone") }.buttonStyle(SkyButtonStyle(fills: true)).accessibilityIdentifier("addReflection")
            }
        }
        .padding(.top, 6)
    }
}

struct ReasonSheet: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationStack {
            JournalList {
                if let pick = model.suggestion, let request = model.suggestionRequest {
                    Section(pick.activity.title) {
                        ForEach(pick.details(request: request, personalized: model.workspace.profile.personalize)) { detail in
                            Label { Text(detail.text) } icon: { Image(systemName: detail.factor.symbol).foregroundStyle(Palette.action) }
                        }
                    }
                }
                Section {
                    Text("Afterlife orders ideas on this phone using your goals, your choices and your own “worth your time” answers. Older answers count less: half as much after 28 days.")
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                    Toggle("Personalize suggestions", isOn: Binding(get: { model.workspace.profile.personalize }, set: { on in model.updateProfile { $0.personalize = on }; model.refreshSuggestion() }))
                }
                let health = SuggestionHealth(model.workspace)
                if health.shown >= 10 {
                    Section("How suggestions have worked out") {
                        LabeledContent("Shown in the last 90 days", value: health.shown, format: .number)
                        LabeledContent("Started or planned", value: health.accepted, format: .number)
                        LabeledContent("Declined", value: health.declined, format: .number)
                        LabeledContent("Activities you rated", value: health.rated, format: .number)
                        LabeledContent("Without a yes or no", value: health.unrated, format: .number)
                    }
                }
            }
            .journalList().navigationTitle("Why this?").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
        .presentationDetents([.medium, .large])
    }
}

extension RankFactor {
    var symbol: String {
        switch self {
        case .preference: "heart"
        case .goal: "flag"
        case .energy: "bolt"
        case .time: "clock"
        case .novelty: "arrow.triangle.2.circlepath"
        }
    }
}
