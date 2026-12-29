import Persistence
import RideCore
import SwiftUI

/// Every ride on this phone, newest first.
struct RidesView: View {
    let rides: [PastRide]
    let problem: String?

    var body: some View {
        NavigationStack {
            List {
                if let problem {
                    Text(problem)
                        .foregroundStyle(Color(.warn))
                        .listRowBackground(Color.clear)
                }
                ForEach(rides) { ride in
                    NavigationLink {
                        RideSummary(coverage: ride.coverage, gpsCount: ride.gpsCount)
                    } label: {
                        row(for: ride.coverage)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .overlay {
                if rides.isEmpty && problem == nil {
                    Text("No rides yet").foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(.page))
            .navigationTitle("Rides")
        }
    }

    private func row(for coverage: RideCoverage) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(coverage.startDate, format: .dateTime.weekday(.wide).month().day().hour().minute())
                .font(.headline)
            HStack(spacing: 12) {
                Text("\(clockText(seconds: coverage.recorded / 1000)) recorded").foregroundStyle(.secondary)
                if !coverage.gaps.isEmpty {
                    Text("\(secondsText(coverage.lost)) missing").foregroundStyle(Color(.warn))
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// How complete one ride is: in words, then the numbers that prove it.
struct RideSummary: View {
    let coverage: RideCoverage
    let gpsCount: Int

    var body: some View {
        List {
            Text(verdict)
                .font(.title2.bold())
                .foregroundStyle(isWhole ? AnyShapeStyle(.primary) : AnyShapeStyle(Color(.warn)))
                .listRowBackground(Color(.card))
            Group {
                LabeledContent("Recorded", value: clockText(seconds: coverage.recorded / 1000))
                LabeledContent("Whole ride", value: clockText(seconds: coverage.length / 1000))
                if !coverage.gaps.isEmpty {
                    LabeledContent("Gaps", value: coverage.gaps.count.formatted())
                    LabeledContent("Longest gap", value: secondsText(coverage.longestGap))
                }
                LabeledContent("GPS fixes", value: gpsCount.formatted())
            }
            .monospacedDigit()
            .listRowBackground(Color(.card))
        }
        .scrollContentBackground(.hidden)
        .background(Color(.page))
        .navigationTitle(Text(coverage.startDate, format: .dateTime.weekday().month().day().hour().minute()))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isWhole: Bool { coverage.gaps.isEmpty && gpsCount > 0 }

    private var verdict: String {
        if gpsCount == 0 { return "No GPS was recorded" }
        return isWhole ? "Nothing missing" : "\(secondsText(coverage.lost)) missing"
    }
}

/// "8.7 s"
private func secondsText(_ milliseconds: Int) -> String {
    "\((Double(milliseconds) / 1000).formatted(.number.precision(.fractionLength(1)))) s"
}

extension RideCoverage {
    var startDate: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
}
