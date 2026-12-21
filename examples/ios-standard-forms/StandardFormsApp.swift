import Foundation
import SwiftUI

@main
struct StandardFormsApp: App {
    var body: some Scene {
        WindowGroup { SettingsView() }
    }
}

private struct SettingsView: View {
    @State private var level = 0.25
    @State private var balance: Float = 0
    @State private var editing = "Idle"
    @State private var count: Int64 = 9_007_199_254_740_993
    @State private var custom = 0
    @State private var date = Date(timeIntervalSince1970: 1_736_944_230)
    @State private var color = Color(red: 0.2, green: 0.4, blue: 0.6, opacity: 0.4)
    @State private var solid = Color.blue
    @State private var locked = false

    var body: some View {
        Form {
            Section("Levels") {
                Slider(value: $level, in: 0...1, step: 0.25) {
                    Text("Level")
                } minimumValueLabel: {
                    Text("Low")
                } maximumValueLabel: {
                    Text("High")
                } onEditingChanged: { active in
                    editing = active ? "Editing" : "Finished"
                }
                .disabled(locked)
                Slider(value: $balance, in: -1...1) { Text("Balance") }
                    .disabled(locked)
                Text("Level \(Int(level * 100)), \(editing)")
                Text("Balance \(Int(balance * 100))")
                Toggle("Lock levels", isOn: $locked)
            }

            Section {
                Stepper("Quantity", value: $count,
                        in: 9_007_199_254_740_993...9_007_199_254_740_998, step: 2)
                Text("Quantity \(count)")
                Stepper("Custom", onIncrement: { custom += 1 }, onDecrement: nil)
                Text("Custom \(custom)")
            } header: {
                Text("Counters")
            } footer: {
                Text("Quantity changes by two")
            }

            Section("Appearance") {
                DatePicker("Day", selection: $date,
                           in: Date(timeIntervalSince1970: 1_736_899_200)...Date(timeIntervalSince1970: 1_737_072_000),
                           displayedComponents: .date)
                    .datePickerStyle(.compact)
                DatePicker(selection: $date, displayedComponents: .hourAndMinute) {
                    Text("Time")
                }
                DatePicker("Schedule", selection: $date)
                Text("Timestamp \(Int(date.timeIntervalSince1970))")
                ColorPicker("Accent", selection: $color)
                ColorPicker("Solid", selection: $solid, supportsOpacity: false)
                RoundedRectangle(cornerRadius: 6).fill(color).frame(height: 20)
                Text(color == Color(red: 1, green: 0, blue: 0, opacity: 0.4) ? "Translucent red" : "Accent changed")
                Text(color == Color(red: 1, green: 0, blue: 0, opacity: 0) ? "Fully transparent" : "Visible accent")
            }

            Section {
                Button("Reset") {
                    level = 0.25
                    count = 9_007_199_254_740_993
                    date = Date(timeIntervalSince1970: 1_736_944_230)
                    color = Color(red: 0.2, green: 0.4, blue: 0.6, opacity: 0.4)
                }
            }
        }
        .environment(\.timeZone, TimeZone(secondsFromGMT: 7_200)!)
    }
}
