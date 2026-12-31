import SwiftUI
import UIKit

/// How the app looks, the places you keep, what goes to your PC, and the rides on this phone.
struct SettingsView: View {
    let recorder: RideRecorder
    let sender: RideSender
    let home: HomeModel
    @Binding var appearance: Appearance
    /// About 1,300 hours of riding.
    private static let manyOnPC = 20_000_000_000
    @State private var picking: PlacePicker.Kind?
    @State private var askingForAddress = false
    @State private var typedAddress = ""
    @State private var alertCanSound: Bool?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color(.card))
                yourPlaces.listRowBackground(Color(.card))
                yourPC.listRowBackground(Color(.card))
                thisPhone.listRowBackground(Color(.card))
            }
            .scrollContentBackground(.hidden)
            .background(Color(.page))
            .navigationTitle("Settings")
        }
        .fullScreenCover(item: $picking) { PlacePicker(kind: $0, home: home) }
        .alert("Your PC's address", isPresented: $askingForAddress) {
            TextField("https://pc.example.ts.net/rides/", text: $typedAddress)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Connect") { Task { await sender.send(to: typedAddress) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every ride goes there by itself after you stop it.")
        }
        // Asked again when you come back from the iPhone's Settings.
        .task(id: scenePhase) { alertCanSound = await RecordingAlert.canSound() }
    }

    private var yourPlaces: some View {
        Section {
            Button { picking = .home } label: { opens("Home", home.places.home == nil ? "Not set" : "Set") }
                .swipeActions {
                    if home.places.home != nil { Button("Delete", role: .destructive) { home.places.home = nil } }
                }
            ForEach(home.places.others) { place in
                Button { picking = .other(place) } label: { opens(place.name, "") }
            }
            .onDelete { home.places.others.remove(atOffsets: $0) }
            if home.places.others.count < KeptPlaces.mostOthers {
                Button("Add a place", systemImage: "plus") { picking = .new }
            }
        } header: {
            Text("Your places")
        } footer: {
            Text("Pull the arrow out of Start ride, and they're on the map. They stay on this phone.")
        }
    }

    private var yourPC: some View {
        Section {
            LabeledContent("Rides", value: sender.allSent ? "All sent" : sender.isSending ? "Sending" : "Not checked")
            LabeledContent("Map", value: sender.hasLatestMap ? "Up to date" : sender.isSending ? "Checking" : "Not checked")
            Button {
                typedAddress = sender.address ?? typedAddress
                askingForAddress = true
            } label: {
                opens("Address", sender.address.flatMap { URL(string: $0)?.host() } ?? "Not set")
            }
            .disabled(sender.isSending)
            if sender.address != nil {
                Button("Sync now", systemImage: "arrow.clockwise") { Task { await sender.send() } }
                    .disabled(sender.isSending)
            }
        } header: {
            Text("Your PC")
        } footer: {
            if let problem = sender.problem ?? sender.namesProblem ?? sender.mapProblem ?? sender.roomProblem {
                Text(problem).foregroundStyle(Color(.warn))
            } else if let size = sender.sizeOnPC, size > Self.manyOnPC {
                Text("Your rides take \(size.formatted(.byteCount(style: .file))) on your PC. Nothing deletes them there, so make sure it has room.")
                    .foregroundStyle(Color(.warn))
            } else if sender.address == nil {
                Text("Set the address, and rides go there by themselves after each stop.")
            } else {
                Text("Rides go by themselves after each stop. Sync now sends any that are left and gets a new map.")
            }
        }
    }

    private var thisPhone: some View {
        Section {
            Button {
                openURL(URL(string: UIApplication.openNotificationSettingsURLString)!)
            } label: {
                switch alertCanSound {
                case nil: opens("Alert if recording stops", "Not asked yet")
                case true?: opens("Alert if recording stops", "On")
                case false?: opens("Alert if recording stops", "Off", isWrong: true)
                }
            }
            Button(recorder.isExporting ? "Copying your rides" : "Export all rides", systemImage: "square.and.arrow.up") {
                Task { await recorder.exportRides() }
            }
            .disabled(recorder.isExporting || !recorder.canExport)
        } header: {
            Text("This phone")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let problem = recorder.exportProblem {
                    Text(problem).foregroundStyle(Color(.warn))
                } else if !recorder.canExport {
                    Text("There's no room for a copy of every ride. Tap Sync now, and old rides make room once your PC has them.")
                }
                Link("Map © OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    .font(.footnote)
            }
        }
    }

    /// A row that opens something, with the arrow iOS puts on those.
    private func opens(_ name: String, _ value: String, isWrong: Bool = false) -> some View {
        LabeledContent(name) {
            HStack(spacing: 8) {
                Text(value).foregroundStyle(isWrong ? AnyShapeStyle(Color(.warn)) : AnyShapeStyle(.secondary))
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
        }
    }
}
