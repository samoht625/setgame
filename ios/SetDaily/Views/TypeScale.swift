import SwiftUI
import UIKit

/// How much room the window gives the interface. `roomy` is the unfolded
/// iPhone Duo and iPad; every regular iPhone, in either orientation, and every
/// narrow Split View column is `compact`.
public enum CanvasClass: Sendable {
    case compact
    case roomy
}

/// Pure type-sizing rules. Text sized for a phone reads small beside the large
/// cards and wide columns of an unfolded canvas, so a roomy canvas steps every
/// text style up and uses larger fixed sizes.
public enum TypeScale {
    /// Both sides of the window must reach this for the canvas to count as roomy.
    public static let roomyMinimumSide: CGFloat = 600
    /// Dynamic Type steps added on a roomy canvas: body text goes from 17 to 21 pt
    /// at the default setting.
    public static let roomyDynamicTypeSteps = 2
    /// A roomy window at least this wide has room for larger tab labels. The tab
    /// bar sits centred in the top bar, between the wordmark and three toolbar
    /// buttons. On the unfolded iPhone Duo in portrait (669 pt) the bar is already
    /// full, and larger labels push two of the buttons into an overflow menu.
    public static let tabBarMinimumWidthForLargerLabels: CGFloat = 740

    public static func canvasClass(for windowSize: CGSize) -> CanvasClass {
        min(windowSize.width, windowSize.height) >= roomyMinimumSide ? .roomy : .compact
    }

    /// Dynamic Type steps added to the system tab bar's labels.
    public static func tabBarDynamicTypeSteps(for windowSize: CGSize) -> Int {
        canvasClass(for: windowSize) == .roomy && windowSize.width >= tabBarMinimumWidthForLargerLabels ? 1 : 0
    }

    /// The text size to draw with: the player's own setting on a compact canvas,
    /// stepped up on a roomy one. Accessibility sizes are left as the player set them.
    public static func dynamicTypeSize(_ size: DynamicTypeSize, on canvas: CanvasClass) -> DynamicTypeSize {
        dynamicTypeSize(size, steppedUpBy: canvas == .roomy ? roomyDynamicTypeSteps : 0)
    }

    /// A 13-inch iPad adds one more step, without crossing into the accessibility sizes for it.
    static func dynamicTypeSize(_ size: DynamicTypeSize, on canvas: CanvasClass, padScale: PadScale) -> DynamicTypeSize {
        let scaled = dynamicTypeSize(size, on: canvas)
        guard padScale == .expansive, canvas == .roomy, scaled < .xxxLarge else { return scaled }
        return dynamicTypeSize(scaled, steppedUpBy: 1)
    }

    public static func dynamicTypeSize(_ size: DynamicTypeSize, steppedUpBy steps: Int) -> DynamicTypeSize {
        guard steps > 0, !size.isAccessibilitySize else { return size }
        let sizes = DynamicTypeSize.allCases
        guard let index = sizes.firstIndex(of: size) else { return size }
        return min(sizes[min(index + steps, sizes.count - 1)], .accessibility1)
    }

    /// Name of the game at the top of a start screen.
    public static func screenTitle(on canvas: CanvasClass) -> Font {
        (canvas == .roomy ? Font.title : Font.title2).weight(.bold)
    }

    /// The running clock during play.
    public static func hudTimer(on canvas: CanvasClass) -> Font {
        .system(canvas == .roomy ? .title : .title2, design: .rounded).weight(.semibold).monospacedDigit()
    }

    /// Sets found, or cards left, beside the clock.
    public static func hudProgress(on canvas: CanvasClass) -> Font {
        .system(canvas == .roomy ? .body : .subheadline, design: .rounded).weight(.medium).monospacedDigit()
    }

    /// The finishing time at the top of every results screen.
    public static func resultTimeSize(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 76 : 56
    }

    public static func wordmarkSize(on canvas: CanvasClass) -> CGFloat {
        canvas == .roomy ? 22 : 19
    }

    /// Side of one square in the result grid.
    public static func markTileSize(large: Bool, on canvas: CanvasClass) -> CGFloat {
        switch (large, canvas) {
        case (true, .roomy): return 28
        case (true, .compact): return 22
        case (false, .roomy): return 18
        case (false, .compact): return 14
        }
    }
}

public extension TypeScale {
    /// Label size of segmented controls on a roomy canvas; `nil` keeps the system's.
    static func segmentedControlLabelSize(on canvas: CanvasClass) -> CGFloat? {
        canvas == .roomy ? 16 : nil
    }

    /// Segmented controls are drawn by UIKit and ignore the SwiftUI text size, so
    /// their label font is set through the appearance proxy. It reaches controls
    /// created afterwards; `segmentedForCanvas()` recreates them when the canvas changes.
    @MainActor
    static func styleSegmentedControls(for canvas: CanvasClass) {
        let appearance = UISegmentedControl.appearance()
        guard let size = segmentedControlLabelSize(on: canvas) else {
            appearance.setTitleTextAttributes(nil, for: .normal)
            appearance.setTitleTextAttributes(nil, for: .selected)
            return
        }
        appearance.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: size, weight: .medium)], for: .normal)
        appearance.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: size, weight: .semibold)], for: .selected)
    }
}

private struct CanvasClassKey: EnvironmentKey {
    static let defaultValue: CanvasClass = .compact
}

private struct TabBarDynamicTypeStepsKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct PlayerDynamicTypeSizeKey: EnvironmentKey {
    static let defaultValue: DynamicTypeSize? = nil
}

public extension EnvironmentValues {
    var canvasClass: CanvasClass {
        get { self[CanvasClassKey.self] }
        set { self[CanvasClassKey.self] = newValue }
    }

    var tabBarDynamicTypeSteps: Int {
        get { self[TabBarDynamicTypeStepsKey.self] }
        set { self[TabBarDynamicTypeStepsKey.self] = newValue }
    }

    /// The text size the player chose, inside a screen whose text was stepped up.
    var playerDynamicTypeSize: DynamicTypeSize? {
        get { self[PlayerDynamicTypeSizeKey.self] }
        set { self[PlayerDynamicTypeSizeKey.self] = newValue }
    }
}

private struct CanvasReading: Equatable {
    var canvas: CanvasClass = .compact
    var tabBarSteps = 0
    var padScale = PadScale.none
}

/// Measures the whole window, safe areas included, and hands its canvas class
/// to everything inside, sheets too.
private struct CanvasMeasuring: ViewModifier {
    @State private var reading = CanvasReading()

    func body(content: Content) -> some View {
        content
            .environment(\.canvasClass, reading.canvas)
            .environment(\.tabBarDynamicTypeSteps, reading.tabBarSteps)
            .environment(\.padScale, reading.padScale)
            .onGeometryChange(for: CanvasReading.self) { proxy in
                let insets = proxy.safeAreaInsets
                let window = CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                )
                return CanvasReading(
                    canvas: TypeScale.canvasClass(for: window),
                    tabBarSteps: TypeScale.tabBarDynamicTypeSteps(for: window),
                    padScale: PadScale.scale(for: window, isPad: PadDevice.isPad)
                )
            } action: { next in
                TypeScale.styleSegmentedControls(for: next.canvas)
                reading = next
            }
    }
}

private struct CanvasTextScaling: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.playerDynamicTypeSize) private var playerSize
    @Environment(\.canvasClass) private var canvas
    @Environment(\.padScale) private var padScale

    func body(content: Content) -> some View {
        // Starting from the player's own size keeps a screen that is scaled twice,
        // such as a sheet opened from a scaled screen, from stepping up twice.
        let base = playerSize ?? dynamicTypeSize
        content
            .dynamicTypeSize(TypeScale.dynamicTypeSize(base, on: canvas, padScale: padScale))
            .environment(\.playerDynamicTypeSize, base)
    }
}

private struct CanvasTabBarScaling: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.tabBarDynamicTypeSteps) private var steps

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(TypeScale.dynamicTypeSize(dynamicTypeSize, steppedUpBy: steps))
            .environment(\.playerDynamicTypeSize, dynamicTypeSize)
    }
}

private struct CanvasSegmentedPicker: ViewModifier {
    @Environment(\.canvasClass) private var canvas

    func body(content: Content) -> some View {
        content
            .pickerStyle(.segmented)
            .controlSize(canvas == .roomy ? .large : .regular)
            .id(canvas)
    }
}

private struct PlayerTextSize: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.playerDynamicTypeSize) private var playerSize

    func body(content: Content) -> some View {
        content.dynamicTypeSize(playerSize ?? dynamicTypeSize)
    }
}

public extension View {
    /// Tells everything inside which canvas class the window is. Apply once, at the root.
    func measuresCanvas() -> some View {
        modifier(CanvasMeasuring())
    }

    /// Steps the text inside up on a roomy canvas. Apply to each tab's screen and
    /// to the root of every sheet, which does not inherit the text size of the
    /// screen that opened it. The tab view itself takes `scalesTabBarToCanvas()`:
    /// the system tab bar has room for a smaller step, and only in a wide window.
    func scalesTextToCanvas() -> some View {
        modifier(CanvasTextScaling())
    }

    /// Steps the system tab bar's labels up where the top bar has room. Apply to the
    /// tab view; the screens inside still take their own step from the player's size.
    func scalesTabBarToCanvas() -> some View {
        modifier(CanvasTabBarScaling())
    }

    /// Segmented picker style with a taller control and larger labels on a roomy canvas.
    func segmentedForCanvas() -> some View {
        modifier(CanvasSegmentedPicker())
    }

    /// Opts a control inside a scaled screen out of the step up, for navigation
    /// bar buttons, which share the top bar with the tab bar.
    func keepsPlayerTextSize() -> some View {
        modifier(PlayerTextSize())
    }
}
