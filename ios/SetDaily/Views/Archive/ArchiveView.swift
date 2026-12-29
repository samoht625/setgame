import SwiftUI

/// Archive browser listing past closed days with Easy/Medium/Hard difficulty ratings and playable views.
public struct ArchiveView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    private let viewModel: ArchiveViewModel
    @State private var selectedDay: ArchiveDaySelection?

    public init(viewModel: ArchiveViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            Group {
                if viewModel.rows.isEmpty && viewModel.errorMessage == nil {
                    ArchiveSkeletonListView()
                } else if let error = viewModel.errorMessage, viewModel.rows.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: AppTab.archiveSystemImage)
                            .font(.largeTitle)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                        Text("Couldn’t load archive")
                            .font(.headline)
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                            .multilineTextAlignment(.center)
                        Button("Try Again") {
                            Task { await viewModel.loadFirstPage(appState: appState) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SetDailyTheme.setPurple)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(viewModel.rows) { row in
                                archiveRowCard(row)
                            }

                            if viewModel.hasMorePages {
                                Button {
                                    Task { await viewModel.loadNextPage(appState: appState) }
                                } label: {
                                    if viewModel.isLoadingMore {
                                        ProgressView()
                                    } else {
                                        Text("Load Older Days")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .padding(.vertical, 8)
                            }
                        }
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                        .padding(16)
                    }
                    .refreshable {
                        await viewModel.loadFirstPage(appState: appState)
                    }
                }
            }
            .background(SetDailyTheme.pageBackground)
            .navigationTitle("Archive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(item: $selectedDay) { selection in
                ArchiveDayView(kind: selection.kind, number: selection.number, date: selection.date, cache: viewModel.cache)
            }
            .task {
                if !viewModel.rows.isEmpty {
                    viewModel.prefetchRecentDays(appState: appState, rowCount: 5)
                }
                await viewModel.loadFirstPage(appState: appState)
                if !viewModel.rows.isEmpty {
                    viewModel.prefetchRecentDays(appState: appState, rowCount: 5)
                }
            }
        }
    }

    private func archiveRowCard(_ row: ArchiveRowItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(TimeFormatting.shortDateLabel(row.date))
                .font(.caption.weight(.semibold))
                .foregroundStyle(SetDailyTheme.secondaryText)

            HStack(spacing: 10) {
                if let puzzle = row.puzzle {
                    dayTile(puzzle)
                }
                if let daily = row.daily {
                    dayTile(daily)
                }
            }
        }
        .padding(14)
        .background(SetDailyTheme.surfaceBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SetDailyTheme.subtleBorder, lineWidth: 1)
        )
    }

    private func dayTile(_ summary: ArchiveDaySummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                selectedDay = ArchiveDaySelection(kind: summary.kind, number: summary.number, date: summary.date)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(summary.kind.displayName) #\(summary.number)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }

                    if let elapsed = summary.playedElapsedMs {
                        Label(TimeFormatting.formatTime(elapsed), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(SetDailyTheme.setGreen)
                    } else if let stats = summary.stats {
                        Text("Median \(TimeFormatting.formatTime(stats.medianMs)) · \(stats.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(SetDailyTheme.secondaryText)
                            .lineLimit(1)
                    } else {
                        Text("Play unranked")
                            .font(.caption)
                            .foregroundStyle(SetDailyTheme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let stats = summary.stats, stats.difficulty != nil {
                DifficultyPillView(
                    stats: stats,
                    kind: summary.kind,
                    title: "\(summary.kind.displayName) #\(summary.number)"
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SetDailyTheme.elevatedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

public struct ArchiveDaySelection: Hashable, Identifiable {
    public var id: String { "\(kind.rawValue)-\(number)" }
    public let kind: DailyKind
    public let number: Int
    public let date: String
}
