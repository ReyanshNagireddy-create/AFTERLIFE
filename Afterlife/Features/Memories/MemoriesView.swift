import SwiftUI
import UniformTypeIdentifiers

/// A stored photo, decoded away from the main thread at the size it is shown.
struct StoredPhoto: View {
    @Environment(AppModel.self) private var model
    var asset: MediaAsset
    var maxPixels = 640
    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            Palette.control
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else if isMissing { Label("This photo is missing", systemImage: "photo.badge.exclamationmark").font(.subheadline).foregroundStyle(Palette.secondary) }
        }
        .task(id: "\(asset.id)-\(maxPixels)") {
            let name = maxPixels <= MediaStore.thumbnailPixels ? asset.thumbnailName : asset.fileName
            image = await model.media.image(named: name, maxPixels: maxPixels)
            isMissing = image == nil
        }
        // Decoded photos are large, so a row that scrolls away gives its picture back.
        .onDisappear { image = nil }
        .accessibilityHidden(true)
    }
}

private extension View {
    func journalRow(vertical: CGFloat = 20) -> some View {
        listRowInsets(EdgeInsets(top: vertical, leading: Metrics.margin, bottom: vertical, trailing: Metrics.margin)).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

struct MemoriesView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var importsInvitation = false

    enum Place: Hashable { case memory(UUID), lookBack }

    var body: some View {
        let ws = model.workspace
        let memories = ws.memories.sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }
        NavigationStack(path: $path) {
            // A list, not a lazy stack: rows are recycled, and a stack this uneven never settled on its height.
            List {
                if let recap = model.offeredRecap { RecapOffer(recap: recap).journalRow() }
                ForEach(ws.capsules.filter { $0.revealDay <= model.today && $0.openedAt == nil }) { capsule in DueNote(capsule: capsule).journalRow() }
                if memories.isEmpty {
                    EmptyNote(title: "Keep something from today", message: "A photo, a sentence, or both. It stays on this phone.") {
                        Button("Add a memory") { model.sheet = .memory(nil, sessionID: nil) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8).accessibilityIdentifier("addFirstMemory")
                    }
                    .journalRow()
                }
                ForEach(Array(memories.enumerated()), id: \.element.id) { index, memory in
                    VStack(alignment: .leading, spacing: 18) {
                        if index == 0 || memories[index - 1].day.monthStart != memory.day.monthStart {
                            Text(Phrase.monthName(memory.day)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        }
                        Button { path.append(Place.memory(memory.id)) } label: { MemoryEntry(memory: memory, asset: ws.assets[id: memory.assetID]) }
                            .buttonStyle(.plain).accessibilityIdentifier("memory")
                    }
                    .journalRow()
                }
                if !ws.confirmedSessions.isEmpty || !memories.isEmpty {
                    Button { path.append(Place.lookBack) } label: { rowLabel("Look back", detail: "Any week, month or year", symbol: "calendar") }.buttonStyle(.plain).accessibilityIdentifier("lookBack").journalRow()
                }
                if ws.capsules.contains(where: { $0.revealDay > model.today || $0.openedAt != nil }) { notes(ws.capsules).journalRow() }
                if !ws.challenges.isEmpty { challenges(ws.challenges).journalRow() }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .pageBackground().navigationTitle("Memories")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Add", systemImage: "plus") {
                        Button("Memory", systemImage: "photo") { model.sheet = .memory(nil, sessionID: nil) }
                        Button("Note to my future self", systemImage: "envelope") { model.sheet = .capsule(nil) }
                        Button("Challenge", systemImage: "flag") { model.sheet = .challenge(nil) }
                        Button("Open an invitation", systemImage: "tray.and.arrow.down") { importsInvitation = true }
                    }
                    .accessibilityIdentifier("addMemoryMenu")
                }
                SettingsButton()
            }
            .navigationDestination(for: Place.self) { place in
                switch place {
                case .memory(let id): MemoryPage(id: id)
                case .lookBack: LookBackView()
                }
            }
            .fileImporter(isPresented: $importsInvitation, allowedContentTypes: [.afterlifeChallenge, .json]) { if case .success(let url) = $0 { model.open(url) } }
        }
    }

    private func rowLabel(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(Palette.action).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(detail).font(.subheadline).foregroundStyle(Palette.secondary) }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).accessibilityHidden(true)
        }
        .surface(padding: 18)
    }

    @ViewBuilder private func notes(_ all: [TimeCapsule]) -> some View {
        let waiting = all.filter { $0.revealDay > model.today || $0.openedAt != nil }.sorted { $0.revealDay < $1.revealDay }
        if !waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Notes to my future self")
                ForEach(waiting) { capsule in
                    Button { model.sheet = .capsule(capsule.id) } label: {
                        HStack {
                            Image(systemName: capsule.openedAt == nil ? "envelope" : "envelope.open").foregroundStyle(Palette.action).frame(width: 28).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(capsule.title)
                                Text(capsule.openedAt == nil ? "Opens \(Phrase.fullDate(capsule.revealDay))" : "Opened").font(.subheadline).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 56).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("capsule")
                    Divider()
                }
            }
        }
    }

    @ViewBuilder private func challenges(_ all: [Challenge]) -> some View {
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Challenges")
                ForEach(all.sorted { $0.lastDay > $1.lastDay }) { challenge in
                    Button { model.sheet = .challenge(challenge.id) } label: {
                        HStack {
                            Image(systemName: "flag").foregroundStyle(Palette.action).frame(width: 28).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: challenge.title)
                                Text(Phrase.range(DayRange(challenge.firstDay, challenge.lastDay))).font(.subheadline).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 56).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("challengeRow")
                    Divider()
                }
            }
        }
    }
}

/// One entry in the journal. Photos lead; words alone are set large enough to stand on their own.
private struct MemoryEntry: View {
    var memory: Memory
    var asset: MediaAsset?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset {
                Color.clear.aspectRatio(asset.width > asset.height ? 4 / 3 : 4 / 5, contentMode: .fit)
                    .overlay { StoredPhoto(asset: asset, maxPixels: 1200) }
                    .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
                Text(memory.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if !memory.note.isEmpty { Text(memory.note).foregroundStyle(Palette.secondary).lineLimit(3) }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(memory.title).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    if !memory.note.isEmpty { Text(memory.note).font(.title3).foregroundStyle(Palette.secondary).lineLimit(5) }
                }
                .padding(24).padding(.bottom, 54).frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) { ContourStrip(seed: memory.id.seed).frame(height: 88) }
                .background(Palette.surface).clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
            }
            Text(Phrase.mediumDate(memory.day)).font(.subheadline).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(asset == nil ? "" : "Has a photo")
    }
}

extension UUID {
    /// A stable number for drawing. `hashValue` changes on every launch.
    var seed: UInt64 { withUnsafeBytes(of: uuid) { $0.prefix(8).reduce(0) { $0 << 8 | UInt64($1) } } }
}

/// Three quiet contour lines, borrowed from the horizon.
struct ContourStrip: View {
    var seed: UInt64
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let geometry = HorizonGeometry(size: size, lines: 3, progress: 0, seed: seed)
            let ink: HorizonInk = scheme == .dark ? .night : .day
            for index in 0..<3 { context.stroke(Path(geometry.line(index)), with: .color(Color(uiColor: ink.line(index, of: 3))), lineWidth: 2) }
        }
        .accessibilityHidden(true)
    }
}

private struct RecapOffer: View {
    @Environment(AppModel.self) private var model
    var recap: Recap
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HorizonView(moments: recap.areas.count, progress: 0.7, seed: UInt64(truncatingIfNeeded: recap.range.first.number)).frame(height: 190).padding(.horizontal, -Metrics.margin)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) { Text("Last week is ready").font(.title2.bold()).fixedSize(horizontal: false, vertical: true); Text(recap.title).foregroundStyle(Palette.secondary) }
                AdaptiveRow(spacing: 10) {
                    Button("Look back") { model.sheet = .recap(.week, recap.range) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("openRecap")
                    Button("Not now") { model.markRecapSeen(recap.range) }.buttonStyle(QuietButtonStyle(fills: false))
                }
            }
            .padding(.top, 8)
        }
    }
}

private struct DueNote: View {
    @Environment(AppModel.self) private var model
    var capsule: TimeCapsule
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("A note from you").font(.title3.weight(.semibold))
                Text("Written \(Phrase.fullDate(LocalDay(capsule.createdAt, in: model.clock.timeZone())))").foregroundStyle(Palette.secondary)
            }
            Button("Open it") { model.openCapsule(capsule.id); model.sheet = .capsule(capsule.id) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("openCapsule")
        }
        .surface()
    }
}

struct MemoryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: UUID
    @State private var confirms = false

    var body: some View {
        if let memory = model.workspace.memories[id: id] {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let asset = model.workspace.assets[id: memory.assetID] {
                        Color.clear.aspectRatio(CGFloat(asset.width) / CGFloat(max(1, asset.height)), contentMode: .fit)
                            .overlay { StoredPhoto(asset: asset, maxPixels: 2048) }.clipped().padding(.horizontal, -Metrics.margin)
                    }
                    Text(memory.title).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if !memory.note.isEmpty { Text(memory.note).font(.title3).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Phrase.fullDate(memory.day))
                        if let goal = model.workspace.goals[id: memory.goalID] { AreaLabel(area: goal.area, title: goal.title) }
                        if let session = model.workspace.sessions[id: memory.sessionID] { Text("From “\(session.activity.title)”") }
                    }
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                }
                .padding(Metrics.margin)
            }
            .pageBackground().navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Edit") { model.sheet = .memory(id, sessionID: nil) }.accessibilityIdentifier("editMemory")
                    Button("Delete", systemImage: "trash") { confirms = true }.accessibilityIdentifier("deleteMemory")
                }
            }
            .alert("Delete this memory?", isPresented: $confirms) {
                Button("Delete", role: .destructive) { dismiss(); Task { await model.deleteMemory(id) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text(memory.assetID == nil ? "Its words are removed from this phone. This can’t be undone." : "Its words and Afterlife’s copy of the photo are removed. The original in Photos stays.") }
        } else {
            EmptyNote(title: "This memory was deleted", message: "Go back to see the others.").padding(Metrics.margin).frame(maxHeight: .infinity, alignment: .top).pageBackground()
        }
    }
}

/// Every week, month and year with something in it.
struct LookBackView: View {
    @Environment(AppModel.self) private var model
    @State private var span = RecapSpan.week

    var body: some View {
        let ws = model.workspace
        let items = Self.periods(ws, span: span, weekStart: model.weekStart)
        List {
            Picker("Show", selection: $span) { Text("Weeks").tag(RecapSpan.week); Text("Months").tag(RecapSpan.month); Text("Years").tag(RecapSpan.year) }
                .pickerStyle(.segmented).journalRow(vertical: 12)
            ForEach(items, id: \.range) { item in
                Button { model.sheet = .recap(span, item.range) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HorizonView(moments: item.moments, progress: 0.5, seed: UInt64(truncatingIfNeeded: item.range.first.number)).frame(height: span == .week ? 110 : 150).padding(.horizontal, -Metrics.margin)
                        AdaptiveRow(alignment: .firstTextBaseline) {
                            Text(title(item.range)).font(.headline)
                            Spacer(minLength: 0)
                            Text(item.moments > 0 ? Phrase.moments(item.moments) : String(localized: "Memories only")).font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        .padding(.vertical, 12)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("period").journalRow(vertical: 7)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .pageBackground().navigationTitle("Look back").navigationBarTitleDisplayMode(.inline)
    }

    private func title(_ range: DayRange) -> String {
        switch span { case .week: Phrase.range(range); case .month: Phrase.monthName(range.first); case .year: String(range.first.components.year) }
    }

    struct Period: Equatable { var range: DayRange; var moments: Int }

    static func periods(_ ws: Workspace, span: RecapSpan, weekStart: Weekday) -> [Period] {
        var counts: [DayRange: Int] = [:]
        for session in ws.sessions where session.isMoment { counts[span.range(containing: session.day, weekStart: weekStart), default: 0] += 1 }
        for memory in ws.memories { counts[span.range(containing: memory.day, weekStart: weekStart), default: 0] += 0 }
        return counts.map { Period(range: $0.key, moments: $0.value) }.sorted { $0.range.first > $1.range.first }
    }
}
