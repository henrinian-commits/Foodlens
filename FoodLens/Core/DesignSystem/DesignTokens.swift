import SwiftUI
import UIKit

enum DesignTokens {
    enum Spacing {
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let standard: CGFloat = 16
        static let large: CGFloat = 24
        static let xLarge: CGFloat = 32
    }

    enum Radius {
        static let card: CGFloat = 20
        static let control: CGFloat = 12
    }

    enum Color {
        static let accent = adaptive(
            light: UIColor(red: 0.08, green: 0.48, blue: 0.30, alpha: 1),
            dark: UIColor(red: 0.30, green: 0.78, blue: 0.52, alpha: 1)
        )
        static let surface = SwiftUI.Color(uiColor: .secondarySystemGroupedBackground)
        static let border = SwiftUI.Color(uiColor: .separator).opacity(0.22)
        static let carbohydrate = adaptive(
            light: UIColor(red: 0.80, green: 0.48, blue: 0.08, alpha: 1),
            dark: UIColor(red: 0.98, green: 0.69, blue: 0.28, alpha: 1)
        )
        static let protein = adaptive(
            light: UIColor(red: 0.02, green: 0.48, blue: 0.50, alpha: 1),
            dark: UIColor(red: 0.25, green: 0.78, blue: 0.78, alpha: 1)
        )
        static let fat = adaptive(
            light: UIColor(red: 0.78, green: 0.28, blue: 0.22, alpha: 1),
            dark: UIColor(red: 1.00, green: 0.51, blue: 0.43, alpha: 1)
        )

        private static func adaptive(light: UIColor, dark: UIColor) -> SwiftUI.Color {
            SwiftUI.Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? dark : light
            })
        }
    }
}

