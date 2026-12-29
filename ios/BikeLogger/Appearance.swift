import UIKit

/// Light, dark, or whatever the iPhone is set to.
nonisolated enum Appearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    /// Goes on the window, so alerts and sheets follow it too. SwiftUI's own way,
    /// `preferredColorScheme`, has had trouble going back to the iPhone's setting.
    @MainActor func apply() {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
