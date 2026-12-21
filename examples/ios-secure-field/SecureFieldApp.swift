import SwiftUI

@main
struct SecureFieldApp: App {
    var body: some Scene { WindowGroup { PasscodeView() } }
}

private struct PasscodeView: View {
    @State private var passcode = ""
    @State private var locked = false

    var body: some View {
        VStack(spacing: 12) {
            SecureField("Passcode", text: $passcode)
                .disabled(locked)
            Text(passcode.isEmpty ? "Empty" : "Passcode entered")
            Button("Clear") { passcode = "" }
            Button(locked ? "Unlock entry" : "Lock entry") { locked.toggle() }
        }
        .padding()
    }
}
