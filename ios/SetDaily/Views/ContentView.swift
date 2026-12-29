import SwiftUI

/// Root tab container uniting Classic Puzzle (default), Daily Deal, and Practice,
/// with Archive and Settings presented as native sheets from the top navigation bar.
public struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var puzzleViewModel = ClassicPuzzleViewModel()
    @State private var dailyViewModel = DailyDealViewModel()
    @State private var practiceViewModel = PracticeViewModel()

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            TabView(selection: $state.selectedTab) {
                ClassicPuzzleView(viewModel: puzzleViewModel)
                    .tabItem {
                        tabLabel(for: .puzzle, selected: state.selectedTab == .puzzle)
                    }
                    .tag(AppTab.puzzle)

                DailyDealView(viewModel: dailyViewModel)
                    .tabItem {
                        tabLabel(for: .daily, selected: state.selectedTab == .daily)
                    }
                    .tag(AppTab.daily)

                PracticeView(viewModel: practiceViewModel)
                    .tabItem {
                        tabLabel(for: .practice, selected: state.selectedTab == .practice)
                    }
                    .tag(AppTab.practice)
            }
            .tint(SetDailyTheme.setPurple)

            if let toast = appState.toastMessage {
                toastPill(toast)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $state.showingArchiveSheet) {
            ArchiveView()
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
