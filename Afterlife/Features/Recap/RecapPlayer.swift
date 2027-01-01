import AVKit
import SwiftUI

/// A week, month or year, one page at a time. Evening turns to night and then to morning as the pages turn.
struct RecapPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    var span: RecapSpan
    var range: DayRange

    @State private var page = 0
    @State private var isPlaying = true
    @State private var showsList = false
    @State private var shares = false
    @State private var choosesHighlight = false
    @State private var drawn = 0.0
    @State private var lean = 1.0
    @FocusState private var isWriting: Bool

    private static let secondsPerPage = 6.0

    var body: some View {
        NavigationStack {
            if let recap = RecapEngine.make(model.workspace, span: span, range: range) {
                Group {
                    if showsList { summary(recap) } else { player(recap) }
                }
                .background { stage(recap) }
                .navigationTitle(recap.title).navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("closeRecap") }
                    ToolbarItem(placement: .primaryAction) {
                        Menu("Options", systemImage: "ellipsis") {
                            Button("Share", systemImage: "square.and.arrow.up") { isPlaying = false; shares = true }.accessibilityIdentifier("shareRecap")
                            Button(showsList ? "Show as pages" : "Show as a list", systemImage: showsList ? "rectangle.portrait" : "list.bullet") { showsList.toggle(); isPlaying = false }
                            if span == .week { Button("Choose the highlight", systemImage: "star") { isPlaying = false; choosesHighlight = true } }
                        }
                        .accessibilityIdentifier("recapOptions")
                    }
                }
                .sheet(isPresented: $shares) { ShareRecapView(recap: recap).foregroundStyle(Palette.ink).environment(\.isOnSky, false) }
                .sheet(isPresented: $choosesHighlight) { HighlightPicker(range: range).foregroundStyle(Palette.ink).environment(\.isOnSky, false) }
            } else {
                EmptyNote(title: "Nothing recorded here", message: "Once you log or save something from these days, there’s something to look back on.")
                    .padding(Metrics.margin).frame(maxHeight: .infinity, alignment: .top).pageBackground().toolbar { CloseButton(title: "Close") }
            }
        }
        .foregroundStyle(Palette.ink).environment(\.isOnSky, true).preferredColorScheme(.dark)
        .onAppear {
            if span == .week { model.markRecapSeen(range) }
            isPlaying = !reduceMotion && !voiceOver
            if reduceMotion { drawn = 1 } else { withAnimation(.easeOut(duration: 3)) { drawn = 1 } }
        }
    }

    /// The landscape behind every page, with this stretch of time as stars above it.
    private func stage(_ recap: Recap) -> some View {
        let index = min(page, recap.pages.count - 1), hasPhoto = photo(recap.pages[index]) != nil && !showsList
        // A list, or the keyboard, moves words up over the bright sky.
        let isDeep = showsList || isWriting
        return ZStack {
            // Low enough that the moon clears the progress bar. On it, it looks like a slider's handle.
            SkyView(waterline: 0.40, isVisible: !shares, phase: index == 0 ? .twilight : index == recap.pages.count - 1 ? .dawn : .midnight)
            SpreadStars(spread: ConstellationEngine.spread(model.workspace, over: range), depth: 0.52, drawn: drawn).padding(.top, 96).opacity(hasPhoto ? 0 : isDeep ? 0.5 : 1)
            LinearGradient(stops: [.init(color: Palette.canvas.opacity(0.35), location: 0), .init(color: Palette.canvas.opacity(isDeep ? 0.7 : 0), location: 0.2), .init(color: Palette.canvas.opacity(isDeep ? 0.8 : 0), location: 0.44), .init(color: Palette.canvas.opacity(0.78), location: 0.64), .init(color: Palette.canvas.opacity(0.92), location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .animation(Motion.environment, value: hasPhoto).animation(Motion.settle, value: isWriting).ignoresSafeArea()
    }

    private func photo(_ current: RecapPage) -> MediaAsset? {
        if case .highlight(_, _, _, let assetID?) = current { return model.workspace.assets[id: assetID] }
        return nil
    }

    // MARK: Pages

    private func player(_ recap: Recap) -> some View {
        let index = min(page, recap.pages.count - 1)
        let current = recap.pages[index]
        return VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(recap.pages.indices, id: \.self) { item in
                    Capsule().fill(.white.opacity(item <= index ? 0.95 : 0.28)).frame(height: 3)
                }
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8)
            .accessibilityElement(children: .ignore).accessibilityLabel("Page \(index + 1) of \(recap.pages.count)").accessibilityIdentifier("recapProgress")

            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let asset = photo(current) {
                            // The whole photo in its own shape, moving very slowly closer.
                            Color.clear.aspectRatio(asset.shape(tallest: 0.7), contentMode: .fit).overlay { StoredPhoto(asset: asset, maxPixels: 1400).scaleEffect(lean) }
                                .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).padding(.horizontal, Metrics.margin).padding(.top, 20)
                                .frame(maxWidth: .infinity, maxHeight: max(180, space.size.height * 0.62))
                                .onAppear { lean = 1; if !reduceMotion { withAnimation(.linear(duration: 9)) { lean = 1.07 } } }
                        }
                        Spacer(minLength: photo(current) == nil ? max(140, space.size.height * 0.46) : 0)
                        content(current).padding(.horizontal, Metrics.margin).padding(.bottom, 16)
                    }
                    .frame(minHeight: space.size.height, alignment: .bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .id(current.id)
            .transition(.opacity)
            controls(recap, index: index)
        }
        .animation(Motion.settle, value: index)
        .task(id: "\(index)-\(isPlaying)-\(isWriting)-\(choosesHighlight)-\(shares)") {
            guard isPlaying, !isWriting, !choosesHighlight, !shares, index < recap.pages.count - 1 else { return }
            try? await Task.sleep(for: .seconds(Self.secondsPerPage))
            if !Task.isCancelled { page = index + 1 }
        }
        .sensoryFeedback(.selection, trigger: index)
    }

    @ViewBuilder private func content(_ current: RecapPage) -> some View {
        let words = current.words
        VStack(alignment: .leading, spacing: 10) {
            if case .intention(let text) = current {
                Text("What would you like to make room for next week?").font(.title.weight(.semibold))
                IntentionField(start: range.first, text: text, isWriting: $isWriting)
                Button("Plan the first step") { dismiss(); model.tab = .today; Task { try? await Task.sleep(for: .milliseconds(400)); model.sheet = .planItem(nil) } }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("planFromRecap")
            } else {
                Text(words.headline).font(words.headline.count > 40 ? .title.weight(.semibold) : .system(size: 44, weight: .semibold)).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityIdentifier("recapHeadline")
                if !words.detail.isEmpty { Text(words.detail).font(.title3).foregroundStyle(Palette.ink.opacity(0.82)).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controls(_ recap: Recap, index: Int) -> some View {
        let isLast = index == recap.pages.count - 1
        return HStack(spacing: 10) {
            Button("Back", systemImage: "chevron.left") { page = max(0, index - 1); isPlaying = false }.disabled(index == 0).opacity(index == 0 ? 0.4 : 1).accessibilityIdentifier("recapBack")
            if recap.pages.count > 1 {
                if isLast { Button("Replay", systemImage: "arrow.counterclockwise") { page = 0; isPlaying = !reduceMotion && !voiceOver }.accessibilityIdentifier("recapReplay") }
                else { Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }.accessibilityIdentifier("recapPause") }
            }
            Button(isLast ? "Finish" : "Next", systemImage: isLast ? "checkmark" : "chevron.right") {
                // Turning a page by hand takes over from playback, so a page never changes under a finger.
                if isLast { dismiss() } else { page = index + 1; isPlaying = false }
            }
            .accessibilityIdentifier("recapNext")
        }
        .labelStyle(.iconOnly).font(.title3.weight(.semibold)).buttonStyle(QuietButtonStyle())
        .padding(.horizontal, Metrics.margin).padding(.vertical, 12)
    }

    // MARK: List

    private func summary(_ recap: Recap) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(recap.pages, id: \.id) { item in
                    if !item.words.headline.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.words.headline).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            if !item.words.detail.isEmpty { Text(item.words.detail).foregroundStyle(Palette.ink.opacity(0.8)).fixedSize(horizontal: false, vertical: true) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(Metrics.margin)
        }
    }
}

private struct IntentionField: View {
    @Environment(AppModel.self) private var model
    var start: LocalDay
    @State var text: String
    var isWriting: FocusState<Bool>.Binding

    var body: some View {
        TextField("One small thing", text: $text, prompt: Text("One small thing"), axis: .vertical).roomyPrompt()
            .lineLimit(1...4).font(.title3).focused(isWriting).submitLabel(.done)
            .padding(16).glass(in: .rect(cornerRadius: Metrics.smallCorner, style: .continuous))
            .onChange(of: text) { old, new in
                // Return finishes instead of adding a line.
                if new.last == "\n" { text = old; isWriting.wrappedValue = false }
            }
            .onChange(of: isWriting.wrappedValue) { _, writing in if !writing { save() } }
            .onDisappear(perform: save)
            .accessibilityIdentifier("intention")
    }

    private func save() {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard clean != model.workspace.weekNotes.first(where: { $0.weekStart == start })?.intention ?? "" else { return }
        model.updateWeekNote(start) { $0.intention = clean }
    }
}

/// The person decides what mattered. The app only suggests a starting point.
private struct HighlightPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var range: DayRange
    @State private var text = ""

    var body: some View {
        let note = model.workspace.weekNotes.first { $0.weekStart == range.first }
        let memories = model.workspace.memories.filter { range.contains($0.day) }.sorted { $0.day < $1.day }
        NavigationStack {
            JournalList {
                if !memories.isEmpty {
                    Section("From your memories") {
                        ForEach(memories) { memory in
                            Button { choose { $0.highlightMemoryID = memory.id; $0.highlightText = "" } } label: {
                                HStack { Text(memory.title); Spacer(); if note?.highlightMemoryID == memory.id { Image(systemName: "checkmark").foregroundStyle(Palette.action) } }.contentShape(.rect)
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(note?.highlightMemoryID == memory.id ? .isSelected : [])
                        }
                    }
                }
                Section("Or in your own words") {
                    TextField("What stood out?", text: $text, axis: .vertical).lineLimit(2...5)
                    Button("Use this") { choose { $0.highlightText = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)); $0.highlightMemoryID = nil } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .journalList().navigationTitle("Choose the highlight").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear { text = note?.highlightText ?? "" }
    }

    private func choose(_ change: (inout WeekNote) -> Void) { model.updateWeekNote(range.first, change); dismiss() }
}

/// Shows exactly the file that would be shared. Nothing personal is in it until it's switched on.
struct ShareRecapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    var recap: Recap

    private enum Format: Hashable { case image, video }
    private enum Film: Equatable { case none, making(Double), ready(URL), failed(String) }

    @State private var format = Format.image
    @State private var options = ShareOptions()
    @State private var poster: UIImage?
    @State private var film = Film.none
    @State private var work: Task<Void, Never>?
    @State private var player: AVPlayer?
    @State private var outgoing: OutgoingFile?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Format", selection: $format) { Text("Image").tag(Format.image); Text("Video").tag(Format.video) }.pickerStyle(.segmented).accessibilityIdentifier("shareFormat")
                    preview
                    VStack(spacing: 4) {
                        Toggle("Include my own words", isOn: $options.ownWords).accessibilityIdentifier("shareWords")
                        Toggle("Include photos", isOn: $options.photos).accessibilityIdentifier("sharePhotos")
                        Toggle("Stay in the night", isOn: $options.isDark)
                        Text("The preview is exactly what you’ll share. Your words and photos stay out unless you add them.").font(.subheadline).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    }
                    .surface()
                }
                .padding(Metrics.margin)
            }
            .pageBackground().navigationTitle("Share").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelShare") } }
            .safeAreaInset(edge: .bottom) { actions.padding(Metrics.margin).background(Palette.canvas) }
        }
        .onAppear { options.isDark = scheme == .dark }
        .task(id: options) { await drawPoster() }
        .onChange(of: options) { stop() }
        .onChange(of: format) { player?.pause() }
        .sheet(item: $outgoing, onDismiss: { if case .none = film { ExportFolder.clear() } }) { file in ActivitySheet(url: file.url) { outgoing = nil } }
        .onDisappear { stop() }
    }

    @ViewBuilder private var preview: some View {
        switch format {
        case .image:
            if let poster {
                Image(uiImage: poster).resizable().scaledToFit().clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).strokeBorder(Palette.hairline) }
                    .frame(maxHeight: 440).accessibilityLabel("Preview of the image").accessibilityValue(spoken).accessibilityIdentifier("sharePreview")
            } else { ProgressView().frame(height: 440) }
        case .video:
            ZStack {
                RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).fill(Palette.surface)
                switch film {
                case .none: Text("A silent video, about \(Int(RecapFilm.duration(pages: scenePages).rounded())) seconds long.").multilineTextAlignment(.center).foregroundStyle(Palette.secondary).padding(24)
                case .making(let value):
                    VStack(spacing: 14) { ProgressView(value: value).tint(Palette.action).accessibilityIdentifier("videoProgress"); Text("Making your video").foregroundStyle(Palette.secondary) }.padding(32)
                case .ready: if let player { VideoPlayer(player: player).clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous)).accessibilityLabel("Preview of the video").accessibilityIdentifier("videoPreview") }
                case .failed(let text): Text(text).multilineTextAlignment(.center).padding(24)
                }
            }
            .overlay { RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous).strokeBorder(Palette.hairline) }
            .aspectRatio(9 / 16, contentMode: .fit).frame(maxHeight: 440)
        }
    }

    private var scenePages: Int { recap.pages.compactMap { $0.words(options) }.count }
    private var spoken: String { recap.pages.compactMap { $0.words(options) }.map { "\($0.headline). \($0.detail)" }.joined(separator: " ") }

    @ViewBuilder private var actions: some View {
        switch (format, film) {
        case (.image, _): Button("Share image") { shareImage() }.buttonStyle(PrimaryButtonStyle()).disabled(poster == nil).accessibilityIdentifier("shareImage")
        case (.video, .making): Button("Stop") { stop() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("stopVideo")
        case (.video, .ready(let url)): Button("Share video") { player?.pause(); outgoing = OutgoingFile(url: url) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("shareVideo")
        case (.video, .failed): Button("Try again") { makeFilm() }.buttonStyle(PrimaryButtonStyle())
        case (.video, .none): Button("Make video") { makeFilm() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("makeVideo")
        }
    }

    private func scene() async -> RecapScene {
        var photos: [UUID: UIImage] = [:]
        if options.photos {
            for page in recap.pages {
                guard case .highlight(_, _, _, let id?) = page, let asset = model.workspace.assets[id: id] else { continue }
                photos[id] = await model.media.image(named: asset.fileName, maxPixels: 1400)
            }
        }
        return RecapScene(recap: recap, options: options, photos: photos, spread: ConstellationEngine.spread(model.workspace, over: recap.range), renderer: await SkyRenderer.load())
    }

    private func drawPoster() async {
        let scene = await scene()
        let image = await Task.detached { RecapRenderer.poster(scene) }.value
        if !Task.isCancelled { poster = image }
    }

    private func shareImage() {
        guard let data = poster?.pngData() else { return }
        do {
            let url = try ExportFolder.file(named: "Afterlife \(recap.title).png".replacing("/", with: "-"))
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            outgoing = OutgoingFile(url: url)
        } catch { model.problem = .init(title: String(localized: "The image wasn’t saved"), message: String(localized: "Free up some space and try again.")) }
    }

    private func makeFilm() {
        stop()
        film = .making(0)
        work = Task {
            let scene = await scene()
            do {
                let url = try ExportFolder.file(named: "Afterlife \(recap.title).mp4".replacing("/", with: "-"))
                let free = MediaStore.deviceFreeSpace(URL.temporaryDirectory)
                try await RecapFilm.render(scene, to: url, freeSpace: free) { value in
                    Task { @MainActor in if case .making = film { film = .making(value) } }
                }
                guard !Task.isCancelled else { return }
                player = AVPlayer(url: url)
                film = .ready(url)
                if !UIAccessibility.isReduceMotionEnabled { player?.play() }
            } catch is CancellationError {
                // `stop` already put the screen back.
            } catch { film = .failed(Self.explain(error)) }
        }
    }

    private func stop() {
        work?.cancel()
        work = nil
        player?.pause()
        player = nil
        film = .none
        ExportFolder.clear()
    }

    private static func explain(_ error: Error) -> String {
        switch error as? RecapFilm.Failure {
        case .lowSpace: String(localized: "There isn’t enough free space for a video. An image still works.")
        case .lowMemory: String(localized: "Your phone is low on memory. Close another app and try again, or share an image.")
        default: String(localized: "The video didn’t finish. Nothing was shared.")
        }
    }
}

struct OutgoingFile: Identifiable { let id = UUID(); var url: URL }

/// The system share sheet. Reports back so temporary files can be removed.
struct ActivitySheet: UIViewControllerRepresentable {
    var url: URL
    var done: () -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in done() }
        return sheet
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
