import SwiftUI

/// Visual spoiler-free grid of marks: green/yellow/red squares for Daily Deal sets,
/// or green check / red X tiles for Classic Puzzle attempts (9 per row).
public struct MarkGridView: View {
    public let marks: String
    public let large: Bool

    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    public init(marks: String, large: Bool = false) {
        self.marks = marks
        self.large = large
    }

    public var body: some View {
        let chars = Array(marks).filter { "gyrhm".contains($0) }
        if !chars.isEmpty {
            let rows = stride(from: 0, to: chars.count, by: 9).map {
                Array(chars[$0..<min($0 + 9, chars.count)])
            }
            let tileSize = TypeScale.markTileSize(large: large, on: canvas) + (padScale == .expansive ? (large ? 6 : 4) : 0)

            VStack(spacing: large ? 6 : 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: large ? 6 : 4) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, mark in
                            markTile(mark, size: tileSize)
                        }
                    }
                }
            }
            .accessibilityLabel("Result grid")
        }
    }

    @ViewBuilder
    private func markTile(_ mark: Character, size: CGFloat) -> some View {
        switch mark {
        case "g":
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(SetDailyTheme.markGreen)
                .frame(width: size, height: size)
        case "y":
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(SetDailyTheme.markYellow)
                .frame(width: size, height: size)
        case "r":
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(SetDailyTheme.markRed)
                .frame(width: size, height: size)
        case "h":
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(SetDailyTheme.markGreen)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        case "m":
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(SetDailyTheme.markRed)
                Image(systemName: "xmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        default:
            EmptyView()
        }
    }
}
