import RideCore
import SwiftUI

/// The number to read at a glance.
struct BigNumber: View {
    let value, unit: String
    var colors = RideColors.normal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 144))
                .tracking(-4.3)
                .fixedSize(horizontal: false, vertical: true)
                // The digits are shorter than the line iOS sets them on.
                .frame(height: 112)
                .padding(.leading, -6)
            Caption(text: unit, colors: colors)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SmallNumber: View {
    let value, unit: String
    var colors = RideColors.normal

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 40))
                .tracking(-0.8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 42)
            Caption(text: unit, colors: colors)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Caption: View {
    let text: String
    let colors: RideColors

    var body: some View {
        Text(text)
            .font(.custom("FunnelSans-SemiBold", fixedSize: 18))
            .foregroundStyle(colors.inkSoft)
            .frame(height: 24)
    }
}

/// "4.9"
func milesText(_ meters: Double) -> String {
    miles(fromMeters: meters).formatted(.number.precision(.fractionLength(1)))
}
