import RideCore
import SwiftUI

/// The one screen. For now it only shows an empty clock.
struct RideView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(clockText(seconds: 0))
                .font(.system(size: 72, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("Not recording")
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    RideView()
}
