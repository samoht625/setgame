import SwiftUI

/// Native How to Play sheet with live vector Set card examples.
public struct HowToPlaySheet: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Find sets of 3 cards where each of the four features — **number**, **color**, **shape**, and **shading** — is either **all the same** or **all different**.")
                        .font(.body)
                        .foregroundStyle(SetDailyTheme.primaryText)

                    exampleSection(
                        title: "Valid Set — All different",
                        subtitle: "1, 2, 3 · red, purple, green · squiggle, diamond, oval · solid, striped, open",
                        cards: [1, 41, 81],
                        isValid: true
                    )

                    exampleSection(
                        title: "Valid Set — Same shape & shading",
                        subtitle: "All solid squiggles · 1, 2, 3 · red, purple, green",
                        cards: [1, 5, 9],
                        isValid: true
                    )

                    exampleSection(
                        title: "Not a Set — Two the same, one different",
                        subtitle: "Two reds and one purple breaks the rule for color.",
                        cards: [1, 2, 6],
                        isValid: false
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Game Modes")
                            .font(.headline)
                            .foregroundStyle(SetDailyTheme.primaryText)
                        modeRow(icon: AppTab.puzzle.systemImage, name: "Puzzle", detail: "12 cards holding exactly 6 sets. One daily ranked try.")
                        modeRow(icon: AppTab.daily.systemImage, name: "Daily Deal", detail: "Full 81-card deck with the same seeded deal for everyone each day, plus claim-by-claim Replay Compare.")
                        modeRow(icon: AppTab.practice.systemImage, name: "Practice", detail: "Unlimited timed 81-card solo games with personal bests and period leaderboards.")
                        modeRow(icon: AppTab.archiveSystemImage, name: "Archive", detail: "Play past closed days anytime as unranked practice.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface()

                    if PadDevice.isPad {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Keyboard")
                                .font(.headline)
                                .foregroundStyle(SetDailyTheme.primaryText)
                            modeRow(icon: "keyboard", name: "Pick cards", detail: "Press a number or letter key to show each card’s key, then type three keys to claim a set. Esc clears your picks.")
                            modeRow(icon: "command", name: "Get around", detail: "Return starts a game. ⌘1, ⌘2 and ⌘3 switch modes, ⇧⌘A opens the Archive, and ⌘, opens Settings.")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surface()
                    }
                }
                .readableColumn()
                .padding(20)
            }
            .background(SetDailyTheme.pageBackground)
            .navigationTitle("How to Play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.padDismissShortcut()
                }
            }
        }
        .scalesTextToCanvas()
    }

    private func exampleSection(title: String, subtitle: String, cards: [Int], isValid: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: isValid ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(isValid ? SetDailyTheme.setGreen : SetDailyTheme.setRed)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
            }

            HStack(spacing: 10) {
                ForEach(cards, id: \.self) { cardId in
                    CardFaceView(cardId: cardId)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(SetDailyTheme.cardBorder, lineWidth: 1)
                        )
                }
            }
            .frame(maxWidth: 380)

            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(SetDailyTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private func modeRow(icon: String, name: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .environment(\.symbolVariants, .none)
                .foregroundStyle(SetDailyTheme.setPurple)
                .frame(width: 22)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.primaryText)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(SetDailyTheme.secondaryText)
            }
        }
    }
}
