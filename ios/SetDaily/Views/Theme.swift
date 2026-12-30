import SwiftUI
import UIKit

public enum SetDailyTheme {
    // Brand ink colors — exact match to CardFace.tsx & script/og_image.cjs
    public static let setRed = Color(hex: 0xEA1C2D)
    public static let setPurple = Color(hex: 0x613394)
    public static let setGreen = Color(hex: 0x009B4D)

    // Light & Dark adaptive colors
    // Light: #f5f5f5 bg, #ffffff cards, #171717 text
    // Dark:  #111214 bg, #f1f0ec warm-white cards, #f5f5f5 text
    public static let pageBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x111214) : UIColor(hex: 0xF5F5F5)
    })

    public static let cardFaceBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xF1F0EC) : UIColor(hex: 0xFFFFFF)
    })

    public static let surfaceBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x1B1C20) : UIColor(hex: 0xFFFFFF)
    })

    public static let elevatedSurface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x24262B) : UIColor(hex: 0xF0F0F0)
    })

    public static let primaryText = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xF5F5F5) : UIColor(hex: 0x171717)
    })

    public static let secondaryText = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xA3A3A3) : UIColor(hex: 0x525252)
    })

    public static let subtleBorder = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1.0, alpha: 0.14) : UIColor(hex: 0xE5E5E5)
    })

    public static let cardBorder = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1.0, alpha: 0.25) : UIColor(hex: 0xE5E5E5)
    })

    public static let selectionRing = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xFCD34D) : UIColor(hex: 0x171717)
    })

    public static let autoCompleteRing = Color(hex: 0xF59E0B)
    public static let foundRing = Color(hex: 0x059669)
    public static let errorRing = Color(hex: 0xE11D48)

    public static let markGreen = Color(hex: 0x22A55A)
    public static let markYellow = Color(hex: 0xE8B62C)
    public static let markRed = Color(hex: 0xE0453A)

    public static let replayMe = Color(hex: 0xF59E0B)
    public static let replayThem = Color(hex: 0x0284C7)

    public static func inkColor(for color: CardAttributes.CardColor) -> Color {
        switch color {
        case .red: return setRed
        case .purple: return setPurple
        case .green: return setGreen
        }
    }

    // Difficulty rating — exact match to .difficulty-meter and .difficulty-pill in
    // application.tailwind.css: a neutral pill whose meter carries the colour.
    public static func difficultyColor(_ difficulty: DayDifficulty) -> Color {
        switch difficulty {
        case .easy: return adaptive(light: UIColor(hex: 0x059669), dark: UIColor(hex: 0x34D399))
        case .medium: return adaptive(light: UIColor(hex: 0xD97706), dark: UIColor(hex: 0xFBBF24))
        case .hard: return adaptive(light: UIColor(hex: 0xE11D48), dark: UIColor(hex: 0xFB7185))
        }
    }

    public static let difficultyMeterOff = adaptive(
        light: UIColor(hex: 0x171717, alpha: 0.16),
        dark: UIColor(white: 1.0, alpha: 0.22)
    )

    public static let difficultyPillText = adaptive(light: UIColor(hex: 0x404040), dark: UIColor(hex: 0xE5E5E5))

    public static let difficultyPillBorder = adaptive(
        light: UIColor(hex: 0x171717, alpha: 0.12),
        dark: UIColor(white: 1.0, alpha: 0.18)
    )

    public static let difficultyPillFill = adaptive(
        light: UIColor(white: 1.0, alpha: 0.7),
        dark: UIColor(white: 1.0, alpha: 0.06)
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

public extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
