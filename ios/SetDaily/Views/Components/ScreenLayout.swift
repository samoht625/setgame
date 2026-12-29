import SwiftUI

/// Pure sizing rules shared by every non-gameplay screen: one readable column on
/// narrow canvases and two balanced columns on wide landscape ones (unfolded
/// iPhone Duo, iPad, and landscape phones).
public enum ScreenLayout {
    public static let readableWidth: CGFloat = 560
    public static let twoColumnWidth: CGFloat = 1080
    public static let columnSpacing: CGFloat = 40
    public static let sectionSpacing: CGFloat = 28
    public static let topPadding: CGFloat = 20
    public static let bottomPadding: CGFloat = 32

    public static func usesTwoColumns(for size: CGSize) -> Bool {
        size.width >= 700 && size.width > size.height
    }

    /// Short content sits in the middle of a tall, wide canvas instead of
    /// leaving the lower part of the screen empty. Phones keep content at the top.
    public static func centersVertically(for size: CGSize) -> Bool {
        size.width >= readableWidth
    }

    public static func horizontalPadding(for size: CGSize) -> CGFloat {
        size.width >= 560 ? 28 : 20
    }

    /// Width of the content block, so tests can check it never outgrows the canvas.
    public static func contentWidth(for size: CGSize) -> CGFloat {
        let available = max(0, size.width - horizontalPadding(for: size) * 2)
        return min(available, usesTwoColumns(for: size) ? twoColumnWidth : readableWidth)
    }
}

/// Scrolling screen with a primary block (title, action) and a secondary block
/// (leaderboard, details) that sit side by side on wide landscape canvases and
/// stack in one readable column everywhere else.
struct AdaptiveScreen<Primary: View, Secondary: View>: View {
    private let clearsTabBar: Bool
    private let primary: Primary
    private let secondary: Secondary

    /// - Parameter clearsTabBar: Keeps rows from showing through the floating tab
    ///   bar. Pass `false` inside sheets, which have no tab bar.
    init(
        clearsTabBar: Bool = true,
        @ViewBuilder primary: () -> Primary,
        @ViewBuilder secondary: () -> Secondary
    ) {
        self.clearsTabBar = clearsTabBar
        self.primary = primary()
        self.secondary = secondary()
    }

    var body: some View {
        GeometryReader { proxy in
            let twoColumns = ScreenLayout.usesTwoColumns(for: proxy.size)
            let layout = twoColumns
                ? AnyLayout(HStackLayout(alignment: .center, spacing: ScreenLayout.columnSpacing))
                : AnyLayout(VStackLayout(spacing: ScreenLayout.sectionSpacing))
            let verticalPadding = ScreenLayout.topPadding + ScreenLayout.bottomPadding

            ZStack(alignment: .bottom) {
                ScrollView {
                    layout {
                        primary.frame(maxWidth: .infinity)
                        secondary.frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: twoColumns ? ScreenLayout.twoColumnWidth : ScreenLayout.readableWidth)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: ScreenLayout.centersVertically(for: proxy.size)
                            ? max(0, proxy.size.height - verticalPadding)
                            : nil
                    )
                    .padding(.horizontal, ScreenLayout.horizontalPadding(for: proxy.size))
                    .padding(.top, ScreenLayout.topPadding)
                    .padding(.bottom, ScreenLayout.bottomPadding)
                }

                if clearsTabBar {
                    TabBarBackdrop(bottomInset: proxy.safeAreaInsets.bottom)
                }
            }
        }
    }
}

/// Fades scrolling rows out above the floating tab bar and fills the area behind
/// it with the page color, so the bar never sits on top of list content.
private struct TabBarBackdrop: View {
    static let fadeHeight: CGFloat = 24

    let bottomInset: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [SetDailyTheme.pageBackground.opacity(0), SetDailyTheme.pageBackground],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: Self.fadeHeight)

            SetDailyTheme.pageBackground
                .frame(height: bottomInset)
        }
        .offset(y: bottomInset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Plain rounded surface with no outline, the only container style in the app.
    func surface(padding: CGFloat = 18, cornerRadius: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background(
                SetDailyTheme.surfaceBackground,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
    }

    /// Centers content in one readable column inside a scroll view or sheet.
    func readableColumn(maxWidth: CGFloat = ScreenLayout.readableWidth) -> some View {
        self
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }

    /// Lets a sheet use most of an unfolded or iPad canvas instead of a small form.
    @ViewBuilder
    func pageSizedSheet() -> some View {
        if #available(iOS 18.0, *) {
            self.presentationSizing(.page)
        } else {
            self
        }
    }
}
