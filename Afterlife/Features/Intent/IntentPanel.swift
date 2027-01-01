import SwiftUI

/// Today's place for screen-use plans: start one, watch the one that's running, or answer it.
struct IntentPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let plan = model.workspace.activeIntent { ActivePlan(plan: plan) }
            else {
                // The question never stands in the way of the next plan.
                VStack(alignment: .leading, spacing: 18) {
                    StartRow()
                    if let plan = model.planToRate { Divider(); CueQuestion(plan: plan) }
                }
            }
        }
        .surface(padding: 18)
        .animation(Motion.settle, value: model.workspace.activeIntent?.id)
        .animation(Motion.settle, value: model.planToRate?.id)
    }
}

extension AppModel {
    /// The last answered plan, if its reminder hasn't been rated. Asked once, for a couple of hours, here only.
    var planToRate: IntentPlan? {
        guard let plan = workspace.intents.last(where: { $0.ending == .done || $0.ending == .ended }), plan.id != hiddenCueQuestion, plan.ratedAt == nil, !plan.saidTooOften,
              // Nothing rang if notifications are off, so there's nothing to ask about.
              plan.cue.kind != .off, !plan.reminder.wasDenied, let answered = plan.endedAt ?? plan.reminder.respondedAt, clock.now.timeIntervalSince(answered) < 2 * 3600,
              // Someone who finished early never met the reminder, so there's nothing to rate.
              answered >= plan.deadline || !plan.extensions.isEmpty || plan.reminder.seenDeliveredAt != nil else { return nil }
        return plan
    }

    func startFavorite() async {
        guard let favorite = attention.favorite else { sheet = .startIntent; return }
        await startIntent(IntentRequest(purposeID: favorite.purposeID, minutes: favorite.minutes, aliasID: favorite.aliasID, entry: .favorite))
    }
}

private struct StartRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Opening an app?").font(.headline)
                    Text("Decide how long first.").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                Button("Set a time") { model.sheet = .startIntent }.buttonStyle(QuietButtonStyle(fills: false)).accessibilityIdentifier("setTime")
            }
            if let favorite = model.attention.favorite {
                Button { Task { await model.startFavorite() } } label: {
                    Label("\(model.attention.purposeTitle(favorite.purposeID)), \(Phrase.duration(favorite.minutes * 60))", systemImage: PurposeOption.symbol(favorite.purposeID)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(model.attention.purposeTitle(favorite.purposeID)), \(Phrase.minutes(favorite.minutes))")
                }
                .buttonStyle(QuietButtonStyle()).accessibilityHint("Starts right away").accessibilityIdentifier("startFavorite")
            }
        }
    }
}

private struct ActivePlan: View {
    @Environment(AppModel.self) private var model
    var plan: IntentPlan

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = model.clock.read(), left = IntentEngine.remaining(plan, at: now), isOver = left <= 0
            let total = Double(plan.revisedSeconds)
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    PlanArc(elapsed: isOver ? 1 : 1 - left / max(1, total), original: Double(plan.originalSeconds) / max(1, total))
                    VStack(spacing: 2) {
                        Text(isOver ? Phrase.countdown(0) : Phrase.countdown(Int(left.rounded(.up)))).font(.numeral(44)).contentTransition(.numericText(countsDown: true))
                            .accessibilityLabel(isOver ? Text("Time’s up") : Text("Time left")).accessibilityValue(isOver ? "" : Phrase.spokenLength(left)).accessibilityIdentifier("planLeft")
                        Text(model.attention.purposeTitle(plan.purposeID)).font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(2).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 60)
                }
                .frame(height: 168)
                if isOver { Text("Your \(Phrase.minutes(plan.revisedSeconds / 60)) are up. All done?").font(.headline).frame(maxWidth: .infinity) }
                if plan.reminder.wasDenied, model.reminderPermission == .notAsked {
                    if !isOver {
                        AdaptiveRow(spacing: 12) {
                            Text("This plan has no reminder yet.").font(.footnote).foregroundStyle(Palette.secondary)
                            Spacer(minLength: 0)
                            Button("Allow reminders") { Task { await model.allowPlanReminder() } }.buttonStyle(QuietButtonStyle(fills: false)).accessibilityIdentifier("allowReminders")
                        }
                    }
                } else if plan.reminder.wasDenied {
                    Text("Notifications are off for Afterlife, so the time only shows here.").font(.footnote).foregroundStyle(Palette.secondary)
                } else if plan.cue.isSilenced {
                    Text("It’ll be quiet hours, so the reminder has no sound.").font(.footnote).foregroundStyle(Palette.secondary)
                }
                AdaptiveRow(spacing: 8) {
                    Button("Done") { Task { await model.finishIntent(as: .done) } }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("planDone")
                    Button("+5 min") { Task { await model.extendIntent() } }.buttonStyle(QuietButtonStyle()).accessibilityLabel("Add 5 minutes").accessibilityIdentifier("planExtend")
                    Button("End") { Task { await model.finishIntent(as: .ended) } }.buttonStyle(QuietButtonStyle()).accessibilityLabel("End without an answer").accessibilityIdentifier("planEnd")
                }
            }
            .onChange(of: isOver) { _, over in if over { model.settleIntent() } }
        }
        .sensoryFeedback(Touch.complete, trigger: plan.ending)
    }
}

/// "Was that cue helpful?" Never sent as a notification.
private struct CueQuestion: View {
    @Environment(AppModel.self) private var model
    var plan: IntentPlan
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Was that reminder helpful?").font(.headline)
                    Text(plan.cue.kind.title).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                Button("Skip this question", systemImage: "xmark") { model.hiddenCueQuestion = plan.id }.buttonStyle(IconButtonStyle(tint: Palette.secondary))
            }
            AdaptiveRow(spacing: 8) {
                Button("Yes") { model.rateCue(plan.id, helpful: true) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("cueYes")
                Button("No") { model.rateCue(plan.id, helpful: false) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("cueNo")
                Button("Too often") { model.markTooOften(plan.id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("cueTooOften")
            }
        }
    }
}
