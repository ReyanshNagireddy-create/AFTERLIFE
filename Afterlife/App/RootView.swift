import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            // The same picture as the launch screen, so nothing jumps while records load.
            case .loading: ZStack { Color(.launchBackground); Image(.launchStar) }.ignoresSafeArea().accessibilityHidden(true)
            case .failed: StorageProblemView()
            case .ready:
                if model.workspace.profile.onboarding == .finished { MainTabs() } else { WelcomeFlow() }
            }
        }
        .foregroundStyle(Palette.ink)
        .pageBackground()
        .alert(model.problem?.title ?? "", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } }), presenting: model.problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0.message) }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var coversSession = false

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            TodayView().tabItem { Label("Today", systemImage: "mountain.2") }.tag(AppTab.today)
            InsightsView().tabItem { Label("Insights", systemImage: "chart.bar") }.tag(AppTab.insights)
            FutureView().tabItem { Label("Future", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.tag(AppTab.future)
            ExperimentsView().tabItem { Label("Experiments", systemImage: "arrow.left.arrow.right") }.tag(AppTab.experiments)
            MemoriesView().tabItem { Label("Memories", systemImage: "moon.stars") }.tag(AppTab.memories)
        }
        // The bar is over the landscape on Today, which is always dark.
        .tint(model.showsNight ? Color(uiColor: UIColor(hex: 0x83E8D6)) : Palette.action)
        .safeAreaInset(edge: .top, spacing: 0) { if model.isSample { SampleBar() } }
        .overlay {
            GeometryReader { space in
                // Clear of the tab bar, which sits higher on phones with a Home button.
                NoticeBar().padding(.bottom, space.safeAreaInsets.bottom > 0 ? 64 : 92)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .sheet(item: Binding(get: { model.sheet.flatMap { $0.fillsScreen ? nil : $0 } }, set: { if $0 == nil, model.sheet?.fillsScreen != true { model.sheet = nil } })) { SheetContent(route: $0) }
        .fullScreenCover(item: Binding(get: { model.sheet.flatMap { $0.fillsScreen ? $0 : nil } }, set: { if $0 == nil, model.sheet?.fillsScreen == true { model.sheet = nil } })) { SheetContent(route: $0) }
        .fullScreenCover(isPresented: $coversSession) { SessionCover(isPresented: $coversSession) }
        .fullScreenCover(isPresented: Binding(get: { model.replayDay != nil }, set: { if !$0 { model.replayDay = nil } })) { ReplayScreen() }
        .onAppear { if model.workspace.openSession != nil { model.showsSession = true } }
        // The cover itself never slides. The session fades in and out over the same sky.
        .onChange(of: model.showsSession, initial: true) { _, shows in if shows { withoutAnimation { coversSession = true } } }
    }
}

@MainActor private func withoutAnimation(_ change: () -> Void) {
    var quiet = Transaction()
    quiet.disablesAnimations = true
    withTransaction(quiet, change)
}

/// Lets a session arrive and leave as a change of light instead of a page sliding over the landscape.
private struct SessionCover: View {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    @State private var isIn = false

    var body: some View {
        SessionScreen().opacity(isIn ? 1 : 0).presentationBackground(.clear)
            .onChange(of: model.showsSession, initial: true) { _, shows in
                withAnimation(.easeInOut(duration: 0.4)) { isIn = shows } completion: {
                    // A session started again during the fade keeps the cover.
                    guard !model.showsSession else { return }
                    model.arrivingStar = nil
                    withoutAnimation { isPresented = false }
                }
            }
    }
}

struct SheetContent: View {
    var route: SheetRoute
    var body: some View {
        Group {
            switch route {
            case .settings: SettingsView()
            case .reason: ReasonSheet()
            case .reflection(let id): ReflectionEditor(id: id)
            case .editSession(let id): SessionEditor(id: id)
            case .logActivity: LogActivitySheet()
            case .planItem(let id): PlanItemEditor(id: id)
            case .editPlan: PlanOrderSheet()
            case .activities: NavigationStack { ActivitiesView().toolbar { CloseButton() } }
            case .goal(let id): GoalEditor(id: id)
            case .memory(let id, let session): MemoryEditor(id: id, sessionID: session)
            case .capsule(let id): CapsuleSheet(id: id)
            case .recap(let span, let range): RecapPlayer(span: span, range: range)
            case .experimentSetup(let id): ExperimentSetup(templateID: id)
            case .challenge(let id): ChallengeSheet(id: id)
            case .invitation(let challenge): InvitationSheet(challenge: challenge)
            case .startIntent: StartIntentSheet()
            case .attention: NavigationStack { AttentionSettingsView().toolbar { CloseButton() } }
            case .shortcutGuide: NavigationStack { ShortcutGuide().toolbar { CloseButton() } }
            case .sources: NavigationStack { SourcesView().toolbar { CloseButton() } }
            case .school: NavigationStack { SchoolView().toolbar { CloseButton() } }
            case .task(let id): TaskEditor(id: id)
            case .mirror: NavigationStack { MirrorView().toolbar { CloseButton() } }
            }
        }
        .foregroundStyle(Palette.ink)
        // Solid at every height, so a half-open sheet reads as well as a full one.
        .presentationBackground(Palette.canvas)
    }
}

/// Closes a sheet from its navigation bar.
struct CloseButton: ToolbarContent {
    @Environment(\.dismiss) private var dismiss
    var title: LocalizedStringKey = "Done"
    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button(title) { dismiss() } }
    }
}

struct SettingsButton: ToolbarContent {
    @Environment(AppModel.self) private var model
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Settings", systemImage: "gearshape") { model.sheet = .settings }.accessibilityIdentifier("settings")
        }
    }
}

private struct SampleBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack {
            Label("Sample data", systemImage: "theatermasks").font(.subheadline.weight(.semibold))
            Spacer()
            Button("Exit sample") { Task { await model.exitSample() } }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.action).frame(minHeight: Metrics.target).contentShape(.rect)
                .accessibilityIdentifier("exitSample")
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.action)
        .padding(.horizontal, Metrics.margin)
        .background(Palette.dawn.ignoresSafeArea(edges: .top))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sampleBar")
    }
}

/// A short confirmation with an optional undo. Leaves by itself.
struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice = model.notice {
                HStack(spacing: 12) {
                    Text(notice.text).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                    if notice.canUndo {
                        Button("Undo") { model.undo() }.font(.subheadline.weight(.bold)).frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("undo")
                    }
                }
                .foregroundStyle(Palette.canvas)
                .tint(Palette.canvas)
                .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 8).frame(minHeight: 52)
                .background(Palette.ink, in: .rect(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, Metrics.margin)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                // It floats over the page for a few seconds, so very large text would hide what it's about. VoiceOver reads it in full.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .task(id: notice.id) {
                    AccessibilityNotification.Announcement(notice.text).post()
                    try? await Task.sleep(for: .seconds(notice.canUndo ? 6 : 3))
                    if !Task.isCancelled, model.notice?.id == notice.id { model.notice = nil }
                }
            }
        }
        .animation(Motion.settle, value: model.notice)
    }
}

/// Shown when the records can't be opened. Never deletes anything.
struct StorageProblemView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle).foregroundStyle(Palette.secondary).accessibilityHidden(true)
            Text("Afterlife can’t open your records").font(.title2.bold())
            Text("Nothing has been deleted. This can happen right after a restart or when storage is full. Unlock your phone, free up some space, then try again.")
                .foregroundStyle(Palette.secondary)
            Spacer()
            Button("Try again") { Task { await model.start() } }.buttonStyle(PrimaryButtonStyle())
            ShareLink(item: model.services.storeURL) { Text("Save a copy of the raw file") }.buttonStyle(QuietButtonStyle())
        }
        .padding(Metrics.margin)
    }
}
