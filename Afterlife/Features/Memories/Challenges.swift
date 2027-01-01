import SwiftUI

/// A challenge is a title and two dates. Nobody else's progress appears here, and yours goes
/// nowhere unless you share a card yourself.
struct ChallengeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    @State private var edits = false
    @State private var confirms = false
    @State private var card: Card?

    private enum Card: Identifiable { case invitation, progress; var id: Self { self } }

    var body: some View {
        if let id, let challenge = model.workspace.challenges[id: id], !edits { page(challenge) }
        else if id != nil && !edits {
            NavigationStack { EmptyNote(title: "This challenge was deleted", message: "Nothing else changed.").padding(Metrics.margin).frame(maxHeight: .infinity, alignment: .top).pageBackground().toolbar { CloseButton() } }
        } else { ChallengeEditor(existing: model.workspace.challenges[id: id]) }
    }

    private func page(_ challenge: Challenge) -> some View {
        let days = Array(DayRange(challenge.firstDay, challenge.lastDay).days)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: challenge.title).font(.title.bold())
                        if !challenge.activity.isEmpty { Text(verbatim: challenge.activity).font(.title3).foregroundStyle(Palette.secondary) }
                        Text(Phrase.range(DayRange(challenge.firstDay, challenge.lastDay))).foregroundStyle(Palette.secondary)
                    }
                    SectionTitle(title: "Days you did it")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                        ForEach(days, id: \.self) { day in
                            let isDone = challenge.checkedDays.contains(day), isAhead = day > model.today
                            Button { model.toggleChallengeDay(challenge.id, day) } label: {
                                Group { if isDone { Image(systemName: "checkmark").fontWeight(.bold) } else { Text(day.components.day, format: .number).font(.time(.body)) } }
                                    .frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(isDone ? Palette.onAction : isAhead ? Palette.secondary : Palette.ink)
                                    .background(isDone ? Palette.action : isAhead ? .clear : Palette.control, in: .rect(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain).disabled(isAhead).accessibilityLabel(Phrase.mediumDate(day)).accessibilityAddTraits(isDone ? .isSelected : [])
                        }
                    }
                    VStack(spacing: 10) {
                        Button("Invite someone") { card = .invitation }.buttonStyle(PrimaryButtonStyle())
                        Button("Share how it’s going") { card = .progress }.buttonStyle(QuietButtonStyle()).disabled(challenge.checkedDays.isEmpty)
                        Button("Edit") { edits = true }.buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(Metrics.margin)
            }
            .pageBackground().navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Delete", systemImage: "trash") { confirms = true } }
                CloseButton()
            }
            .alert("Delete this challenge?", isPresented: $confirms) {
                Button("Delete", role: .destructive) { dismiss(); model.deleteChallenge(challenge.id) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Your logged activities stay.") }
            .sheet(item: $card) { kind in ShareChallengeView(challenge: challenge, showsProgress: kind == .progress).foregroundStyle(Palette.ink) }
        }
    }
}

private struct ChallengeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var existing: Challenge?
    @State private var title = ""
    @State private var activity = ""
    @State private var first = Date()
    @State private var last = Date()
    @State private var loaded = false

    var body: some View {
        let zone = model.clock.timeZone()
        NavigationStack {
            JournalForm {
                Section {
                    TextField("Challenge", text: $title, prompt: Text("Seven evening walks"), axis: .vertical).roomyPrompt().accessibilityIdentifier("challengeTitle").onChange(of: title) { _, new in title = String(new.prefix(ChallengeFile.maxTitle)) }.accessibilityIdentifier("challengeTitle")
                    TextField("What to do", text: $activity, prompt: Text("Walk for ten minutes after dinner"), axis: .vertical).roomyPrompt().onChange(of: activity) { _, new in activity = String(new.prefix(ChallengeFile.maxActivity)) }
                }
                Section {
                    DatePicker("Starts", selection: $first, displayedComponents: .date)
                    DatePicker("Ends", selection: $last, in: first...first.addingTimeInterval(Double(ChallengeFile.maxDays - 1) * 86_400), displayedComponents: .date)
                }
            }
            .journalList().navigationTitle(existing == nil ? "New challenge" : "Edit challenge").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let start = LocalDay(first, in: zone), end = max(start, LocalDay(last, in: zone)), now = model.clock.now
                        var challenge = existing ?? Challenge(createdAt: now, modifiedAt: now, title: "", activity: "", firstDay: start, lastDay: end)
                        challenge.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        challenge.activity = activity.trimmingCharacters(in: .whitespacesAndNewlines)
                        challenge.firstDay = start
                        challenge.lastDay = end
                        challenge.checkedDays = challenge.checkedDays.filter { $0 >= start && $0 <= end }
                        model.saveChallenge(challenge)
                        dismiss()
                    }
                    .unavailable(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("saveChallenge")
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            title = existing?.title ?? ""
            activity = existing?.activity ?? ""
            first = (existing?.firstDay ?? model.today).date(minuteOfDay: 720, in: zone)
            last = (existing?.lastDay ?? model.today + 6).date(minuteOfDay: 720, in: zone)
        }
    }
}

/// Shown when someone opens an invitation file. Nothing is saved until they join.
struct InvitationSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var challenge: Challenge
    var body: some View {
        NavigationStack {
            ScrollView {
              VStack(alignment: .leading, spacing: 18) {
                Text("You’ve been invited").foregroundStyle(Palette.secondary)
                Text(verbatim: challenge.title).font(.title.bold())
                if !challenge.activity.isEmpty { Text(verbatim: challenge.activity).font(.title3) }
                Text(Phrase.range(DayRange(challenge.firstDay, challenge.lastDay)))
                Text("Joining adds it to your Memories tab. The person who invited you won’t know, and nothing you log is sent to them.").foregroundStyle(Palette.secondary)
                Button("Join") { model.saveChallenge(challenge); model.say(String(localized: "You’re in.")); dismiss() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("joinChallenge")
                Button("No thanks") { dismiss() }.buttonStyle(QuietButtonStyle())
              }
              .padding(Metrics.margin).padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .pageBackground()
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ShareChallengeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    var challenge: Challenge
    var showsProgress: Bool
    @State private var image: UIImage?
    @State private var outgoing: OutgoingFile?

    var body: some View {
        NavigationStack {
            ScrollView {
              VStack(spacing: 16) {
                if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).overlay { RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).strokeBorder(Palette.hairline) }.accessibilityLabel("Preview of the card") } else { ProgressView().frame(maxHeight: .infinity) }
                Button("Share image") { send(image?.pngData(), "Afterlife challenge.png") }.buttonStyle(PrimaryButtonStyle()).disabled(image == nil)
                if !showsProgress {
                    Button("Share invitation file") { send(try? ChallengeFile(challenge).encoded(), "Challenge.afterlifechallenge") }.buttonStyle(QuietButtonStyle())
                    Text("The file opens in Afterlife. It holds the title, activity and dates, and nothing about you.").font(.subheadline).foregroundStyle(Palette.secondary)
                }
              }
              .padding(Metrics.margin)
            }
            .pageBackground().navigationTitle(showsProgress ? "Share progress" : "Invite someone").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task {
            let challenge = challenge, progress = showsProgress, isDark = scheme == .dark, renderer = await SkyRenderer.load()
            image = await Task.detached { ChallengeCard.draw(challenge, showsProgress: progress, isDark: isDark, renderer: renderer) }.value
        }
        .sheet(item: $outgoing, onDismiss: ExportFolder.clear) { file in ActivitySheet(url: file.url) { outgoing = nil } }
        .onDisappear(perform: ExportFolder.clear)
    }

    private func send(_ data: Data?, _ name: String) {
        guard let data else { return }
        do {
            let url = try ExportFolder.file(named: name)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            outgoing = OutgoingFile(url: url)
        } catch { model.problem = .init(title: String(localized: "The file wasn’t saved"), message: String(localized: "Free up some space and try again.")) }
    }
}

enum ChallengeCard {
    static func draw(_ challenge: Challenge, showsProgress: Bool, isDark: Bool, renderer: SkyRenderer? = nil) -> UIImage {
        let size = CGSize(width: 1080, height: 1080)
        let text = UIColor(hex: 0xF2F5FF), quiet = UIColor(hex: 0xC3CEE2)
        let total = challenge.lastDay - challenge.firstDay + 1
        return RecapRenderer.image(size) { context in
            RecapRenderer.land(renderer, light: .pure(isDark ? .midnight : .twilight), waterline: 0.46, seconds: 20, in: CGRect(origin: .zero, size: size), context)
            let dark = UIColor(hex: 0x070B14), colors = [dark.withAlphaComponent(0).cgColor, dark.withAlphaComponent(0.88).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) { context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 380), end: CGPoint(x: 0, y: 760), options: .drawsAfterEndLocation) }
            days(challenge, total: total, showsProgress: showsProgress, in: context)
            var y: CGFloat = 590
            y += RecapRenderer.draw(challenge.title, RecapRenderer.font(76, .semibold), text, at: CGPoint(x: 80, y: y), width: 920, lines: 3) + 14
            if !challenge.activity.isEmpty { y += RecapRenderer.draw(challenge.activity, RecapRenderer.font(40, .regular), text, at: CGPoint(x: 80, y: y), width: 920, lines: 2) + 14 }
            let detail = showsProgress ? String(localized: "\(challenge.checkedDays.count) of \(Phrase.days(total)) so far") : Phrase.range(DayRange(challenge.firstDay, challenge.lastDay))
            RecapRenderer.draw(detail, RecapRenderer.font(40, .regular), quiet, at: CGPoint(x: 80, y: y), width: 920, lines: 1)
            RecapRenderer.draw("Afterlife", RecapRenderer.font(30, .semibold), quiet, at: CGPoint(x: 80, y: 1006), width: 920, lines: 1)
        }
    }

    /// One place on the arc for each day, and a star on the days that were done.
    private static func days(_ challenge: Challenge, total: Int, showsProgress: Bool, in context: CGContext) {
        let shown = min(total, 60), radius = min(22, 420 / CGFloat(shown))
        for index in 0..<shown {
            let share = shown == 1 ? 0.5 : Double(index) / Double(shown - 1), angle = Double.pi * (0.94 - 0.88 * share)
            let point = CGPoint(x: 540 + CGFloat(cos(angle)) * 430, y: 470 - CGFloat(sin(angle)) * 330)
            if showsProgress && challenge.checkedDays.contains(challenge.firstDay + index) { StarPainter.paint(.milestone, at: point, size: max(9, radius), glow: 0.3, in: context) } else {
                context.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
                context.setLineWidth(2.5)
                context.strokeEllipse(in: CGRect(x: point.x - radius * 0.42, y: point.y - radius * 0.42, width: radius * 0.84, height: radius * 0.84))
            }
        }
    }
}
