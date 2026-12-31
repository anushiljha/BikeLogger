import Persistence
import RideCore
import SwiftUI

/// Every ride on this phone, newest first.
struct RidesView: View {
    let rides: [PastRide]
    /// How far this week's rides went on roads you had never ridden.
    let newMeters: Double
    let problem: String?
    let rename: (PastRide, String) throws -> Void

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let problem {
                        Text(problem).font(.reading).foregroundStyle(Color(.warn))
                    }
                    if !rides.isEmpty {
                        Text(thisWeek).font(.reading).foregroundStyle(Color(.inkSoft))
                    }
                    ForEach(rides) { ride in
                        NavigationLink {
                            RideSummary(ride: ride) { try rename(ride, $0) }
                                .navigationTitle(Text(ride.startDate, format: .dateTime.weekday().month().day().hour().minute()))
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            row(for: ride)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                // In line with the title.
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .overlay {
                if rides.isEmpty && problem == nil {
                    Text("No rides yet").font(.reading).foregroundStyle(Color(.inkSoft))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(.page))
            .navigationTitle("Rides")
        }
    }

    private var thisWeek: String {
        let count = rides.count { $0.isThisWeek && $0.track.isRealRide }
        guard count > 0 else { return "No rides yet this week" }
        return "\(count) this week, \(milesText(newMeters)) miles on new roads"
    }

    private func row(for ride: PastRide) -> some View {
        HStack(spacing: 18) {
            RouteThumbnail(ride: ride).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 0) {
                Text(ride.title).font(.strong).foregroundStyle(Color(.ink))
                line(for: ride).font(.reading).foregroundStyle(Color(.inkSoft)).monospacedDigit()
            }
        }
        .padding(.vertical, 17)
    }

    private func line(for ride: PastRide) -> Text {
        if ride.gpsCount == 0 { return Text("No GPS was recorded").foregroundStyle(Color(.warn)) }
        let miles = "\(milesText(ride.track.meters)) miles"
        if ride.coverage.gaps.isEmpty { return Text("\(miles), \(clockText(seconds: ride.coverage.recorded / 1000))") }
        let missing = Text("\(lengthText(ride.coverage.lost, width: .abbreviated)) missing").foregroundStyle(Color(.warn))
        return Text("\(miles), \(missing)")
    }
}

nonisolated extension PastRide {
    var startDate: Date { Date(timeIntervalSince1970: Double(coverage.start) / 1000) }

    var isThisWeek: Bool { Calendar.current.isDate(startDate, equalTo: .now, toGranularity: .weekOfYear) }

    /// Its name, or else "Tuesday evening". Past a week, that could be any Tuesday, so it's
    /// "December 23, evening".
    var title: String {
        if let name { return name }
        let calendar = Calendar.current, part = partOfDay(hour: calendar.component(.hour, from: startDate))
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: startDate), to: calendar.startOfDay(for: .now)
        ).day ?? 0
        return days < 7
            ? "\(startDate.formatted(.dateTime.weekday(.wide))) \(part)"
            : "\(startDate.formatted(.dateTime.month(.wide).day())), \(part)"
    }
}
