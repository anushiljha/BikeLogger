import Persistence
import RideCore
import SwiftUI

/// One ride: whether anything is missing, where it went, and its numbers.
struct RideSummary: View {
    let ride: PastRide
    let newRoads: NewRoads?
    let rename: (String) throws -> Void
    /// Only right after a ride. A past one has the back button.
    let done: (() -> Void)?
    @State private var name: String
    @State private var typedName = ""
    @State private var isNaming = false
    @State private var problem: String?

    init(ride: PastRide, newRoads: NewRoads?, rename: @escaping (String) throws -> Void, done: (() -> Void)? = nil) {
        self.ride = ride
        self.newRoads = newRoads
        self.rename = rename
        self.done = done
        _name = State(initialValue: ride.name ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            words
            RoutePicture(ride: ride, newRoads: newRoads).padding(.horizontal, -24)
            if let newRoads, newRoads.meters > 0 { NewRoadsLine(meters: newRoads.meters) }
            numbers
            HStack(spacing: 12) {
                nameSign
                Spacer(minLength: 0)
                if let done { doneSign(done) }
            }
        }
        .foregroundStyle(Color(.ink))
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.page))
        .alert("Name this route", isPresented: $isNaming) {
            TextField("Lake loop", text: $typedName)
            Button("Save") { save(typedName.trimmingCharacters(in: .whitespacesAndNewlines)) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Words

    private var words: some View {
        let isWhole = ride.coverage.gaps.isEmpty && ride.gpsCount > 0
        return VStack(alignment: .leading, spacing: 4) {
            Text(verdict)
                .font(.heading)
                .foregroundStyle(isWhole ? Color(.ink) : Color(.warn))
            Text(proof).font(.reading).foregroundStyle(Color(.inkSoft))
            if let problem {
                Text(problem).font(.reading).foregroundStyle(Color(.warn))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var verdict: String {
        if ride.gpsCount == 0 { return "No GPS was recorded" }
        return ride.coverage.gaps.isEmpty ? "Nothing missing" : "\(lengthText(ride.coverage.lost)) missing"
    }

    private var proof: String {
        let coverage = ride.coverage, recorded = clockText(seconds: coverage.recorded / 1000)
        let saved = coverage.gaps.isEmpty ? "All \(recorded) was saved" : "The other \(recorded) was saved"
        let longest = coverage.gaps.isEmpty
            ? "No gap was over a second." : "The longest gap was \(lengthText(coverage.longestGap))."
        if ride.gpsCount == 0 { return "\(saved), but not where you were. \(longest)" }
        return "\(saved), with \(ride.gpsCount.formatted()) GPS fixes. \(longest)"
    }

    // MARK: Numbers

    private var numbers: some View {
        HStack(alignment: .bottom, spacing: 16) {
            BigNumber(value: milesText(ride.track.meters), unit: "miles")
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                SmallNumber(value: clockText(seconds: ride.coverage.recorded / 1000), unit: "recorded")
                SmallNumber(value: speed, unit: "mph moving")
            }
            .frame(width: 132, alignment: .leading)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private var speed: String {
        ride.track.movingSpeed.map {
            milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(1)))
        } ?? "–"
    }

    // MARK: Signs

    /// A street-name plate. Once it has a name, it's petrol.
    private var nameSign: some View {
        let isNamed = !name.isEmpty
        return Button {
            typedName = name
            isNaming = true
        } label: {
            Text(isNamed ? name : "Name this route")
                .font(.custom("FunnelSans-Bold", fixedSize: 18))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isNamed ? Color.white : Color(.ink))
                .padding(.horizontal, 18)
                .frame(minWidth: 176, minHeight: 72)
                .background {
                    RoundedRectangle(cornerRadius: 10).fill(isNamed ? Color(.plate) : Color(.card))
                    if !isNamed { RoundedRectangle(cornerRadius: 10).strokeBorder(Color(.ink), lineWidth: 3) }
                    RoundedRectangle(cornerRadius: 5).inset(by: 7)
                        .strokeBorder(isNamed ? Color.white.opacity(0.5) : Color(.ink).opacity(0.4), lineWidth: 1.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isNamed ? "\(name). Change the name" : "Name this route")
    }

    private func save(_ new: String) {
        guard new != name else { return }
        do {
            try rename(new)
            name = new
            problem = nil
        } catch {
            problem = "Couldn't save the name. \(error.localizedDescription)"
        }
    }

    private func doneSign(_ done: @escaping () -> Void) -> some View {
        Button(action: done) {
            HStack(spacing: 14) {
                RiderArrow().frame(width: 22, height: 23).scaleEffect(x: -1)
                Text("Done").font(.custom("FunnelDisplay-ExtraBold", fixedSize: 22))
            }
            .foregroundStyle(Color(.page))
            .padding(.leading, 40)
            .padding(.trailing, 30)
            .frame(height: 72)
            .background { DirectionSignPlate().scaleEffect(x: -1) }
            // A long name makes room for it, not the other way around.
            .fixedSize()
        }
        .buttonStyle(.plain)
    }
}

/// A road sign that points right, without its words.
private struct DirectionSignPlate: View {
    var body: some View {
        ZStack {
            DirectionSign().fill(.primary)
            DirectionSign().stroke(Color(.page).opacity(0.55), lineWidth: 2).padding(6)
        }
    }
}

/// Its shape.
private nonisolated struct DirectionSign: Shape {
    func path(in rect: CGRect) -> Path {
        let shoulder = rect.maxX - rect.height * 0.47
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: shoulder, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: shoulder, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ]
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            for (index, corner) in corners.enumerated() {
                path.addArc(tangent1End: corner, tangent2End: corners[(index + 1) % corners.count], radius: 12)
            }
            path.closeSubpath()
        }
    }
}

/// "8.7 seconds", "81 seconds" or "5 minutes, 12 seconds".
func lengthText(_ milliseconds: Int, width: Duration.UnitsFormatStyle.UnitWidth = .wide) -> String {
    let length = Duration.milliseconds(milliseconds)
    return switch milliseconds {
    case ..<10_000: length.formatted(.units(allowed: [.seconds], width: width, fractionalPart: .show(length: 1)))
    case ..<120_000: length.formatted(.units(allowed: [.seconds], width: width))
    default: length.formatted(.units(allowed: [.hours, .minutes, .seconds], width: width, maximumUnitCount: 2))
    }
}
