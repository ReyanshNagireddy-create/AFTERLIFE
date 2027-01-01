import SwiftUI

/// Every finished activity as a star, one patch of sky for each week. Drag, pinch and tap.
struct ConstellationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var textSize
    var space: Namespace.ID

    @State private var filter = StarFilter()
    @State private var camera: StarCamera?
    @State private var selected: UUID?
    @State private var keepsList = false
    @State private var showsList = false
    @State private var showsFinder = false
    @State private var drag: StarCamera?
    @State private var pinch: StarCamera?
    /// What is on the screen right now, even in the middle of a glide.
    @State private var seen = Seen()

    var body: some View {
        let sky = ConstellationEngine.make(model.workspace, filter: filter), thisWeek = ConstellationEngine.weekNumber(model.today, startingOn: model.weekStart)
        let home = StarCamera.home(sky.weeks, thisWeek: thisWeek, startingOn: model.weekStart), listed = showsList || voiceOver
        ZStack {
            if sky.stars.isEmpty && filter.isEmpty { EmptySky() }
            else {
                // Once opened, the list stays here unseen. Removing it makes the tab bar flash white.
                if listed || keepsList {
                    StarList(stars: sky.stars, isFiltered: !filter.isEmpty) { selected = $0 }.opacity(listed ? 1 : 0).allowsHitTesting(listed).accessibilityHidden(!listed)
                        .transition(.opacity).onAppear { keepsList = true }
                }
            }
            if !listed && !(sky.stars.isEmpty && filter.isEmpty) {
                map(sky, thisWeek: thisWeek, home: home).transition(.opacity)
                // Speaks for the map from inside the safe area, so the controls around it stay reachable.
                Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Constellation").accessibilityValue(Phrase.moments(sky.stars.count)).accessibilityIdentifier("constellation")
            }
        }
        .animation(Motion.settle, value: showsList)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !(sky.stars.isEmpty && filter.isEmpty) {
                VStack(alignment: .leading, spacing: 10) {
                    if let star = sky.stars.first(where: { $0.id == selected }) {
                        StarCard(star: star, space: space) { withAnimation(reduceMotion ? nil : Motion.settle) { selected = nil } }
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    controls(sky, thisWeek: thisWeek, home: home)
                }
                .padding(.horizontal, 14).padding(.bottom, 10)
            }
        }
        .animation(reduceMotion ? nil : Motion.settle, value: selected)
        .sensoryFeedback(Touch.choose, trigger: selected) { _, now in now != nil }
        .sheet(isPresented: $showsFinder) { StarFinder(filter: $filter, count: sky.stars.count).environment(\.isOnSky, false).foregroundStyle(Palette.ink) }
        .onChange(of: filter) { selected = nil; if let last = sky.weeks.last, !filter.isEmpty { camera = StarCamera.week(ConstellationEngine.weekNumber(last.range.first, startingOn: model.weekStart), in: seen.size) } }
        .task {
            guard let newest = model.newestStar else { return }
            model.newestStar = nil
            // The sky first, then the card. Together, the sky would grow out of the card's animation.
            try? await Task.sleep(for: .seconds(0.45))
            selected = newest
        }
    }

    // MARK: The map

    private func map(_ sky: Constellation, thisWeek: Int, home: Int) -> some View {
        GeometryReader { page in fullMap(sky, thisWeek: thisWeek, home: home, header: page.safeAreaInsets.top).ignoresSafeArea() }
    }

    /// `header` is how far down the title and the picker reach.
    private func fullMap(_ sky: Constellation, thisWeek: Int, home: Int, header: CGFloat) -> some View {
        GeometryReader { frame in
            let size = frame.size, now = camera ?? .week(home, in: size)
            let firstWeek = sky.weeks.first.map { ConstellationEngine.weekNumber($0.range.first, startingOn: model.weekStart) } ?? home
            let weeks = min(firstWeek, home)...max(home, firstWeek)
            StarMap(sky: sky, camera: now, thisWeek: thisWeek, home: home, header: header, selected: selected, seen: seen)
                .contentShape(.rect)
                .onTapGesture { point in
                    let hit = seen.camera.star(at: point, from: sky.stars, in: size)
                    if hit == nil, seen.camera.level == .months { move(to: seen.camera.zoomed(to: 1, around: point, in: size).kept(inside: weeks)) }
                    selected = hit?.id == selected ? nil : hit?.id
                    // Makes room for the card, so it never covers the star it's about.
                    if let hit, selected != nil {
                        let place = seen.camera.screen(hit.place, depth: hit.depth, in: size), limit = size.height * 0.46
                        if place.y > limit { move(to: seen.camera.panned(by: CGSize(width: 0, height: size.height * 0.36 - place.y))) }
                    }
                }
                .gesture(DragGesture(minimumDistance: 6).onChanged { value in
                    guard pinch == nil else { return }
                    let start = drag ?? seen.camera
                    drag = start
                    place(start.panned(by: value.translation).kept(inside: weeks))
                }.onEnded { value in
                    drag = nil
                    guard pinch == nil else { return }
                    // Carries on in the direction of the flick, and a new touch takes over at once.
                    let rest = CGSize(width: value.predictedEndTranslation.width - value.translation.width, height: value.predictedEndTranslation.height - value.translation.height)
                    guard !reduceMotion, hypot(rest.width, rest.height) > 12 else { return }
                    withAnimation(.timingCurve(0.12, 0.72, 0.18, 1, duration: 0.9)) { camera = seen.camera.panned(by: rest).kept(inside: weeks) }
                })
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    let start = pinch ?? seen.camera
                    pinch = start
                    place(start.zoomed(to: start.zoom * value.magnification, around: value.startLocation, in: size).kept(inside: weeks))
                }.onEnded { _ in pinch = nil; drag = nil })
                .accessibilityHidden(true)
                .onChange(of: size, initial: true) { seen.size = size }
        }
    }

    private func place(_ next: StarCamera) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { camera = next }
    }

    private func move(to next: StarCamera?) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { camera = next } }

    // MARK: Controls

    /// The words get a line of their own at the largest text sizes, where they'd push the buttons off the edge.
    private func controls(_ sky: Constellation, thisWeek: Int, home: Int) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            wayBack(thisWeek: thisWeek, home: home)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                tools
            }
        }
        .animation(Motion.quick, value: camera)
    }

    @ViewBuilder private func wayBack(thisWeek: Int, home: Int) -> some View {
        let place = StarCamera.week(home, in: seen.size)
        let isHome = camera.map { abs($0.center.y - place.center.y) < 40 && abs($0.zoom - place.zoom) < 0.15 } ?? true
        if !isHome && !showsList && !voiceOver {
            Button(home == thisWeek ? "This week" : "Latest stars", systemImage: "arrow.down.to.line") { move(to: .week(home, in: seen.size)) }
                .buttonStyle(SkyButtonStyle()).accessibilityIdentifier("thisWeek").transition(.opacity)
        }
        if !filter.isEmpty { Button("Clear", systemImage: "xmark") { filter = StarFilter() }.buttonStyle(SkyButtonStyle()).accessibilityIdentifier("clearFilter") }
    }

    @ViewBuilder private var tools: some View {
        if !showsList && !voiceOver {
            let isFar = seen.camera.level == .months && camera != nil
            Button(isFar ? "Zoom in" : "Zoom out", systemImage: isFar ? "plus.magnifyingglass" : "minus.magnifyingglass") {
                let middle = CGPoint(x: seen.size.width / 2, y: seen.size.height / 2)
                move(to: seen.camera.zoomed(to: isFar ? 1.05 : 0.4, around: middle, in: seen.size))
            }
            .labelStyle(.iconOnly).buttonStyle(SkyButtonStyle()).accessibilityIdentifier("zoomSky")
        }
        Button("Find stars", systemImage: filter.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") { showsFinder = true }
            .labelStyle(.iconOnly).buttonStyle(SkyButtonStyle()).accessibilityIdentifier("findStars")
        if !voiceOver {
            Button(showsList ? "Show as a sky" : "Show as a list", systemImage: showsList ? "moon.stars" : "list.bullet") { showsList.toggle() }
                .labelStyle(.iconOnly).buttonStyle(SkyButtonStyle()).accessibilityIdentifier("starList")
        }
    }
}

/// Remembers the camera as drawn, without asking SwiftUI to draw again.
private final class Seen {
    var camera = StarCamera(center: .zero, zoom: 1)
    var size = CGSize(width: 390, height: 700)
}

private struct StarMap: View, Animatable {
    var sky: Constellation
    var camera: StarCamera
    var thisWeek: Int
    /// The week the landscape sits under.
    var home: Int
    var header: CGFloat
    var selected: UUID?
    var seen: Seen
    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double> {
        get { AnimatablePair(AnimatablePair(camera.center.x, camera.center.y), camera.zoom) }
        set { camera = StarCamera(center: CGPoint(x: newValue.first.first, y: newValue.first.second), zoom: newValue.second) }
    }

    var body: some View {
        let _ = seen.camera = camera
        GeometryReader { frame in
            let below = CGFloat(ConstellationEngine.center(ofWeek: home).y - camera.center.y) * camera.zoom * 0.55
            ZStack(alignment: .bottom) {
                NightField(camera: camera)
                // The present rests on the horizon. Going back in time leaves the ground behind.
                SkyStill(phase: .midnight, waterline: 0.30).frame(height: frame.size.height * 0.60)
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.9), location: 0.55), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .offset(y: frame.size.height * 0.06 + max(-20, below))
                LinearGradient(colors: [Palette.canvas.opacity(0), Palette.canvas.opacity(0.75)], startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
                Canvas { context, size in draw(context, size) }
                // Quiets the stars behind the title and the picker.
                LinearGradient(stops: [.init(color: Palette.canvas.opacity(0.92), location: 0), .init(color: Palette.canvas.opacity(0.72), location: 0.11), .init(color: Palette.canvas.opacity(0), location: 0.2)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            }
        }
        .clipped()
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        weekNames(context, size)
        let edge = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)
        var places: [UUID: CGPoint] = [:]
        places.reserveCapacity(sky.stars.count)
        for star in sky.stars { places[star.id] = camera.screen(star.place, depth: star.depth, in: size) }
        for link in sky.links {
            guard let a = places[link.from], let b = places[link.to], edge.contains(a) || edge.contains(b) else { continue }
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            let isNear = link.from == selected || link.to == selected
            context.stroke(line, with: .color(.white.opacity(isNear ? 0.6 : 0.24)), lineWidth: isNear ? 1.4 : 1)
        }
        let scale: CGFloat = min(1.7, max(0.55, CGFloat(sqrt(camera.zoom)) * 1.15))
        for star in sky.stars {
            guard let place = places[star.id], edge.contains(place) else { continue }
            let isSelected = star.id == selected, near: CGFloat = 0.88 + 0.24 * star.depth
            let radius: CGFloat = StarPainter.size(star) * scale * near
            StarPainter.draw(star.category, at: place, size: isSelected ? radius * 1.25 : radius, glow: isSelected ? 1 : 0.15 * star.depth, in: context, hasPhoto: star.hasPhoto && camera.level != .months)
            if isSelected { context.stroke(Path(ellipseIn: CGRect(x: place.x - radius * 2.5, y: place.y - radius * 2.5, width: radius * 5, height: radius * 5)), with: .color(.white.opacity(0.85)), lineWidth: 1.5) }
            if camera.level == .stars || isSelected {
                let name = context.resolve(Text(star.title).font(.caption.weight(.medium)).foregroundStyle(Palette.ink.opacity(isSelected ? 1 : 0.82)))
                let room = name.measure(in: CGSize(width: 150, height: 40))
                let x: CGFloat = min(size.width - room.width / 2 - 10, max(room.width / 2 + 10, place.x))
                context.draw(name, in: CGRect(x: x - room.width / 2, y: place.y + radius * 2.7, width: room.width, height: room.height))
            }
        }
    }

    private func weekNames(_ context: GraphicsContext, _ size: CGSize) {
        let isFar = camera.level == .months
        for week in sky.weeks where !isFar || week.startsMonth {
            let top = CGPoint(x: week.center.x - ConstellationEngine.week.width / 2 + 8, y: week.center.y - ConstellationEngine.week.height / 2 + 12)
            let place = camera.screen(top, in: size)
            guard place.y > -60, place.y < size.height + 60 else { continue }
            let text = isFar ? Text(Phrase.monthName(week.range.first)).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink.opacity(0.85))
                : Text(week.id == ConstellationEngine.start(ofWeek: thisWeek, like: week.range.first) ? String(localized: "This week") : Phrase.range(week.range)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.secondary)
            // A name fades before it slides under the picker.
            let name = context.resolve(text), room = place.y - name.measure(in: size).height / 2 - header
            guard room > 0 else { continue }
            var faded = context
            faded.opacity = min(1, room / 6)
            faded.draw(name, at: CGPoint(x: max(20, place.x), y: place.y), anchor: .leading)
        }
    }
}

extension ConstellationEngine {
    /// The first day of a counted week, as a day number, for weeks that begin on the same weekday as `day`.
    static func start(ofWeek number: Int, like day: LocalDay) -> Int {
        let offset = ((day.number % 7) + 7) % 7
        return number * 7 + offset
    }
}

/// Far-off dust in three layers, so moving through the sky has depth. The same dust every time.
private struct NightField: View {
    var camera: StarCamera
    private static let dust: [(x: Double, y: Double, layer: Int, size: Double, light: Double)] = {
        var random = SeededGenerator(seed: 0xA57E_11FE)
        func unit() -> Double { Double(random.next() >> 11) / Double(1 << 53) }
        return (0..<230).map { _ in let layer = Int(unit() * 3); return (unit(), unit(), layer, 0.5 + unit() * (0.5 + 0.35 * Double(layer)), 0.16 + 0.5 * unit() * unit()) }
    }()

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [Color(uiColor: UIColor(hex: 0x0B1224)), Color(uiColor: UIColor(hex: 0x070B14))]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // One broad band of faint light, drifting slowest of all.
            let drift = CGFloat((camera.center.y * 0.02).truncatingRemainder(dividingBy: 400))
            for (index, hex) in [UInt32(0x3A3468), 0x1C4A55].enumerated() {
                let middle = CGPoint(x: size.width * (index == 0 ? 0.86 : 0.08), y: size.height * (index == 0 ? 0.24 : 0.52) - drift * 0.3), reach = size.width * 0.9
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(uiColor: UIColor(hex: hex)).opacity(0.34), .clear]), center: middle, startRadius: 0, endRadius: reach))
            }
            for speck in Self.dust {
                let speed: Double = 0.05 + 0.07 * Double(speck.layer), width = Double(size.width), height = Double(size.height)
                var x: Double = (speck.x * width - camera.center.x * speed).truncatingRemainder(dividingBy: width)
                var y: Double = (speck.y * height - camera.center.y * speed).truncatingRemainder(dividingBy: height)
                if x < 0 { x += width }
                if y < 0 { y += height }
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: speck.size * 1.6, height: speck.size * 1.6)), with: .color(.white.opacity(speck.light)))
            }
        }
    }
}

// MARK: - One star

private struct StarCard: View {
    @Environment(AppModel.self) private var model
    var star: Star
    var space: Namespace.ID
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) { StarMark(category: star.category); Text(star.category.title).font(.subheadline).foregroundStyle(Palette.secondary) }
                    Text(star.title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    AdaptiveRow(spacing: 12) {
                        Text(Phrase.fullDate(star.day))
                        if star.minutes > 0 { Text(Phrase.duration(star.minutes * 60)).monospacedDigit() }
                    }
                    .font(.subheadline).foregroundStyle(Palette.ink.opacity(0.85))
                }
                Spacer(minLength: 0)
                Button("Close", systemImage: "xmark", action: close).font(.body.weight(.medium)).buttonStyle(IconButtonStyle(tint: Palette.secondary)).padding(-10).accessibilityIdentifier("closeStar")
            }
            details
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .glass(in: .rect(cornerRadius: Metrics.corner, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityIdentifier("starCard")
    }

    @ViewBuilder private var details: some View {
        switch star.source {
        case .milestone(let id):
            Text("A milestone you reached").font(.subheadline)
            if let goal = model.workspace.milestones[id: id]?.goalID { Button("See the goal") { model.sheet = .goal(goal) }.buttonStyle(QuietButtonStyle()) }
        case .session(let id):
            let session = model.workspace.sessions[id: id], memory = model.workspace.memories[id: star.memoryID]
            if let rating = session?.rating { Text(rating.sentence).font(.subheadline) }
            if let note = session?.note, !note.isEmpty { Text(note).font(.subheadline).lineLimit(4) }
            if let memory {
                Button { model.memoryPath.append(memory.id) } label: {
                    HStack(spacing: 12) {
                        if let asset = model.workspace.assets[id: memory.assetID] { StoredPhoto(asset: asset).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 12, style: .continuous)) }
                        VStack(alignment: .leading, spacing: 2) { Text(memory.title).fontWeight(.medium).lineLimit(2); Text("Open the memory").font(.subheadline).foregroundStyle(Palette.action) }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                    }
                    .multilineTextAlignment(.leading).frame(minHeight: 56).contentShape(.rect)
                }
                .buttonStyle(.plain).zoomSource(memory.id, in: space).accessibilityIdentifier("openMemory")
            }
            HStack(spacing: 10) {
                if memory == nil { Button("Add a memory") { model.sheet = .memory(nil, sessionID: id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("addToStar") }
                Button("Edit activity") { model.sheet = .editSession(id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("editStar")
            }
        }
    }
}

extension WorthRating {
    var sentence: String {
        switch self {
        case .yes: String(localized: "You said it was worth your time.")
        case .unsure: String(localized: "You weren’t sure it was worth your time.")
        case .no: String(localized: "You said it wasn’t worth your time.")
        }
    }
}

// MARK: - As a list

private struct StarList: View {
    var stars: [Star]
    var isFiltered: Bool
    var choose: (UUID) -> Void

    var body: some View {
        let months = Dictionary(grouping: stars) { $0.day.monthStart }
        List {
            if stars.isEmpty { Text("No stars match. Clear the filter to see them all.").foregroundStyle(Palette.secondary).listRowBackground(Color.clear) }
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                Section {
                    ForEach((months[month] ?? []).reversed()) { star in
                        Button { choose(star.id) } label: {
                            HStack(spacing: 14) {
                                StarMark(category: star.category, size: 16).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) { Text(star.title); Text(star.category.title).font(.subheadline).foregroundStyle(Palette.secondary) }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Phrase.shortDate(star.day))
                                    if star.minutes > 0 { Text(Phrase.duration(star.minutes * 60)).foregroundStyle(Palette.secondary) }
                                }
                                .font(.subheadline).monospacedDigit()
                            }
                            .frame(minHeight: 52).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("star")
                        .listRowBackground(Color.clear).listRowSeparatorTint(.white.opacity(0.12))
                    }
                } header: { Text(Phrase.monthName(month)).font(.headline).foregroundStyle(Palette.ink).textCase(nil) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background { NightField(camera: StarCamera(center: .zero, zoom: 1)).ignoresSafeArea() }
    }
}

// MARK: - Finding stars

private struct StarFinder: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: StarFilter
    var count: Int
    @State private var picksDates = false
    @State private var first = Date()
    @State private var last = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                        TextField("Search activities and memories", text: $filter.words, prompt: Text("Activities, notes and memories").foregroundStyle(Palette.secondary)).autocorrectionDisabled().submitLabel(.done).accessibilityIdentifier("starSearch")
                        if !filter.words.isEmpty { Button("Clear the search", systemImage: "xmark.circle.fill") { filter.words = "" }.buttonStyle(IconButtonStyle(tint: Palette.secondary)).padding(-10) }
                    }
                    .padding(.horizontal, 16).frame(minHeight: 50).background(Palette.surface, in: .rect(cornerRadius: 25, style: .continuous))
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "Kind")
                        FlowLayout(spacing: 8) {
                            ForEach(StarCategory.allCases) { kind in
                                let isOn = filter.categories.contains(kind)
                                Button { if isOn { filter.categories.remove(kind) } else { filter.categories.insert(kind) } } label: {
                                    HStack(spacing: 8) { StarMark(category: kind, size: 13); Text(kind.title) }
                                        .font(.body.weight(isOn ? .semibold : .regular)).padding(.horizontal, 14).frame(minHeight: 46)
                                        .background(Palette.control, in: .rect(cornerRadius: 23, style: .continuous))
                                        .overlay { if isOn { RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(Palette.ink, lineWidth: 2) } }
                                }
                                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("kind.\(kind.rawValue)")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(title: "When")
                        FlowLayout(spacing: 8) {
                            chip("Any time", nil)
                            chip("This week", .week(containing: model.today, startingOn: model.weekStart))
                            chip("This month", RecapSpan.month.range(containing: model.today, weekStart: model.weekStart))
                            chip("This year", RecapSpan.year.range(containing: model.today, weekStart: model.weekStart))
                            ChoiceChip(title: String(localized: "Choose dates"), isSelected: picksDates) { picksDates = true; apply() }
                        }
                        if picksDates {
                            VStack(spacing: 4) {
                                DatePicker("From", selection: $first, in: ...last, displayedComponents: .date)
                                DatePicker("To", selection: $last, in: first...model.clock.now, displayedComponents: .date)
                            }
                            .surface(padding: 14).onChange(of: [first, last]) { apply() }
                        }
                    }
                }
                .padding(Metrics.margin)
            }
            .scrollDismissesKeyboard(.interactively)
            .pageBackground().navigationTitle(Phrase.moments(count)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Clear") { filter = StarFilter(); picksDates = false }.unavailable(filter.isEmpty) }
                CloseButton()
            }
        }
        .presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium)).presentationBackground(Palette.canvas)
        .onAppear {
            last = model.clock.now
            first = last.addingTimeInterval(-28 * 86_400)
        }
    }

    private func chip(_ title: LocalizedStringResource, _ range: DayRange?) -> some View {
        ChoiceChip(title: String(localized: title), isSelected: !picksDates && filter.range == range) { picksDates = false; filter.range = range }
    }

    private func apply() {
        let zone = model.clock.timeZone()
        filter.range = DayRange(LocalDay(first, in: zone), LocalDay(last, in: zone))
    }
}

private struct EmptySky: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack(alignment: .bottom) {
            NightField(camera: StarCamera(center: .zero, zoom: 1)).ignoresSafeArea()
            SkyStill(phase: .midnight, waterline: 0.36).mask { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .center) }.ignoresSafeArea()
            LinearGradient(colors: [.clear, Palette.canvas.opacity(0.85)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                Text("Your first star is waiting").font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text("Each activity you finish becomes one star here. Rest counts as much as anything else.").foregroundStyle(Palette.ink.opacity(0.8))
                Button("Find something for now") { model.tab = .today }.buttonStyle(PrimaryButtonStyle()).padding(.top, 10).accessibilityIdentifier("firstStar")
            }
            .padding(Metrics.margin).padding(.bottom, 12)
        }
    }
}

// MARK: - Growing from the thing that was tapped

extension View {
    @ViewBuilder func zoomSource(_ id: UUID, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: space) } else { self }
    }
    @ViewBuilder func zoomDestination(_ id: UUID, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
    }
}
