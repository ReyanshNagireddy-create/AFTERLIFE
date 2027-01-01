import SwiftUI

/// Under a minute, skippable at every step, and restored where it was left.
struct WelcomeFlow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let step = model.workspace.profile.onboarding
        VStack(spacing: 0) {
            if step != .welcome { header(step) }
            switch step {
            case .welcome: WelcomePage()
            case .areas: AreasPage()
            case .goal: GoalPage()
            case .time: TimePage()
            case .suggestion, .finished: FirstSuggestionPage()
            }
        }
        // One sky behind every step, so answering never leaves the place it started in.
        .background {
            ZStack {
                SkyView(waterline: 0.46)
                LinearGradient(stops: [.init(color: Palette.canvas.opacity(0), location: 0.32), .init(color: Palette.canvas.opacity(0.42), location: 0.58), .init(color: Palette.canvas.opacity(0.86), location: 1)], startPoint: .top, endPoint: .bottom)
                Palette.canvas.opacity(step == .welcome ? 0 : 0.58)
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Palette.ink).environment(\.isOnSky, true).environment(\.colorScheme, .dark)
        .animation(Motion.settle, value: step)
    }

    private func header(_ step: OnboardingStep) -> some View {
        HStack {
            Button("Back", systemImage: "chevron.left") { back(from: step) }.labelStyle(.iconOnly).buttonStyle(TextButtonStyle())
            Spacer()
            Button("Skip") { skip() }.buttonStyle(TextButtonStyle()).accessibilityIdentifier("skipOnboarding")
        }
        .padding(.horizontal, 12)
    }

    private func back(from step: OnboardingStep) {
        let all = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step), index > 0 else { return }
        model.updateProfile { $0.onboarding = all[index - 1] }
    }

    /// Leaves a usable workspace with starter ideas and no invented history.
    private func skip() { model.finishOnboarding() }
}

private struct WelcomePage: View {
    @Environment(AppModel.self) private var model
    @State private var isPreparing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Make a little more room for what matters.")
                    .font(.system(size: 40, weight: .semibold)).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    .shadow(color: Palette.canvas.opacity(0.6), radius: 14)
                VStack(spacing: 10) {
                    Button("Get started") { model.updateProfile { $0.onboarding = .areas } }
                        .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("getStarted")
                    Button {
                        isPreparing = true
                        Task { await model.enterSample(); isPreparing = false }
                    } label: { Text("Explore a sample week") }
                        .buttonStyle(SkyButtonStyle(fills: true)).disabled(isPreparing).accessibilityIdentifier("exploreSample")
                    Text("The sample is fictional and stays separate from anything you add.")
                        .font(.footnote).foregroundStyle(Palette.ink.opacity(0.78)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
            }
            .padding(Metrics.margin)
        }
        .defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize)
    }
}

/// A question, its answers, and one button that stays above the keyboard.
struct QuestionPage<Content: View>: View {
    var title: LocalizedStringKey
    var detail: LocalizedStringKey?
    var button: LocalizedStringKey
    var isEnabled = true
    var action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).foregroundStyle(Palette.ink.opacity(0.82)) }
                }
                content
            }
            .padding(Metrics.margin).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(button, action: action).buttonStyle(PrimaryButtonStyle()).disabled(!isEnabled).accessibilityIdentifier("continue")
                .padding(.horizontal, Metrics.margin).padding(.vertical, 12).background(alignment: .bottom) { LinearGradient(colors: [Palette.canvas.opacity(0), Palette.canvas.opacity(0.9)], startPoint: .top, endPoint: .bottom).padding(.top, -28).ignoresSafeArea() }
        }
    }
}

private struct AreasPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let chosen = model.workspace.profile.draft.areas
        QuestionPage(title: "What would you like more time for?", detail: "Choose up to three.", button: "Continue", isEnabled: !chosen.isEmpty) {
            model.updateProfile { $0.onboarding = .goal }
        } content: {
            FlowLayout(spacing: 10) {
                ForEach(Area.allCases) { area in
                    ChoiceChip(title: area.title, symbol: area.symbol, isSelected: chosen.contains(area)) {
                        model.updateProfile { profile in
                            if let index = profile.draft.areas.firstIndex(of: area) { profile.draft.areas.remove(at: index) }
                            else if profile.draft.areas.count < 3 { profile.draft.areas.append(area) }
                        }
                    }
                    .disabled(chosen.count >= 3 && !chosen.contains(area))
                    .opacity(chosen.count >= 3 && !chosen.contains(area) ? 0.5 : 1)
                    .accessibilityIdentifier("area.\(area.rawValue)")
                }
            }
        }
    }
}

private struct GoalPage: View {
    @Environment(AppModel.self) private var model
    @State private var goal = ""
    @State private var action = ""

    var body: some View {
        let area = model.workspace.profile.draft.areas.first ?? .custom
        QuestionPage(title: "Name one thing to make time for", detail: "Use your own words. You can change this later.", button: "Continue",
                     isEnabled: !goal.trimmingCharacters(in: .whitespaces).isEmpty) {
            save(next: .time)
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                field("Goal", prompt: "Take better photos", text: $goal, id: "goalTitle")
                field("A small first action", prompt: "Photograph a reflection", text: $action, id: "firstAction")
                if !area.examples.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Or start from an example").font(.subheadline).foregroundStyle(Palette.ink.opacity(0.82))
                        ForEach(area.examples, id: \.goal) { example in
                            Button { goal = example.goal; action = example.action } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(example.goal).font(.body.weight(.semibold))
                                    Text(example.action).font(.subheadline).foregroundStyle(Palette.ink.opacity(0.78))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                .background(.white.opacity(0.10), in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onAppear { goal = model.workspace.profile.draft.goalTitle; action = model.workspace.profile.draft.firstAction }
        // Every keystroke is safe: a relaunch returns here with the text in place.
        .task(id: goal + "\u{1}" + action) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save(next: nil)
        }
    }

    private func save(next: OnboardingStep?) {
        model.updateProfile {
            $0.draft.goalTitle = goal
            $0.draft.firstAction = action
            if let next { $0.onboarding = next }
        }
    }

    private func field(_ title: LocalizedStringKey, prompt: LocalizedStringKey, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            TextField(title, text: text, prompt: Text(prompt).foregroundStyle(Palette.secondary), axis: .vertical).roomyPrompt()
                .lineLimit(1...3).padding(14).background(Palette.surface.opacity(0.85), in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Metrics.smallCorner, style: .continuous).strokeBorder(.white.opacity(0.22)))
                .accessibilityIdentifier(id)
        }
    }
}

private struct TimePage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let profile = model.workspace.profile
        QuestionPage(title: "When do you usually have a little time?", detail: "A rough idea is enough.", button: profile.windows.isEmpty ? "Decide later" : "Continue") {
            createGoals()
        } content: {
            VStack(alignment: .leading, spacing: 24) {
                FlowLayout(spacing: 10) {
                    ForEach(FreeWindow.allCases) { window in
                        ChoiceChip(title: window.title, isSelected: profile.windows.contains(window)) {
                            model.updateProfile { if $0.windows.contains(window) { $0.windows.remove(window) } else { $0.windows.insert(window) } }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("How long is it, usually?").font(.headline)
                    FlowLayout(spacing: 10) {
                        ForEach([5, 10, 15, 30, 45], id: \.self) { minutes in
                            ChoiceChip(title: Phrase.duration(minutes * 60), isSelected: profile.defaultMinutes == minutes) { model.updateProfile { $0.defaultMinutes = minutes } }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("How much energy do you have then?").font(.headline)
                    FlowLayout(spacing: 10) {
                        ChoiceChip(title: String(localized: "It varies"), isSelected: profile.defaultEnergy == nil) { model.updateProfile { $0.defaultEnergy = nil } }
                        ForEach(EnergyLevel.allCases) { level in
                            ChoiceChip(title: level.title, isSelected: profile.defaultEnergy == level) { model.updateProfile { $0.defaultEnergy = level } }
                        }
                    }
                }
            }
        }
    }

    private func createGoals() {
        let now = model.clock.now
        model.commit { ws in
            let draft = ws.profile.draft
            if ws.goals.isEmpty {
                for (index, area) in (draft.areas.isEmpty ? [.custom] : draft.areas).enumerated() {
                    let isNamed = index == 0 && !draft.goalTitle.trimmingCharacters(in: .whitespaces).isEmpty
                    // Other chosen areas become plain, editable goals named after the area.
                    let goal = Goal(title: isNamed ? draft.goalTitle : area.title, area: area, firstAction: isNamed ? draft.firstAction : "",
                                    priority: index == 0 ? .high : .normal, minutes: ws.profile.defaultMinutes, now: now)
                    ws.goals.append(goal)
                    AppModel.syncFirstAction(&ws, goal: goal, now: now)
                    if index == 0 { ws.milestones += SkillEngine.starterPath(for: goal, now: now) }
                }
            }
            ws.profile.onboarding = .suggestion
        }
        model.choices = TodayChoices(model.workspace.profile)
        model.shownThisRound = []
        model.refreshSuggestion()
    }
}

private struct FirstSuggestionPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Here’s one to try").font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if let pick = model.suggestion {
                    VStack(alignment: .leading, spacing: 12) {
                        AreaLabel(area: pick.activity.area, title: pick.goal?.title)
                        Text(pick.activity.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(pick.reason(minutes: model.choices.minutes)).foregroundStyle(Palette.secondary)
                        Text(Phrase.duration(pick.minutes * 60)).font(.time(.title3)).foregroundStyle(Palette.action)
                    }
                    .surface()
                }
            }
            .padding(Metrics.margin)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button("Start now") { model.finishOnboarding(); model.startSuggestion() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("startNow")
                HStack(spacing: 10) {
                    Button("Something else") { model.anotherIdea() }.buttonStyle(QuietButtonStyle())
                    Button("Plan for later") { model.planSuggestion(day: model.today + 1); model.finishOnboarding() }.buttonStyle(QuietButtonStyle())
                }
            }
            .padding(.horizontal, Metrics.margin).padding(.vertical, 12).background(alignment: .bottom) { LinearGradient(colors: [Palette.canvas.opacity(0), Palette.canvas.opacity(0.9)], startPoint: .top, endPoint: .bottom).padding(.top, -28).ignoresSafeArea() }
        }
    }
}
