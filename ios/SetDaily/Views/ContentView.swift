import SwiftUI

/// Root tab container uniting Classic Puzzle (default), Daily Deal, Practice, Archive, and Settings.
public struct ContentView: View {
    @Environment(AppState.self) private var appState

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            TabView(selection: $state.selectedTab) {
                ClassicPuzzleView()
                    .tabItem {
                        Label(AppTab.puzzle.title, systemImage: AppTab.puzzle.systemImage)
                    }
                    .tag(AppTab.puzzle)

                DailyDealView()
                    .tabItem {
                        Label(AppTab.daily.title, systemImage: AppTab.daily.systemImage)
                    }
                    .tag(AppTab.daily)

                PracticeView()
                    .tabItem {
                        Label(AppTab.practice.title, systemImage: AppTab.practice.systemImage)
                    }
                    .tag(AppTab.practice)

                ArchiveView()
                    .tabItem {
                        Label(AppTab.archive.title, systemImage: AppTab.archive.systemImage)
                    }
                    .tag(AppTab.archive)

                SettingsView()
                    .tabItem {
                        Label(AppTab.settings.title, systemImage: AppTab.settings.systemImage)
                    }
                    .tag(AppTab.settings)
            }
            .tint(SetDailyTheme.setPurple)

            if let toast = appState.toastMessage {
                toastPill(toast)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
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
