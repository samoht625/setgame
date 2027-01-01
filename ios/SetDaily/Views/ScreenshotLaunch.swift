#if DEBUG
import SwiftUI
import UIKit

/// Debug-only launch arguments used by `ios/scripts/capture_screenshots.py`.
enum ScreenshotLaunch {
    private static let args = ProcessInfo.processInfo.arguments

    static func has(_ flag: String) -> Bool { args.contains(flag) }

    static func value(_ flag: String) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    /// Two cards of a set that hasn't been found yet.
    static func picks(board: [Int], found: [[Int]] = []) -> [Int] {
        guard has("-ScreenshotPicks") else { return [] }
        let taken = Set(found.map { $0.sorted() })
        let open = SetRules.setsIn(board: board).filter { !taken.contains($0) }
        return Array((open.last ?? []).prefix(2))
    }

    /// `-ScreenshotWindow 600x900` draws the app in a window of that size.
    static var window: CGSize? {
        guard let parts = value("-ScreenshotWindow")?.split(separator: "x").compactMap({ Double($0) }),
              parts.count == 2 else { return nil }
        return CGSize(width: parts[0], height: parts[1])
    }

    @MainActor
    static func rotateIfAsked() {
        guard has("-ScreenshotLandscape"),
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
    }
}

struct ScreenshotFrame: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if let window = ScreenshotLaunch.window {
                ZStack {
                    Color(white: 0.3).ignoresSafeArea()
                    content
                        .frame(width: window.width, height: window.height)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            } else {
                content
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            ScreenshotLaunch.rotateIfAsked()
        }
    }
}
#endif
