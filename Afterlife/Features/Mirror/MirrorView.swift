import SwiftUI

/// The learning model, turned around so the person can look at it. Everything it believes is here,
/// with the answers it came from and a way to take each one back.
struct MirrorView: View {
    @Environment(AppModel.self) private var model
    @State private var opened: CueLearner.Finding?
    @State private var confirmsReset = false
    @State private var confirmsDelete = false

    var body: some View {
        let settings = model.attention, now = model.clock.now
        let findings = CueLearner.findings(model.workspace.intents, generation: settings.learningGeneration, now: now)
        let known = CueLearner.ratings(model.workspace.intents, generation: settings.learningGeneration, before: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(headline(findings, known.count)).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityIdentifier("mirrorHeadline")
                    Text(known.isEmpty ? "It learns only when you say whether a reminder was helpful." : "From \(known.count) answers you gave. Silence, early finishes and time spent teach it nothing.").foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !known.isEmpty { Reflection(estimates: estimates(known, settings, now)) }
                ForEach(findings) { finding in FindingCard(finding: finding) { opened = finding } }
                controls(settings)
                actions(settings, known.count)
            }
            .padding(Metrics.margin).padding(.bottom, 24)
        }
        .pageBackground().navigationTitle("What AFTERLIFE learned").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $opened) { FindingDetail(finding: $0).foregroundStyle(Palette.ink).presentationBackground(Palette.canvas) }
        .alert("Start learning again?", isPresented: $confirmsReset) {
            Button("Reset learning", role: .destructive) { model.resetLearning() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Earlier answers stay in your ledger, but stop affecting which reminder you get.") }
        .alert("Delete every rating?", isPresented: $confirmsDelete) {
            Button("Delete ratings", role: .destructive) { model.deleteAttention(.learning) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This can’t be undone. Your plans stay.") }
    }

    private func headline(_ findings: [CueLearner.Finding], _ count: Int) -> String {
        if let first = findings.first { return first.sentence }
        if count == 0 { return String(localized: "Nothing learned yet") }
        return String(localized: "Not enough answers to say anything yet")
    }

    private func estimates(_ known: [CueLearner.Rating], _ settings: AttentionSettings, _ now: Date) -> [CueLearner.Estimate] {
        let context = CueLearner.context(purposeID: settings.lastPurposeID ?? PurposeOption.reply, minutes: settings.lastMinutes ?? 5, workspace: model.workspace, now: now, zone: model.clock.timeZone())
        return CueKind.allCases.filter { cue in known.contains { $0.cue == cue } }.map { CueLearner.estimate($0, in: context, from: known, now: now) }.sorted { $0.mean > $1.mean }
    }

    private func controls(_ settings: AttentionSettings) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { settings.learns }, set: { model.setLearning(on: $0) })) {
                VStack(alignment: .leading, spacing: 3) { Text("Learn my preferences").font(.headline); Text("Lets your answers choose which reminder you get.").font(.subheadline).foregroundStyle(Palette.secondary) }
            }
            .accessibilityIdentifier("learns")
            Divider()
            Toggle(isOn: Binding(get: { settings.explores && !settings.explorationPaused }, set: { on in model.changeAttention { $0.explores = on; if on { $0.explorationPaused = false } } })) {
                VStack(alignment: .leading, spacing: 3) { Text("Try different reminders").font(.headline); Text("About one plan in ten, and at most once a day, uses another kind you’ve approved.").font(.subheadline).foregroundStyle(Palette.secondary) }
            }
            .accessibilityIdentifier("explores")
            if settings.explorationPaused { Label("Paused, because you said “Too often”. Turn it back on whenever you like.", systemImage: "pause.circle").font(.subheadline) }
            if settings.explores {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Kinds you approve").font(.subheadline.weight(.semibold))
                    FlowLayout(spacing: 8) {
                        ForEach(CueKind.rotating) { cue in
                            ChoiceChip(title: cue.title, isSelected: settings.approvedCues.contains(cue)) { model.changeAttention { if $0.approvedCues.contains(cue) { $0.approvedCues.remove(cue) } else { $0.approvedCues.insert(cue) } } }
                        }
                        ChoiceChip(title: String(localized: "No reminder"), isSelected: settings.includesNoReminder) { model.changeAttention { $0.includesNoReminder.toggle() } }
                    }
                    if settings.approvedCues.contains(.nextActivity) {
                        TextField("Next activity", text: Binding(get: { settings.nextActivity }, set: { text in model.changeAttention { $0.nextActivity = String(text.prefix(80)) } }), prompt: Text("Something you’d like to do next")).padding(.horizontal, 16).frame(minHeight: 48).background(Palette.control, in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    if settings.approvedCues.contains(.purposeReminder), !settings.showsPurposeOnLockScreen {
                        Text("“What you came for” also needs “Show the reason on the lock screen”.").font(.footnote).foregroundStyle(Palette.secondary)
                    }
                }
            }
            Divider()
            Toggle(isOn: Binding(get: { settings.usesSchoolContext }, set: { on in model.changeAttention { $0.usesSchoolContext = on } })) {
                VStack(alignment: .leading, spacing: 3) { Text("Consider deadlines").font(.headline); Text("Notes only whether something is due today, soon or later. Never which assignment.").font(.subheadline).foregroundStyle(Palette.secondary) }
            }
        }
        .surface()
    }

    private func actions(_ settings: AttentionSettings, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("How it decides").font(.headline)
                Text("Recent answers count more: one from 28 days ago counts half as much as one from today. Answers from the same time of day and a similar length count most. Your own setting wins every tie.").font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Compare two reminders fairly") { model.go(to: .experimentSetup(ExperimentTemplate.cueTrial), tab: .experiments) }.buttonStyle(QuietButtonStyle()).accessibilityHint("Sets up a randomized experiment")
            AdaptiveRow(spacing: 10) {
                Button("Reset learning") { confirmsReset = true }.buttonStyle(QuietButtonStyle()).disabled(count == 0).accessibilityIdentifier("resetLearning")
                Button("Delete ratings") { confirmsDelete = true }.buttonStyle(QuietButtonStyle()).disabled(count == 0)
            }
        }
    }
}

extension CueLearner.Finding {
    /// "You rated a silent banner helpful on 7 of 9 evenings." Counts, never a claim about why.
    var sentence: String {
        let name = cue.title.lowercased()
        switch dayPart {
        case .morning: return String(localized: "You rated “\(name)” helpful on \(helpful) of \(total) mornings.")
        case .afternoon: return String(localized: "You rated “\(name)” helpful on \(helpful) of \(total) afternoons.")
        case .evening: return String(localized: "You rated “\(name)” helpful on \(helpful) of \(total) evenings.")
        case .night: return String(localized: "You rated “\(name)” helpful on \(helpful) of \(total) nights.")
        }
    }
}

/// Each reminder's share of "helpful" answers with the range it could really be. The band and its
/// reflection are the same data: what you said above, what the model holds below.
private struct Reflection: View {
    var estimates: [CueLearner.Estimate]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("How often each was helpful").font(.headline)
                Text("Dots are your answers. The band is where the true share probably is.").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            ForEach(estimates) { estimate in
                VStack(alignment: .leading, spacing: 6) {
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        Label(estimate.cue.title, systemImage: estimate.cue.symbol).font(.subheadline.weight(.medium))
                        Spacer(minLength: 0)
                        Text("\(estimate.yes) of \(estimate.total)").font(.time(.subheadline)).foregroundStyle(Palette.secondary)
                    }
                    MirrorBand(low: estimate.low, high: estimate.high, share: Double(estimate.yes) / Double(max(1, estimate.total)), mean: estimate.mean, grown: grown).frame(height: 46)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(estimate.cue.title).accessibilityValue("Helpful \(estimate.yes) of \(estimate.total) times. The true share is probably between \(Phrase.percent(estimate.low)) and \(Phrase.percent(estimate.high)).")
            }
            HStack { Text("Never"); Spacer(); Text("Half the time"); Spacer(); Text("Always") }.font(.caption).foregroundStyle(Palette.secondary).accessibilityHidden(true)
        }
        .surface()
        .onAppear { if reduceMotion { grown = 1 } else { withAnimation(.spring(duration: 0.8, bounce: 0.1)) { grown = 1 } } }
    }
}

private struct MirrorBand: View, Animatable {
    var low: Double, high: Double, share: Double, mean: Double, grown: Double
    nonisolated var animatableData: Double { get { grown } set { grown = newValue } }

    var body: some View {
        Canvas { context, size in
            let line = size.height * 0.46
            func x(_ value: Double) -> CGFloat { 6 + CGFloat(value) * (size.width - 12) }
            var axis = Path()
            axis.move(to: CGPoint(x: x(0), y: line)); axis.addLine(to: CGPoint(x: x(1), y: line))
            context.stroke(axis, with: .color(Palette.hairline), lineWidth: 1)
            let middle = x(mean), left = middle - (middle - x(low)) * grown, right = middle + (x(high) - middle) * grown
            let band = CGRect(x: left, y: line - 13, width: max(2, right - left), height: 13), below = CGRect(x: left, y: line, width: max(2, right - left), height: 17)
            context.fill(Path(roundedRect: band, cornerRadius: 4), with: .color(Palette.aurora.opacity(0.30)))
            context.fill(Path(roundedRect: below, cornerRadius: 4), with: .linearGradient(Gradient(colors: [Palette.lavender.opacity(0.26), Palette.lavender.opacity(0.02)]), startPoint: CGPoint(x: 0, y: line), endPoint: CGPoint(x: 0, y: line + 17)))
            context.fill(Path(ellipseIn: CGRect(x: x(share) - 5, y: line - 11.5, width: 10, height: 10)), with: .color(Palette.aurora))
            context.fill(Path(ellipseIn: CGRect(x: middle - 4, y: line + 3, width: 8, height: 8)), with: .color(Palette.lavender.opacity(0.8)))
        }
    }
}

private struct FindingCard: View {
    @Environment(AppModel.self) private var model
    var finding: CueLearner.Finding
    var open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(finding.sentence).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text("\(Phrase.range(DayRange(finding.firstDay, finding.lastDay))). One answer a day.").font(.subheadline).foregroundStyle(Palette.secondary)
            AdaptiveRow(spacing: 10) {
                Button("View examples", action: open).buttonStyle(QuietButtonStyle(fills: false)).accessibilityIdentifier("viewExamples")
                Button("Forget this pattern") { model.forgetPattern(finding) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("forgetPattern")
            }
        }
        .surface()
    }
}

/// The answers behind one sentence, each one correctable.
private struct FindingDetail: View {
    @Environment(AppModel.self) private var model
    var finding: CueLearner.Finding
    var body: some View {
        NavigationStack {
            JournalList {
                Section {
                    Text(finding.sentence).font(.headline)
                    Text("It would change if you answered differently on a few more days, or corrected an answer below. It describes your answers. It doesn’t show that the reminder changed what you did.").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Section("Your answers") {
                    ForEach(model.workspace.intents.filter { finding.planIDs.contains($0.id) }.sorted { $0.startedAt > $1.startedAt }) { plan in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(Phrase.mediumDate(plan.day)), \(model.attention.purposeTitle(plan.purposeID))")
                            if plan.day != model.today, plan.cue.reason != .yourChoice { Text(plan.cue.reason.title).font(.footnote).foregroundStyle(Palette.secondary) }
                            Picker("Helpful?", selection: Binding(get: { plan.helpful }, set: { model.rateCue(plan.id, helpful: $0) })) { Text("Helpful").tag(Bool?.some(true)); Text("Not helpful").tag(Bool?.some(false)); Text("No answer").tag(Bool?.none) }.pickerStyle(.segmented)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .journalList().navigationTitle("Examples").navigationBarTitleDisplayMode(.inline).toolbar { CloseButton() }
        }
    }
}
