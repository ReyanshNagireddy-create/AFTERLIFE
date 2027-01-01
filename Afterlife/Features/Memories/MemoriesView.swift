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

/// Four ways to look back at the same records.
struct MemoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space
    @State private var importsInvitation = false

    var body: some View {
        @Bindable var model = model
        let isNight = model.memoriesPlace == .sky
        NavigationStack(path: $model.memoryPath) {
            ZStack {
                switch model.memoriesPlace {
                case .sky: ConstellationView(space: space).environment(\.isOnSky, true).environment(\.colorScheme, .dark).transition(.opacity)
                case .timeline: MemoryTimeline(space: space).transition(.opacity)
                case .photos: PhotoWall(space: space).transition(.opacity)
                case .recaps: LookBackView().transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Motion.settle, value: model.memoriesPlace)
            .safeAreaInset(edge: .top, spacing: 0) {
                PlacePicker(place: $model.memoriesPlace).padding(.horizontal, Metrics.margin).padding(.bottom, 8)
                    .environment(\.isOnSky, isNight).transformEnvironment(\.colorScheme) { if isNight { $0 = .dark } }
            }
            .overlay { if isNight { BarShade() } }
            .background { if isNight { Color(uiColor: UIColor(hex: 0x070B14)).ignoresSafeArea() } else { PageBackdrop() } }
            .background { NightTabBar(isNight: model.showsNight).frame(width: 0, height: 0) }
            .navigationTitle("Memories").navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(isNight ? .dark : nil, for: .navigationBar)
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
            .navigationDestination(for: UUID.self) { MemoryPage(id: $0).zoomDestination($0, in: space) }
            .fileImporter(isPresented: $importsInvitation, allowedContentTypes: [.afterlifeChallenge, .json]) { if case .success(let url) = $0 { model.open(url) } }
        }
    }
}

/// One capsule whose light slides to the chosen view.
private struct PlacePicker: View {
    @Binding var place: MemoriesPlace
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isOnSky) private var isOnSky
    @Namespace private var mark

    var body: some View {
        if typeSize.isAccessibilitySize {
            Picker("Show", selection: $place) { ForEach(MemoriesPlace.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu).accessibilityIdentifier("place.menu")
        } else {
            HStack(spacing: 0) {
                ForEach(MemoriesPlace.allCases) { item in
                    let isOn = item == place
                    Button { withAnimation(reduceMotion ? nil : Motion.quick) { place = item } } label: {
                        Text(item.title).font(.subheadline.weight(isOn ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(isOn ? Palette.onPrimary : Palette.ink).frame(maxWidth: .infinity, minHeight: 38)
                            .background { if isOn { Capsule().fill(Palette.primary).matchedGeometryEffect(id: "mark", in: mark) } }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("place.\(item.rawValue)")
                }
            }
            .padding(4).modifier(PickerGround(isOnSky: isOnSky)).sensoryFeedback(Touch.choose, trigger: place)
        }
    }
}

private struct PickerGround: ViewModifier {
    var isOnSky: Bool
    func body(content: Content) -> some View { if isOnSky { content.glass(in: .capsule) } else { content.background(Palette.control, in: .capsule) } }
}

/// Everything kept, newest first, with room for notes and challenges underneath.
private struct MemoryTimeline: View {
    @Environment(AppModel.self) private var model
    var space: Namespace.ID

    var body: some View {
        let ws = model.workspace
        let memories = ws.memories.sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }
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
                        Text(Phrase.monthName(memory.day)).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    }
                    Button { model.memoryPath.append(memory.id) } label: { MemoryEntry(memory: memory, asset: ws.assets[id: memory.assetID]) }
                        .buttonStyle(.plain).zoomSource(memory.id, in: space).accessibilityIdentifier("memory")
                }
                .journalRow()
            }
            if ws.capsules.contains(where: { $0.revealDay > model.today || $0.openedAt != nil }) { notes(ws.capsules).journalRow() }
            if !ws.challenges.isEmpty { challenges(ws.challenges).journalRow() }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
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

/// One entry in the journal. Photos keep their own shape. Words alone get the sky of the hour they were written.
private struct MemoryEntry: View {
    @Environment(AppModel.self) private var model
    var memory: Memory
    var asset: MediaAsset?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset {
                Color.clear.aspectRatio(asset.shape(tallest: 0.62), contentMode: .fit)
                    .overlay { StoredPhoto(asset: asset, maxPixels: 1200) }
                    .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
                Text(memory.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if !memory.note.isEmpty { Text(memory.note).foregroundStyle(Palette.secondary).lineLimit(3) }
            } else { WrittenCard(memory: memory) }
            Text(Phrase.mediumDate(memory.day)).font(.subheadline).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(asset == nil ? "" : "Has a photo")
    }
}

/// Words set over the landscape, dark enough to read at any hour.
struct WrittenCard: View {
    @Environment(AppModel.self) private var model
    var memory: Memory
    var isWhole = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(memory.title).font(isWhole ? .largeTitle.weight(.semibold) : .title.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(isWhole ? .isHeader : [])
            if !memory.note.isEmpty { Text(memory.note).font(.title3).lineSpacing(3).foregroundStyle(Palette.ink.opacity(0.88)).lineLimit(isWhole ? nil : 5).fixedSize(horizontal: false, vertical: true) }
        }
        .foregroundStyle(Palette.ink).shadow(color: Palette.canvas.opacity(0.7), radius: 10)
        .padding(24).padding(.top, 74).frame(maxWidth: .infinity, minHeight: 230, alignment: .bottomLeading)
        .background {
            // One fixed size, so every card shares the same few pictures however long its words are.
            ZStack {
                SkyStill(phase: .at(memory.createdAt, in: model.clock.timeZone()), waterline: 0.34).frame(height: isWhole ? 640 : 460)
                LinearGradient(colors: [Palette.canvas.opacity(0.05), Palette.canvas.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(.rect(cornerRadius: isWhole ? 0 : Metrics.corner, style: .continuous)).environment(\.colorScheme, .dark)
    }
}

extension MediaAsset {
    /// The photo's own shape, unless it's so tall or wide that it would push everything else away.
    func shape(tallest: CGFloat = 0.5, widest: CGFloat = 2.4) -> CGFloat { min(widest, max(tallest, CGFloat(max(1, width)) / CGFloat(max(1, height)))) }
}

// MARK: - Photos

/// Two columns that keep every photo's own shape.
private struct PhotoWall: View {
    @Environment(AppModel.self) private var model
    var space: Namespace.ID

    var body: some View {
        let ws = model.workspace
        let withPhotos = ws.memories.filter { $0.assetID != nil }.sorted { ($0.day, $0.createdAt) > ($1.day, $1.createdAt) }
        ScrollView {
            if withPhotos.isEmpty {
                EmptyNote(title: "No photos yet", message: "Add one to a memory and it shows up here in its own shape.") {
                    Button("Add a memory") { model.sheet = .memory(nil, sessionID: nil) }.buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
                }
                .padding(Metrics.margin)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Self.columns(withPhotos, ws).enumerated().map { $0 }, id: \.offset) { _, column in
                        LazyVStack(spacing: 8) {
                            ForEach(column) { memory in
                                if let asset = ws.assets[id: memory.assetID] {
                                    Button { model.memoryPath.append(memory.id) } label: {
                                        Color.clear.aspectRatio(asset.shape(), contentMode: .fit).overlay { StoredPhoto(asset: asset, maxPixels: 700) }.clipShape(.rect(cornerRadius: 16, style: .continuous))
                                    }
                                    .buttonStyle(.plain).zoomSource(memory.id, in: space).accessibilityLabel(memory.title).accessibilityValue(Phrase.fullDate(memory.day)).accessibilityIdentifier("photo")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }

    /// Each photo goes to whichever column is shorter.
    private static func columns(_ memories: [Memory], _ ws: Workspace) -> [[Memory]] {
        var columns: [[Memory]] = [[], []], heights = [0.0, 0.0]
        for memory in memories {
            guard let asset = ws.assets[id: memory.assetID] else { continue }
            let shorter = heights[1] < heights[0] ? 1 : 0
            columns[shorter].append(memory)
            heights[shorter] += 1 / asset.shape()
        }
        return columns
    }
}

private struct RecapOffer: View {
    @Environment(AppModel.self) private var model
    var recap: Recap
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) { Text("Last week is ready").font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true); Text(recap.title).foregroundStyle(Palette.ink.opacity(0.8)) }
            AdaptiveRow(spacing: 10) {
                Button("Look back") { model.sheet = .recap(.week, recap.range) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("openRecap")
                Button("Not now") { model.markRecapSeen(recap.range) }.buttonStyle(QuietButtonStyle(fills: false))
            }
        }
        .padding(20).padding(.top, 170).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SpreadSky(spread: ConstellationEngine.spread(model.workspace, over: recap.range), phase: .twilight, waterline: 0.46)
                .overlay { LinearGradient(colors: [.clear, Palette.canvas.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
        }
        .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).foregroundStyle(Palette.ink)
        .environment(\.colorScheme, .dark).environment(\.isOnSky, true)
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
                        Text(memory.title).font(.largeTitle.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        if !memory.note.isEmpty { Text(memory.note).font(.title3).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                    } else { WrittenCard(memory: memory, isWhole: true).padding(.horizontal, -Metrics.margin).padding(.top, -Metrics.margin) }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Phrase.fullDate(memory.day))
                        if let goal = model.workspace.goals[id: memory.goalID] { AreaLabel(area: goal.area, title: goal.title) }
                        if let session = model.workspace.sessions[id: memory.sessionID] {
                            HStack(spacing: 8) { StarMark(category: session.activity.area.category); Text("From “\(session.activity.title)”") }
                        }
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
            if items.isEmpty { EmptyNote(title: "Nothing to look back on yet", message: "Once you finish an activity or keep a memory, its week shows up here.").journalRow() }
            ForEach(items, id: \.range) { item in
                Button { model.sheet = .recap(span, item.range) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        // Neighbors take turns through the evening, so a long list doesn't look like one picture repeated.
                        SpreadSky(spread: ConstellationEngine.spread(ws, over: item.range), phase: [.twilight, .midnight, .dawn][abs(item.range.first.number / 7) % 3], waterline: 0.24)
                            .frame(height: span == .week ? 150 : 210)
                        AdaptiveRow(alignment: .firstTextBaseline) {
                            Text(title(item.range)).font(.headline)
                            Spacer(minLength: 0)
                            Text(item.moments > 0 ? Phrase.moments(item.moments) : String(localized: "Memories only")).font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 15)
                    }
                    .background(Palette.surface).clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("period").journalRow(vertical: 7)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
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
