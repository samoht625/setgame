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

    static func maxContentWidth(twoColumns: Bool, padScale: PadScale) -> CGFloat {
        twoColumns
            ? padScale.value(twoColumnWidth, regular: 1120, expansive: 1200)
            : padScale.value(readableWidth, regular: 600, expansive: 680)
    }

    static func spacing(twoColumns: Bool, padScale: PadScale) -> CGFloat {
        twoColumns
            ? padScale.value(columnSpacing, regular: 48, expansive: 72)
            : padScale.value(sectionSpacing, regular: 32, expansive: 40)
    }

    /// Columns of days in the Archive list on iPad.
    static func archiveColumns(forWidth width: CGFloat) -> Int {
        width >= 860 ? 2 : 1
    }
}

/// Scrolling screen with a primary block (title, action) and a secondary block
/// (leaderboard, details) that sit side by side on wide landscape canvases and
/// stack in one readable column everywhere else.
struct AdaptiveScreen<Primary: View, Secondary: View>: View {
    private let clearsTabBar: Bool
    private let primary: Primary
    private let secondary: Secondary

    @Environment(\.padScale) private var padScale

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
            let spacing = ScreenLayout.spacing(twoColumns: twoColumns, padScale: padScale)
            let layout = twoColumns
                ? AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
                : AnyLayout(VStackLayout(spacing: spacing))
            let verticalPadding = ScreenLayout.topPadding + ScreenLayout.bottomPadding

            ZStack(alignment: .bottom) {
                ScrollView {
                    layout {
                        primary.frame(maxWidth: .infinity)
                        secondary.frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: ScreenLayout.maxContentWidth(twoColumns: twoColumns, padScale: padScale))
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
        .padIgnoresKeyboard()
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
