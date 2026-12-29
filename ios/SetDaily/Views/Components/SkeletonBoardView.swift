import SwiftUI

/// Calm, native skeleton card grid matching the exact `258:167` `CardBoardLayout`
/// geometry across folded portrait, unfolded Duo portrait, and landscape.
/// Shown ONLY on a truly empty cold launch before the first payload arrives.
public struct CardBoardSkeletonView: View {
    public let showFoundSets: Bool
    public let badgeLabel: String

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pulse = false

    public init(showFoundSets: Bool = true, badgeLabel: String = "Puzzle") {
        self.showFoundSets = showFoundSets
        self.badgeLabel = badgeLabel
    }

    public var body: some View {
        GeometryReader { proxy in
            let mode = CardBoardLayout.presentationMode(
                for: proxy.size,
                horizontalSizeClass: horizontalSizeClass
            )
            let isWide = proxy.size.width >= 560

            switch mode {
            case .stacked(let foundSetsColumns):
                let horizontalInset: CGFloat = isWide ? 20 : 12
                let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), showFoundSets ? 940 : 980)

                VStack(spacing: isWide ? 14 : 10) {
                    skeletonHudRow
                        .frame(maxWidth: contentMaxWidth)
                        .padding(.top, 6)

                    skeletonGrid
                        .frame(maxWidth: contentMaxWidth, maxHeight: .infinity)

                    if showFoundSets {
                        skeletonFoundSets(columns: foundSetsColumns, compact: false)
                            .frame(maxWidth: contentMaxWidth)
                            .padding(.bottom, 10)
                    } else {
                        Spacer().frame(height: 10)
                    }
                }
                .padding(.horizontal, horizontalInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .sideBySide(let railWidth, let foundSetsColumns):
                if showFoundSets {
                    let isSpacious = proxy.size.width >= 820
                    let outerHPad: CGFloat = isSpacious ? 20 : 12
                    let outerVPad: CGFloat = proxy.size.height >= 440 ? 12 : 6
                    let isCompactRail = foundSetsColumns > 1

                    HStack(alignment: .center, spacing: isSpacious ? 18 : 12) {
                        skeletonGrid
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        VStack(alignment: .leading, spacing: isCompactRail ? 8 : 12) {
                            VStack(alignment: .leading, spacing: isCompactRail ? 4 : 6) {
                                HStack {
                                    skeletonPill(width: 64, height: 22)
                                    Spacer()
                                    skeletonPill(width: 48, height: 16)
                                }
                                skeletonPill(width: 78, height: 20)
                            }
                            Divider().opacity(0.6)
                            skeletonFoundSets(columns: foundSetsColumns, compact: isCompactRail)
                        }
                        .padding(isCompactRail ? 10 : 14)
                        .frame(width: railWidth)
                        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                        )
                    }
                    .padding(.horizontal, outerHPad)
                    .padding(.vertical, outerVPad)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let horizontalInset: CGFloat = isWide ? 20 : 12
                    let contentMaxWidth = min(max(0, proxy.size.width - horizontalInset * 2), 980)

                    VStack(spacing: isWide ? 12 : 10) {
                        skeletonHudRow
                            .frame(maxWidth: contentMaxWidth)
                            .padding(.top, 6)

                        skeletonGrid
                            .frame(maxWidth: contentMaxWidth, maxHeight: .infinity)
                            .padding(.bottom, 10)
                    }
                    .padding(.horizontal, horizontalInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading \(badgeLabel)")
        .onAppear {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private var skeletonHudRow: some View {
        HStack(spacing: 12) {
            skeletonPill(width: 58, height: 22)
            skeletonPill(width: 82, height: 22)
            Spacer()
            skeletonPill(width: 60, height: 18)
        }
    }

    private var skeletonGrid: some View {
        GeometryReader { proxy in
            let metrics = CardBoardLayout.metrics(
                for: proxy.size,
                cardCount: 12,
                horizontalSizeClass: horizontalSizeClass
            )
            let gridItems = Array(
                repeating: GridItem(.fixed(metrics.cardWidth), spacing: metrics.spacing),
                count: metrics.columns
            )

            if metrics.cardWidth > 0 {
                LazyVGrid(columns: gridItems, spacing: metrics.spacing) {
                    ForEach(0..<12, id: \.self) { index in
                        skeletonCard(metrics: metrics, index: index)
                    }
                }
                .frame(width: metrics.boardWidth, height: metrics.boardHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }

    private func skeletonCard(metrics: CardBoardMetrics, index: Int) -> some View {
        let baseOpacity = pulse ? 0.55 : 0.92
        let shapeCount = (index % 3) + 1
        let symbolWidth = max(10, metrics.cardWidth * 0.145)
        let symbolHeight = max(20, metrics.cardHeight * 0.48)

        return ZStack {
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(SetDailyTheme.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)

            HStack(spacing: max(5, metrics.cardWidth * 0.065)) {
                ForEach(0..<shapeCount, id: \.self) { _ in
                    Capsule()
                        .fill(SetDailyTheme.elevatedSurface)
                        .frame(width: symbolWidth, height: symbolHeight)
                }
            }
            .opacity(baseOpacity)
        }
        .frame(width: metrics.cardWidth, height: metrics.cardHeight)
    }

    private func skeletonFoundSets(columns: Int, compact: Bool) -> some View {
        let gridSpacing: CGFloat = compact ? 6 : (columns == 1 ? 7 : 9)
        let slotPadding: CGFloat = compact ? 3 : 4
        let slotCornerRadius: CGFloat = compact ? 8 : 10
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: columns)

        return LazyVGrid(columns: gridCols, spacing: compact ? 6 : 8) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: compact ? 3 : 5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Color.clear
                            .aspectRatio(CardFaceView.aspectRatio, contentMode: .fit)
                    }
                }
                .padding(slotPadding)
                .overlay(
                    RoundedRectangle(cornerRadius: slotCornerRadius, style: .continuous)
                        .strokeBorder(
                            SetDailyTheme.secondaryText.opacity(pulse ? 0.18 : 0.30),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                )
            }
        }
    }

    private func skeletonPill(width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(SetDailyTheme.elevatedSurface)
            .frame(width: width, height: height)
            .opacity(pulse ? 0.52 : 0.9)
    }
}

/// Compact inline pulsing placeholder for rank sync after puzzle/deal completion.
public struct InlineRankPlaceholder: View {
    public let label: String
    @State private var pulse = false

    public init(label: String = "Syncing rank") {
        self.label = label
    }

    public var body: some View {
        VStack(spacing: 4) {
            Capsule()
                .fill(SetDailyTheme.elevatedSurface)
                .frame(width: 46, height: 22)
                .opacity(pulse ? 0.45 : 0.9)
            Text(label)
                .font(.caption)
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

/// Calm skeleton list for Archive when truly empty on first cold install.
public struct ArchiveSkeletonListView: View {
    @State private var pulse = false

    public init() {}

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        Capsule()
                            .fill(SetDailyTheme.elevatedSurface)
                            .frame(width: 96, height: 12)

                        HStack(spacing: 10) {
                            tileSkeleton
                            tileSkeleton
                        }
                    }
                    .padding(14)
                    .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                    )
                }
            }
            .opacity(pulse ? 0.58 : 0.95)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private var tileSkeleton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule()
                .fill(SetDailyTheme.surfaceBackground)
                .frame(width: 90, height: 14)
            Capsule()
                .fill(SetDailyTheme.surfaceBackground.opacity(0.75))
                .frame(width: 72, height: 11)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SetDailyTheme.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Calm skeleton overview for an uncached past archive day.
public struct ArchiveDaySkeletonView: View {
    @State private var pulse = false

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 14) {
                    Capsule()
                        .fill(SetDailyTheme.elevatedSurface)
                        .frame(width: 110, height: 14)
                    Capsule()
                        .fill(SetDailyTheme.elevatedSurface)
                        .frame(width: 210, height: 22)
                    Capsule()
                        .fill(SetDailyTheme.elevatedSurface)
                        .frame(maxWidth: 320)
                        .frame(height: 44)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 12) {
                    Capsule()
                        .fill(SetDailyTheme.elevatedSurface)
                        .frame(width: 140, height: 15)
                    ForEach(0..<4, id: \.self) { _ in
                        HStack {
                            Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 120, height: 14)
                            Spacer()
                            Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 48, height: 14)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(16)
                .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                )
            }
            .opacity(pulse ? 0.56 : 0.94)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

/// Calm skeleton matching the dual mini-board layout of `DailyCompareSheet`.
public struct CompareSkeletonView: View {
    @State private var pulse = false

    public init() {}

    public var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 78, height: 22)
                    Spacer()
                    Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 74, height: 30)
                    Spacer()
                    Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 78, height: 22)
                }
                .padding(.horizontal, 8)

                HStack(alignment: .top, spacing: 12) {
                    ForEach(0..<2, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 6) {
                            Capsule().fill(SetDailyTheme.elevatedSurface).frame(width: 80, height: 12)
                            LazyVGrid(columns: cols, spacing: 4) {
                                ForEach(0..<12, id: \.self) { _ in
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(SetDailyTheme.surfaceBackground)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 0.75)
                                        )
                                        .aspectRatio(CardFaceView.aspectRatio, contentMode: .fit)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(SetDailyTheme.surfaceBackground)
                    .frame(height: 78)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
                    )
            }
            .opacity(pulse ? 0.56 : 0.94)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
