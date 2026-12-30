import SwiftUI

/// Set Daily header wordmark + red/purple/green dots with the 3-tap Easter egg
/// revealing the miniature valid set `[1, 4, 7]` for 4 seconds.
public struct WordmarkHeaderView: View {
    @State private var tapCount = 0
    @State private var lastTapDate: Date = .distantPast
    @State private var showLogoSet = false
    @State private var hideTask: Task<Void, Never>?

    @Environment(\.canvasClass) private var canvas

    public init() {}

    public var body: some View {
        Button(action: handleTap) {
            HStack(spacing: 7) {
                Text("Set Daily")
                    .font(.system(size: TypeScale.wordmarkSize(on: canvas), weight: .bold, design: .default))
                    .tracking(-0.4)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(SetDailyTheme.primaryText)

                if showLogoSet {
                    HStack(spacing: 2.5) {
                        ForEach([1, 4, 7], id: \.self) { cardId in
                            CardFaceView(cardId: cardId, decorative: true)
                                .frame(width: 22)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 0.5)
                                )
                        }
                    }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .accessibilityLabel("You found a little set!")
                } else {
                    HStack(spacing: 4) {
                        Circle().fill(SetDailyTheme.setRed).frame(width: 6.5, height: 6.5)
                        Circle().fill(SetDailyTheme.setPurple).frame(width: 6.5, height: 6.5)
                        Circle().fill(SetDailyTheme.setGreen).frame(width: 6.5, height: 6.5)
                    }
                    .transition(.opacity)
                }
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set Daily")
        .onDisappear {
            hideTask?.cancel()
        }
    }

    private func handleTap() {
        let now = Date()
        if now.timeIntervalSince(lastTapDate) < 2.0 {
            tapCount += 1
        } else {
            tapCount = 1
        }
        lastTapDate = now

        guard tapCount >= 3 else { return }
        tapCount = 0
        withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
            showLogoSet = true
        }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                showLogoSet = false
            }
        }
    }
}

/// Leading navigation bar item displaying the Set Daily wordmark without a glass
/// pill clipping the title on iOS 26+.
public struct WordmarkToolbarItem: ToolbarContent {
    public init() {}

    public var body: some ToolbarContent {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) {
                WordmarkHeaderView()
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) {
                WordmarkHeaderView()
            }
        }
        #else
        ToolbarItem(placement: .topBarLeading) {
            WordmarkHeaderView()
        }
        #endif
    }
}
