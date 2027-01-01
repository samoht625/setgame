import SwiftUI

/// Exact `258:167` vector SwiftUI port of `app/javascript/components/CardFace.tsx`.
/// Renders point-symmetric Squiggle, Diamond, and Oval paths with Solid, 8-line clipped Stripe, and Open shadings.
public struct CardFaceView: View {
    public static let aspectRatio: CGFloat = 258.0 / 167.0

    public let cardId: Int
    public var decorative: Bool = false

    private static let viewWidth: CGFloat = 258.0
    private static let viewHeight: CGFloat = 167.0
    private static let shapeSpacing: [CGFloat] = [66.0, 72.0, 72.0]
    private static let outlineWidth: [CGFloat] = [6.0, 4.5, 6.0]
    private static let stripeYs: [CGFloat] = [-42, -30, -18, -6, 6, 18, 30, 42]

    public init(cardId: Int, decorative: Bool = false) {
        self.cardId = cardId
        self.decorative = decorative
    }

    public var body: some View {
        let attrs = SetRules.attributes(for: cardId)
        let ink = SetDailyTheme.inkColor(for: attrs.color)

        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }

            let scale = min(size.width / Self.viewWidth, size.height / Self.viewHeight)
            let offsetX = (size.width - Self.viewWidth * scale) / 2.0
            let offsetY = (size.height - Self.viewHeight * scale) / 2.0

            let spacing = Self.shapeSpacing[attrs.shape.rawValue]
            let strokeWidth = max(0.85, Self.outlineWidth[attrs.shading.rawValue] * scale)
            let stripeStrokeWidth = max(0.7, 3.5 * scale)
            let outlineStyle = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)

            for index in 0..<attrs.count {
                let cx = 129.0 + (CGFloat(index) - CGFloat(attrs.number) / 2.0) * spacing
                let cy: CGFloat = 83.5

                let transform = CGAffineTransform(translationX: offsetX + cx * scale, y: offsetY + cy * scale)
                    .scaledBy(x: scale, y: scale)

                let basePath = Self.symbolPath(for: attrs.shape)
                let transformedPath = basePath.applying(transform)

                switch attrs.shading {
                case .solid:
                    context.fill(transformedPath, with: .color(ink))
                    context.stroke(transformedPath, with: .color(ink), style: outlineStyle)

                case .striped:
                    context.drawLayer { layer in
                        layer.clip(to: transformedPath)
                        var stripes = Path()
                        for y in Self.stripeYs {
                            stripes.move(to: CGPoint(x: -32, y: y))
                            stripes.addLine(to: CGPoint(x: 32, y: y))
                        }
                        let transformedStripes = stripes.applying(transform)
                        layer.stroke(
                            transformedStripes,
                            with: .color(ink),
                            style: StrokeStyle(lineWidth: stripeStrokeWidth, lineCap: .butt, lineJoin: .miter)
                        )
                    }
                    context.stroke(transformedPath, with: .color(ink), style: outlineStyle)

                case .open:
                    context.stroke(transformedPath, with: .color(ink), style: outlineStyle)
                }
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .background(SetDailyTheme.cardFaceBackground)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(decorative)
        .accessibilityLabel(decorative ? "" : SetRules.describeCard(cardId))
    }

    /// Returns the local-coordinate `Path` centered at `(0, 0)`, matching `CardFace.tsx` `<defs>`.
    public static func symbolPath(for shape: CardAttributes.CardShape) -> Path {
        switch shape {
        case .squiggle:
            var path = Path()
            path.move(to: CGPoint(x: -8, y: -52.25))
            path.addCurve(
                to: CGPoint(x: 23, y: -20.75),
                control1: CGPoint(x: 10, y: -52.25),
                control2: CGPoint(x: 23, y: -40.25)
            )
            path.addCurve(
                to: CGPoint(x: 14.25, y: 14.75),
                control1: CGPoint(x: 23, y: -5.5),
                control2: CGPoint(x: 14.25, y: 4.5)
            )
            path.addCurve(
                to: CGPoint(x: 25, y: 42.5),
                control1: CGPoint(x: 14.25, y: 27),
                control2: CGPoint(x: 25, y: 36.25)
            )
            path.addCurve(
                to: CGPoint(x: 8, y: 52.25),
                control1: CGPoint(x: 25, y: 48.75),
                control2: CGPoint(x: 16, y: 52.25)
            )
            path.addCurve(
                to: CGPoint(x: -23, y: 20.75),
                control1: CGPoint(x: -10, y: 52.25),
                control2: CGPoint(x: -23, y: 40.25)
            )
            path.addCurve(
                to: CGPoint(x: -14.25, y: -14.75),
                control1: CGPoint(x: -23, y: 5.5),
                control2: CGPoint(x: -14.25, y: -4.5)
            )
            path.addCurve(
                to: CGPoint(x: -25, y: -42.5),
                control1: CGPoint(x: -14.25, y: -27),
                control2: CGPoint(x: -25, y: -36.25)
            )
            path.addCurve(
                to: CGPoint(x: -8, y: -52.25),
                control1: CGPoint(x: -25, y: -48.75),
                control2: CGPoint(x: -16, y: -52.25)
            )
            path.closeSubpath()
            return path

        case .diamond:
            var path = Path()
            path.move(to: CGPoint(x: 0, y: -59))
            path.addLine(to: CGPoint(x: 28, y: 0))
            path.addLine(to: CGPoint(x: 0, y: 59))
            path.addLine(to: CGPoint(x: -28, y: 0))
            path.closeSubpath()
            return path

        case .oval:
            return Path(
                roundedRect: CGRect(x: -26.5, y: -55, width: 53, height: 110),
                cornerRadius: 26.5
            )
        }
    }
}

public enum CardHighlightState: Equatable, Sendable {
    case normal
    case selected
    case completed
    case found
    case rejected
}

/// Interactive Set card tile with spring selection, auto-complete glow, and shake rejection animation.
public struct SetCardButton: View {
    public let cardId: Int
    public let highlight: CardHighlightState
    public let isDisabled: Bool
    public let cornerRadius: CGFloat
    public let onTap: () -> Void

    /// Thicker rings for the large cards of an iPad board.
    var ringScale: CGFloat = 1
    var showsHover = false
    var keyHint: Character? = nil

    @State private var shakeTrigger: CGFloat = 0
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        cardId: Int,
        highlight: CardHighlightState,
        isDisabled: Bool = false,
        cornerRadius: CGFloat = 12,
        onTap: @escaping () -> Void
    ) {
        self.cardId = cardId
        self.highlight = highlight
        self.isDisabled = isDisabled
        self.cornerRadius = cornerRadius
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            CardFaceView(cardId: cardId, decorative: true)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                )
                .overlay(alignment: .topLeading) {
                    if let keyHint {
                        Text(String(keyHint).uppercased())
                            .font(.system(size: max(12, cornerRadius * 0.65), weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(white: 0.35))
                            .padding(.leading, cornerRadius * 0.6 + 2)
                            .padding(.top, cornerRadius * 0.4 + 1)
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: highlight == .completed ? 0 : 2)
                .scaleEffect(highlight == .completed ? 1.03 : (isHovering && !reduceMotion ? 1.02 : 1.0))
                .modifier(ShakeEffect(animatableData: shakeTrigger))
        }
        .buttonStyle(CardPressButtonStyle())
        .disabled(isDisabled)
        .onHover { hovering in
            guard showsHover else { return }
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .accessibilityLabel(SetRules.describeCard(cardId))
        .accessibilityAddTraits(highlight == .selected ? .isSelected : [])
        .onChange(of: highlight) { _, newValue in
            if newValue == .rejected {
                withAnimation(.easeInOut(duration: 0.32)) {
                    shakeTrigger += 1
                }
            }
        }
    }

    private var isHovering: Bool { showsHover && isHovered && !isDisabled }

    private var borderColor: Color {
        switch highlight {
        case .normal: return isHovering ? SetDailyTheme.selectionRing.opacity(0.45) : SetDailyTheme.cardBorder
        case .selected: return SetDailyTheme.selectionRing
        case .completed: return SetDailyTheme.autoCompleteRing
        case .found: return SetDailyTheme.foundRing
        case .rejected: return SetDailyTheme.errorRing
        }
    }

    private var borderWidth: CGFloat {
        switch highlight {
        case .normal: return isHovering ? 2 : 1
        case .selected: return 3 * ringScale
        case .completed: return 3.5 * ringScale
        case .found: return 3 * ringScale
        case .rejected: return 3 * ringScale
        }
    }

    private var shadowColor: Color {
        switch highlight {
        case .completed: return SetDailyTheme.autoCompleteRing.opacity(0.45)
        case .selected: return Color.black.opacity(0.12)
        default: return Color.black.opacity(isHovering ? 0.14 : 0.05)
        }
    }

    private var shadowRadius: CGFloat {
        switch highlight {
        case .completed: return 8
        case .selected: return 4
        default: return isHovering ? 6 : 2
        }
    }
}

private struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(animatableData * .pi * 4) * 5
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}
