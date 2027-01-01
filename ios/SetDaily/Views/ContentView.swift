import SwiftUI

/// Root tab container uniting Classic Puzzle (default), Daily Deal, and Practice,
/// with Archive and Settings presented as native sheets from the top navigation bar.
public struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    @State private var puzzleViewModel = ClassicPuzzleViewModel()
    @State private var dailyViewModel = DailyDealViewModel()
    @State private var practiceViewModel = PracticeViewModel()
    @State private var archiveViewModel = ArchiveViewModel()
    @State private var hasRunInitialPrefetch = false

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            TabView(selection: $state.selectedTab) {
                ClassicPuzzleView(viewModel: puzzleViewModel)
                    .environment(\.gameplayTab, .puzzle)
                    .scalesTextToCanvas()
                    .tabItem {
                        tabLabel(for: .puzzle, selected: state.selectedTab == .puzzle)
                    }
                    .tag(AppTab.puzzle)

                DailyDealView(viewModel: dailyViewModel)
                    .environment(\.gameplayTab, .daily)
                    .scalesTextToCanvas()
                    .tabItem {
                        tabLabel(for: .daily, selected: state.selectedTab == .daily)
                    }
                    .tag(AppTab.daily)

                PracticeView(viewModel: practiceViewModel)
                    .environment(\.gameplayTab, .practice)
                    .scalesTextToCanvas()
                    .tabItem {
                        tabLabel(for: .practice, selected: state.selectedTab == .practice)
                    }
                    .tag(AppTab.practice)
            }
            .tint(SetDailyTheme.setPurple)
            .scalesTabBarToCanvas()

            if let toast = appState.toastMessage {
                toastPill(toast)
                    .scalesTextToCanvas()
                    .padding(.bottom, 64)
                    .allowsHitTesting(!PadDevice.isPad)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $state.showingArchiveSheet) {
            ArchiveView(viewModel: archiveViewModel)
                .boardSheet()
        }
        .sheet(isPresented: $state.showingSettingsSheet) {
            SettingsView()
        }
        .sheet(isPresented: $state.showingHowToPlay) {
            HowToPlaySheet()
        }
        .sheet(isPresented: $state.showingSignInSheet) {
            SignInSheet()
        }
        .sheet(isPresented: $state.showingFeedbackSheet) {
            FeedbackSheet()
        }
        .task {
            guard !hasRunInitialPrefetch else { return }
            hasRunInitialPrefetch = true
            await prefetchAllInParallel()
        }
        .onChange(of: scenePhase) { _, nextPhase in
            guard nextPhase == .active, hasRunInitialPrefetch else { return }
            Task {
                await prefetchAllInParallel()
            }
        }
        .onChange(of: appState.accountRevision) { _, _ in
            Task {
                await resetAllForAccountChange()
            }
        }
        .measuresCanvas()
    }

    private func prefetchAllInParallel() async {
        let isOfflineDemo = ProcessInfo.processInfo.arguments.contains("-OfflineDemoPuzzle")
        await withTaskGroup(of: Void.self) { group in
            if !isOfflineDemo {
                group.addTask { @MainActor in
                    await puzzleViewModel.loadStatus(appState: appState)
                }
            }
            group.addTask { @MainActor in
                await dailyViewModel.loadStatus(appState: appState)
            }
            group.addTask { @MainActor in
                await archiveViewModel.loadFirstPage(appState: appState)
            }
            group.addTask { @MainActor in
                await practiceViewModel.loadStats(appState: appState)
            }
        }
    }

    private func resetAllForAccountChange() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                await puzzleViewModel.resetForAccountChange(appState: appState)
            }
            group.addTask { @MainActor in
                await dailyViewModel.resetForAccountChange(appState: appState)
            }
            group.addTask { @MainActor in
                await archiveViewModel.resetForAccountChange(appState: appState)
            }
            group.addTask { @MainActor in
                await practiceViewModel.resetForAccountChange(appState: appState)
            }
        }
    }

    private func tabLabel(for tab: AppTab, selected: Bool) -> some View {
        Label(tab.title, systemImage: tab.systemImage(selected: selected))
            .environment(\.symbolVariants, selected ? .fill : .none)
    }

    private func toastPill(_ toast: ToastBanner) -> some View {
        let bg: Color = {
            switch toast.style {
            case .success: return SetDailyTheme.setGreen
            case .error: return SetDailyTheme.setRed
            case .info: return SetDailyTheme.primaryText
            }
        }()

        let fg: Color = toast.style == .info ? SetDailyTheme.pageBackground : .white

        return Text(toast.text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(bg, in: Capsule())
            .shadow(color: Color.black.opacity(0.18), radius: 8, y: 4)
            .padding(.horizontal, 20)
            .accessibilityAddTraits(.isStaticText)
    }
}
