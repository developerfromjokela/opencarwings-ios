//
//  ModernControlsView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import RestAPI

struct ModernControlsView: View {
    @Binding var car: RestAPI.Car?
    let sendCommand: SendCommand

    @State private var confirmUnlock = false
    @State private var confirmHorn = false
    @State private var confirmHonkOnly = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                lastCommand

                if [7, 8, 9, 10, 11].contains(where: { car?.supports($0) == true }) {
                    ModernSectionTitle(text: "Security")
                    LazyVGrid(columns: columns, spacing: 12) {
                        if car?.supports(8) == true {
                            ModernControlTile(icon: "lock", title: "Lock", subtitle: "All doors",
                                             isLoading: car?.isBusy(8) == true) { run(8) }
                        }
                        if car?.supports(7) == true {
                            ModernControlTile(icon: "lock.open", title: "Unlock", subtitle: "All doors",
                                             isLoading: car?.isBusy(7) == true) { confirmUnlock = true }
                        }
                        if car?.supports(11) == true {
                            ModernControlTile(icon: "light.beacon.max", title: "Flash & honk", subtitle: "Find your car",
                                             isLoading: car?.isBusy(11) == true) { confirmHorn = true }
                        }
                        if car?.supports(10) == true {
                            ModernControlTile(icon: "headlight.high.beam", title: "Flash lights", subtitle: "No horn",
                                             isLoading: car?.isBusy(10) == true) { run(10) }
                        }
                        if car?.supports(9) == true {
                            ModernControlTile(icon: "horn", title: "Honk", subtitle: "Horn only",
                                             isLoading: car?.isBusy(9) == true) { confirmHonkOnly = true }
                        }
                        if car?.supports(12) == true {
                            ModernControlTile(icon: "stop.circle", title: "Stop horn & lights",
                                             isLoading: car?.isBusy(12) == true) { run(12) }
                        }
                    }
                }

                ModernSectionTitle(text: "Comfort & charging")
                LazyVGrid(columns: columns, spacing: 12) {
                    ModernControlTile(icon: "fan", title: "Climate",
                                     subtitle: car?.isClimateOn == true ? LocalizedStringKey("On") : LocalizedStringKey("Off"),
                                     isOn: car?.isClimateOn == true,
                                     isLoading: car?.isBusy(3, 4) == true) {
                        run(car?.isClimateOn == true ? 4 : 3)
                    }
                    ModernControlTile(icon: "bolt", title: "Start charging",
                                     subtitle: car?.isChargingNow == true ? LocalizedStringKey("Charging") : (car?.evInfo.isPluggedIn == true ? LocalizedStringKey("Plugged in") : LocalizedStringKey("Not plugged in")),
                                     isOn: car?.isChargingNow == true,
                                     isLoading: car?.isBusy(2, 6) == true,
                                     tint: ModernTheme.charging) {
                        run(2)
                    }
                    .disabled(car?.isChargingNow == true || car?.evInfo.isPluggedIn != true)
                }

                ModernSectionTitle(text: "Vehicle")
                LazyVGrid(columns: columns, spacing: 12) {
                    ModernControlTile(icon: "arrow.clockwise", title: "Wake & refresh", subtitle: "Ask the car for new data",
                                     isLoading: car?.isBusy(1) == true) { run(1) }
                    if car?.tcuType == .continental2012 {
                        ModernControlTile(icon: "antenna.radiowaves.left.and.right", title: "Read TCU config",
                                         isLoading: car?.isBusy(5) == true) { run(5) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Controls"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await sendCommand(1, true, nil) }
        .confirmationDialog(Text("Unlock the car?"), isPresented: $confirmUnlock, titleVisibility: .visible) {
            Button("Unlock") { run(7) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(Text("Flash lights and honk?"), isPresented: $confirmHorn, titleVisibility: .visible) {
            Button("Flash & honk") { run(11) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(Text("Sound the horn?"), isPresented: $confirmHonkOnly, titleVisibility: .visible) {
            Button("Honk") { run(9) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var lastCommand: some View {
        if let car, !car.commandTypeDisplay.isEmpty {
            ModernCard(padding: 14) {
                HStack(spacing: 12) {
                    if car.isCommandRequested == true {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: car.commandResult == 0 || car.commandResult == nil ? "checkmark.circle" : "exclamationmark.circle")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(car.commandResult == 0 || car.commandResult == nil ? ModernTheme.charging : ModernTheme.warning)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(car.commandTypeDisplay)
                            .font(.system(size: 15, weight: .medium))
                        Text(car.isCommandRequested == true ? NSLocalizedString("Waiting for the car…", comment: "Shown while a command is sent to the car") : car.commandResultDisplay)
                            .font(.caption)
                            .foregroundStyle(ModernTheme.secondary)
                    }
                    Spacer()
                    if let t = relativeTime(car.commandRequestTime) {
                        Text(t).font(.caption).foregroundStyle(ModernTheme.tertiary)
                    }
                }
            }
        }
    }

    private func run(_ command: Int) {
        Haptics.thunk()
        Task {
            car?.isCommandRequested = true
            car?.commandType = command
            await sendCommand(command, true, nil)
        }
    }
}
