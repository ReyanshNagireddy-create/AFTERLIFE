import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var isScrolled = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    TodayHeader()
                    VStack(alignment: .leading, spacing: 28) {
                        TimeQuestion()
                        SuggestionPanel()
                        Offers()
                        PlanSection()
                        ExperimentStrip()
                        ReflectionStrip()
                    }
                    .padding(.horizontal, Metrics.margin)
                }
                .padding(.bottom, 32)
                .background {
                    GeometryReader { page in
                        Color.clear.onChange(of: page.frame(in: .scrollView).minY < -48) { _, now in isScrolled = now }
                    }
                }
            }
            .ignoresSafeArea(edges: model.isSample ? [] : .top)
            .openTop(!isScrolled)
            .pageBackground()
            .toolbar { SettingsButton() }
            .navigationTitle(isScrolled ? "Today" : "")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct TodayHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let week = DayRange.week(containing: model.today, startingOn: model.weekStart)
        let moments = model.workspace.moments(in: week).count
        let progress = Double(model.today - week.first) / 6, seed = UInt64(week.first.number)
        if typeSize.isAccessibilitySize {
            // Large words get their own space instead of sitting on the picture.
            VStack(alignment: .leading, spacing: 10) {
                heading
                HorizonView(moments: moments, progress: progress, seed: seed).frame(height: 200)
                count(moments)
            }
        } else {
            ZStack(alignment: .topLeading) {
                HorizonView(moments: moments, progress: progress, seed: seed, skyTop: 0.44).frame(height: 326)
                heading
            }
            .overlay(alignment: .bottomLeading) { count(moments).padding(.bottom, -14) }
            .padding(.bottom, 14)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Phrase.weekdayName(model.today)).font(.system(.largeTitle, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
            Text(Phrase.date(model.today, .dateTime.day().month(.wide))).font(.title3).foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, Metrics.margin).padding(.top, model.isSample ? 8 : 62).padding(.trailing, 56)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func count(_ moments: Int) -> some View {
        Text(summary(moments))
            .font(.headline).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Metrics.margin)
            .accessibilityLabel(moments == 0 ? Text(summary(moments)) : Text("\(summary(moments)). The horizon has one line for each."))
            .accessibilityIdentifier("weekCount")
    }

    private func summary(_ moments: Int) -> String {
        if let last = model.workspace.profile.previousOpenedDay, model.today - last >= 28 { return String(localized: "Welcome back. What fits today?") }
        let name = model.workspace.profile.displayName
        if moments == 0 { return name.isEmpty ? String(localized: "A quiet horizon so far this week") : String(localized: "A quiet horizon so far this week, \(name)") }
        return name.isEmpty ? Phrase.momentsThisWeek(moments) : String(localized: "\(name), \(Phrase.momentsThisWeek(moments))")
    }
}

/// "I have 15 minutes, any energy, anywhere." Each part of the sentence is a control.
private struct TimeQuestion: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsCustom = false
    static let presets = [5, 10, 15, 30, 45]

    var body: some View {
        let choices = model.choices
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text("I have…").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("minutes").foregroundStyle(Palette.secondary).accessibilityHidden(true)
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(FlowLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                ForEach(Self.presets, id: \.self) { minutes in
                    dial(Text(minutes, format: .number), isSelected: choices.minutes == minutes) { model.changeChoices { $0.minutes = minutes } }
                        .accessibilityLabel(Phrase.minutes(minutes)).accessibilityIdentifier("minutes.\(minutes)")
                }
                let custom = !Self.presets.contains(choices.minutes)
                dial(custom ? Text(choices.minutes, format: .number) : Text(Image(systemName: "slider.horizontal.3")), isSelected: custom) { showsCustom = true }
                    .accessibilityLabel(custom ? Text("Custom, \(Phrase.minutes(choices.minutes))") : Text("Custom time")).accessibilityIdentifier("minutes.custom")
            }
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
        }
        .sheet(isPresented: $showsCustom) { CustomMinutes().presentationDragIndicator(.visible) }
    }

    private func dial(_ text: Text, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            text.font(.time(.title2, weight: isSelected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isSelected ? Palette.onAction : Palette.ink)
                .frame(maxWidth: typeSize.isAccessibilitySize ? nil : .infinity, minHeight: 56).padding(.horizontal, typeSize.isAccessibilitySize ? 18 : 0)
                .background(isSelected ? Palette.action : Palette.control, in: .rect(cornerRadius: 16, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isSelected ? .isSelected : []).sensoryFeedback(.selection, trigger: isSelected)
    }

    private func menuLabel(_ text: String) -> some View {
        HStack(spacing: 5) {
            Text(text)
            Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Palette.secondary)
        }
        .font(.body.weight(.medium)).foregroundStyle(Palette.ink).padding(.horizontal, 12).frame(minHeight: Metrics.target)
        .background(Palette.control, in: .rect(cornerRadius: 14, style: .continuous))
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
        .foregroundStyle(Palette.ink).presentationBackground(Palette.canvas)
        .presentationDetents(textSize.isAccessibilitySize ? [.medium, .large] : [.height(200), .medium])
    }
}

private struct SuggestionPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let open = model.workspace.openSession {
            VStack(alignment: .leading, spacing: 14) {
                AreaLabel(area: open.activity.area)
                Text(open.activity.title).font(.title.bold())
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
        VStack(alignment: .leading, spacing: 16) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                AreaLabel(area: pick.activity.area, title: pick.goal?.title)
                Spacer(minLength: 0)
                Text(Phrase.duration(pick.minutes * 60)).font(.time(.headline)).accessibilityLabel(Phrase.minutes(pick.minutes)).accessibilityIdentifier("suggestionMinutes")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(pick.activity.title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("suggestionTitle")
                Text(pick.reason(minutes: model.choices.minutes)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .id(pick.id).transition(.opacity)
            Button("Start") { model.startSuggestion() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("start")
            HStack(spacing: 10) {
                Button("Another idea") { model.anotherIdea() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("anotherIdea")
                Menu {
                    Button("Too hard", systemImage: "arrow.down.right") { model.anotherIdea(because: .tooHard) }
                    Button("Wrong time", systemImage: "clock") { model.anotherIdea(because: .wrongTime) }
                    Button("Hide this idea", systemImage: "eye.slash") { model.hideSuggestion() }
                    Divider()
                    Button("Plan for today", systemImage: "text.badge.plus") { model.planSuggestion(day: model.today) }
                    Button("Plan for tomorrow", systemImage: "calendar") { model.planSuggestion(day: model.today + 1) }
                    Divider()
                    Button("Why this?", systemImage: "questionmark.circle") { model.sheet = .reason }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.bold)).foregroundStyle(Palette.ink).frame(width: 52, height: 48)
                        .background(Palette.control, in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
                }
                .accessibilityLabel("More choices").accessibilityIdentifier("suggestionMenu")
            }
        }
        .surface().animation(Motion.settle, value: pick.id)
    }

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
        VStack(spacing: 12) {
            if let recap = model.offeredRecap {
                row("Last week’s recap is ready", symbol: "sun.horizon", primary: "Watch") { model.markRecapSeen(recap.range); model.sheet = .recap(.week, recap.range) } secondary: { model.markRecapSeen(recap.range) }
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

    private func row(_ title: LocalizedStringKey, symbol: String, primary: LocalizedStringKey, action: @escaping () -> Void, secondary: (() -> Void)? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Palette.action).accessibilityHidden(true)
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Button(primary, action: action).buttonStyle(TextButtonStyle())
            if let secondary { Button("Dismiss", systemImage: "xmark", action: secondary).labelStyle(.iconOnly).foregroundStyle(Palette.secondary).frame(width: 44, height: 44) }
        }
        .surface(padding: 14)
    }
}

private struct ReflectionStrip: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Look back")
            AdaptiveRow(spacing: 10) {
                Button { model.sheet = .logActivity } label: { Label("Log an activity", systemImage: "plus") }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("logActivity")
                Button { model.sheet = .reflection(nil) } label: { Label("Phone time", systemImage: "iphone") }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("addReflection")
            }
        }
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
