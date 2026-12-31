import SwiftUI
import UIKit

/// The Funnel typeface off the bike, where text grows with the size set on the iPhone. The ride
/// screen and the signs have fixed sizes.
extension Font {
    static let heading = Font.custom("FunnelDisplay-ExtraBold", size: 28, relativeTo: .title)
    static let sign = Font.custom("FunnelDisplay-ExtraBold", size: 22, relativeTo: .title2)
    static let strong = Font.custom("FunnelSans-Bold", size: 18, relativeTo: .body)
    static let reading = Font.custom("FunnelSans-SemiBold", size: 18, relativeTo: .body)
}

/// Titles are drawn by iOS, and SwiftUI has no way to pick their typeface.
func useFunnelInTitles() {
    guard let large = UIFont(name: "FunnelDisplay-ExtraBold", size: 28), let small = UIFont(name: "FunnelSans-Bold", size: 17)
    else { return }
    UINavigationBar.appearance().largeTitleTextAttributes = [
        .font: UIFontMetrics(forTextStyle: .title1).scaledFont(for: large),
    ]
    UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small)]
}
