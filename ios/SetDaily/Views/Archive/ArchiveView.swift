import SwiftUI

/// Archive browser listing past closed days with Easy/Medium/Hard difficulty ratings and playable views.
public struct ArchiveView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    private let viewModel: ArchiveViewModel
    @State private var selectedDay: ArchiveDaySelection?
    @State private var listWidth: CGFloat = 0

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
                } else if PadDevice.isPad {
                    padList
                } else {
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(viewModel.rows) { row in
                                archiveDaySection(row)
                            }

                            if viewModel.hasMorePages {
                                loadMoreButton
                            }
                        }
                        .readableColumn()
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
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
                    Button("Done") { dismiss() }.padDismissShortcut()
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
                #if DEBUG
                if ScreenshotLaunch.has("-ScreenshotArchivePlay"), selectedDay == nil, let day = viewModel.rows.first?.puzzle {
                    selectedDay = ArchiveDaySelection(kind: day.kind, number: day.number, date: day.date)
                }
                #endif
            }
        }
        .scalesTextToCanvas()
    }

    private var loadMoreButton: some View {
        Button {
            Task { await viewModel.loadNextPage(appState: appState) }
        } label: {
            if viewModel.isLoadingMore {
                ProgressView()
            } else {
                Text("Load Older Days")
            }
        }
        .secondaryActionStyle()
        .padding(.vertical, 8)
    }

    /// Two columns of days when the iPad sheet is wide enough for them.
    private var padList: some View {
        let columns = ScreenLayout.archiveColumns(forWidth: listWidth)
        let grid = Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: columns)

        return ScrollView {
            VStack(spacing: 24) {
                LazyVGrid(columns: grid, alignment: .center, spacing: 24) {
                    ForEach(viewModel.rows) { row in
                        archiveDaySection(row)
                    }
                }
                if viewModel.hasMorePages {
                    loadMoreButton
                }
            }
            .readableColumn(maxWidth: columns == 2 ? 1120 : 640)
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
        .refreshable {
            await viewModel.loadFirstPage(appState: appState)
        }
    }

    private func archiveDaySection(_ row: ArchiveRowItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(TimeFormatting.shortDateLabel(row.date))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(SetDailyTheme.secondaryText)
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                if let puzzle = row.puzzle {
                    dayRow(puzzle)
                }
                if row.puzzle != nil && row.daily != nil {
                    Divider()
                        .padding(.leading, 16)
                }
                if let daily = row.daily {
                    dayRow(daily)
                }
            }
            .surface(padding: 0, cornerRadius: 14)
        }
    }

    /// One archived game: its name, then how the day rated and the player's time.
    private func dayRow(_ summary: ArchiveDaySummary) -> some View {
        Button {
            selectedDay = ArchiveDaySelection(kind: summary.kind, number: summary.number, date: summary.date)
        } label: {
            HStack(spacing: 10) {
                Text("\(summary.kind.displayName) #\(summary.number)")
                    .font(.body)
                    .foregroundStyle(SetDailyTheme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let difficulty = summary.stats?.difficulty {
                    DifficultyBadgeView(difficulty: difficulty)
                }

                if let elapsed = summary.playedElapsedMs {
                    Text(TimeFormatting.formatTime(elapsed))
                        .font(.body.weight(.medium).monospacedDigit())
                        .foregroundStyle(SetDailyTheme.primaryText)
                }

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(SetDailyTheme.secondaryText.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

public struct ArchiveDaySelection: Hashable, Identifiable {
    public var id: String { "\(kind.rawValue)-\(number)" }
    public let kind: DailyKind
    public let number: Int
    public let date: String
}
