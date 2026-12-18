import SwiftUI

@main
struct BetesBotApp: App {
    @State private var model: AppModel

    init() {
        #if DEBUG
        let options = ProcessInfo.processInfo.arguments
        _model = State(initialValue: AppModel(volatile: options.contains("-demo-testing"),
                                              staged: options.contains("-staged")))
        #else
        _model = State(initialValue: AppModel())
        #endif
    }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(model)
                .tint(Paint.tint)
                // The app always uses the dark palette, so the background is #222222.
                .preferredColorScheme(.dark)
                .privacySensitive()
        }
    }
}

struct AppRoot: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @State private var expandedCheckIn = false

    private struct ObservationKey: Equatable {
        let session: UUID
        let refresh: Int
        var preview = false
    }

    private var observed: ObservationKey? {
        guard phase == .active, !model.loadFailed,
              let key = model.displayLink?.key else { return nil }
        return ObservationKey(session: key, refresh: model.libre.refreshID, preview: model.livePreview)
    }

    private var observedHealth: ObservationKey? {
        guard phase == .active, !model.isDemo, !model.loadFailed,
              let link = model.diary.healthLink else { return nil }
        return ObservationKey(session: link.id, refresh: model.health.refreshID)
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.loadFailed {
                ContentUnavailableView {
                    Label("Diary unavailable", systemImage: "lock.doc")
                } description: {
                    Text("Your saved data is unchanged. Unlock this iPhone and try again.")
                } actions: {
                    Button("Try again") { model.selectMode(model.mode) }
                    Button("Open \(model.isDemo ? "private" : "demo") diary") {
                        model.selectMode(model.isDemo ? .personal : .demo)
                    }
                }
            } else {
                ZStack(alignment: .bottom) {
                    Paint.canvas.ignoresSafeArea()
                    // The screens keep their state in a TabView. Its system tab bar is hidden: `GlassTabBar` replaces it,
                    // so the bar can morph into the chat controls on the Assistant tab.
                    TabView(selection: $model.tab) {
                        Tab(value: AppTab.diary) { screen(DiaryScreen()) }
                        Tab(value: AppTab.assistant) { screen(AssistantScreen()) }
                    }
                    .id(model.mode)
                    .id(model.presentingMonth)
                    .overlay { QuickAddBackdrop() }
                    .safeAreaInset(edge: .bottom, spacing: 0) { GlassTabBar() }
                    if let message = model.message {
                        Text(message).font(.rounded(.subheadline)).multilineTextAlignment(.center)
                            .padding(.vertical, 12).padding(.horizontal, 18)
                            .foregroundStyle(Paint.paper).background(Paint.ink, in: Capsule())
                            .padding(.horizontal, 24).padding(.bottom, 88)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .onChange(of: phase) { _, value in
            if value != .active {
                model.libre.pause()
                model.health.pause()
            }
        }
        .task(id: observed) { [observed] in
            if let observed { await model.libre.follow(key: observed.session, in: model) }
        }
        .task(id: observedHealth) { [observedHealth] in
            if let observedHealth { await model.health.refresh(linkID: observedHealth.session, in: model) }
        }
        .modifier(PrivacyCover())
        .modifier(ErrorNotice(active: model.modal == nil))
        .sheet(item: $model.modal, onDismiss: {
            expandedCheckIn = false
            model.didDismissSheet()
        }) { page in
            NavigationStack(path: $model.path) {
                PageView(page: page, expandedCheckIn: $expandedCheckIn)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { model.close() }.labelStyle(.iconOnly)
                        }
                    }
                    .navigationDestination(for: Page.self) { PageView(page: $0) }
            }
            .presentationDragIndicator(.visible)
            .presentationDetents(detents(for: page))
            .presentationBackground(Paint.sheet)
            .modifier(PrivacyCover())
            .modifier(ErrorNotice(active: true))
            .tint(Paint.tint)
        }
    }

    private func screen(_ content: some View) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(Paint.ink)
            .background(Paint.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .tabBar)
    }

    private func detents(for page: Page) -> Set<PresentationDetent> {
        guard model.path.isEmpty, type < .xxxLarge else { return [.large] }
        switch page {
        case .add, .calendar: return [.height(510), .large]
        case .timing where type <= .large && !expandedCheckIn: return [.height(570), .large]
        default: return [.large]
        }
    }
}

private struct PrivacyCover: ViewModifier {
    @Environment(\.scenePhase) var phase
    @Environment(AppModel.self) var model

    func body(content: Content) -> some View {
        content.overlay {
            if phase != .active && (!model.isDemo || model.livePreview) {
                ZStack { Paint.canvas.ignoresSafeArea(); BotMark(size: 80) }
            }
        }
    }
}

private struct ErrorNotice: ViewModifier {
    @Environment(AppModel.self) var model
    let active: Bool

    func body(content: Content) -> some View {
        content.alert("Couldn’t complete that", isPresented: Binding(
            get: { active && model.error != nil },
            set: { if !$0 && active { model.error = nil } }
        )) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}

private struct PageView: View {
    let page: Page
    var expandedCheckIn: Binding<Bool> = .constant(false)

    @ViewBuilder var body: some View {
        switch page {
        case .calendar: DayPicker()
        case .settings: SettingsScreen()
        case .insights: InsightsScreen()
        case .chart: ChartDetails()
        case .record(let id): RecordScreen(id: id)
        case .timing(let request, let proposal):
            TimingScreen(request: request, proposal: proposal, expanded: expandedCheckIn)
        case .investigation: InvestigationScreen()
        case .reviews: ReviewHistoryScreen()
        case .demo: DemoScreen()
        case .demoAI: DemoAISetupScreen()
        case .presentation: PresentationSetup()
        case .demoReply: DemoReplyScreen()
        case .add: AddScreen()
        case .notes: NoteScreen()
        case .prepareNote: NoteScreen(prepare: true)
        case .watch: WatchScreen()
        case .range: RangeReviewScreen()
        case .meal(let id): MealEditor(id: id)
        case .edit(let kind, let id): EntryEditor(kind: kind, id: id)
        case .photo: PhotoScreen()
        case .sources: SourcesScreen()
        case .healthImport: HealthScreen()
        case .libre: LibreScreen()
        case .match(let id, let other): MatchScreen(mealID: id, nutritionID: other)
        case .reminders: ReminderSettingsScreen()
        case .breakfastReminder: BreakfastReminderScreen()
        case .markBreakfast(let recipe, let amount): MealEditor(id: nil, initialRecipeID: recipe, breakfastAmount: amount)
        case .recipes: RecipeScreen()
        case .useRecipe(let recipeID): MealEditor(id: nil, initialRecipeID: recipeID)
        case .check(let id): LogCheckScreen(id: id)
        case .checkInjection(let id): EntryEditor(kind: .injection, id: nil, checkID: id)
        }
    }
}
