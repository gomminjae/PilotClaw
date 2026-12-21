import SwiftUI

@main
struct KeyboardApp: App {
    var body: some Scene { WindowGroup { EntryForm() } }
}

private struct EntryForm: View {
    @State private var email = ""
    @State private var pin = ""
    @State private var tags = ""
    @State private var submitted = ""
    @State private var actions: [String] = []

    var body: some View {
        VStack(spacing: 12) {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .submitLabel(.go)
                .onSubmit { submitted = email }
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .submitLabel(.done)
                .onSubmit { submitted = "PIN entered" }
            TextField("Tags", text: $tags)
                .submitLabel(.send)
                .onSubmit { actions.append("tags") }
                .submitScope()
            Text(submitted.isEmpty ? "No submission" : submitted)
            Text(actions.isEmpty ? "No actions" : actions.joined(separator: " · "))
        }
        .padding()
        .onSubmit { actions.append("form") }
    }
}
