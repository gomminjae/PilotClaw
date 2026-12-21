import SwiftUI

@main
struct MaterialEffectsApp: App {
    var body: some Scene {
        WindowGroup { MaterialEffectsDemo() }
    }
}

private struct MaterialEffectsDemo: View {
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glass
    @State private var glassTaps = 0
    @State private var backdropTaps = 0
    @State private var name = ""

    private let teal = Color(red: 20 / 255, green: 84 / 255, blue: 118 / 255)
    private let violet = Color(red: 72 / 255, green: 42 / 255, blue: 113 / 255)
    private var ink: Color { colorScheme == .dark ? .white : .black }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                teal.frame(width: 160)
                violet.frame(width: 160)
            }
            VStack(spacing: 8) {
                Text("Material and glass")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(height: 32)
                Text("Ultra thin")
                    .foregroundColor(.white)
                    .frame(width: 260, height: 34)
                    .background(.ultraThinMaterial, ignoresSafeAreaEdges: [])
                Text("Ultra thick")
                    .foregroundColor(ink)
                    .frame(width: 260, height: 34)
                    .background(Material.ultraThick, in: .capsule)
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        sample("Regular", ink: ink)
                            .glassEffect()
                            .glassEffectID("regular", in: glass)
                            .glassEffectTransition(.matchedGeometry)
                        sample("Clear", ink: .white)
                            .glassEffect(.clear, in: .rect)
                            .glassEffectUnion(id: "samples", namespace: glass)
                            .clipShape(.capsule)
                            .opacity(0.65)
                        sample("Identity", ink: .white)
                            .glassEffect(.identity.tint(.red), in: .rect(cornerRadius: 14))
                    }
                }
                ZStack {
                    Button {
                        backdropTaps += 1
                    } label: {
                        Text("Behind")
                            .foregroundColor(.white)
                            .padding(.leading, 12)
                            .frame(width: 260, height: 54, alignment: .leading)
                            .background(.thinMaterial, in: .rect(cornerRadius: 14), fillStyle: FillStyle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        glassTaps += 1
                    } label: {
                        Text("Add")
                            .foregroundColor(ink)
                            .frame(width: 108, height: 54)
                    }
                    .buttonStyle(.plain)
                    .contentShape(Circle())
                    .glassEffect(.regular.tint(.orange).interactive(), in: .circle)
                }
                Text("Glass \(glassTaps) · Behind \(backdropTaps)")
                    .foregroundColor(.white)
                    .frame(height: 24)
                TextField("Name", text: $name)
                    .frame(width: 160, height: 34)
                    .padding(4)
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
                Text("Name: \(name)")
                    .foregroundColor(.white)
                    .frame(height: 24)
            }
            .padding(.top, 12)
            .frame(width: 320, height: 360, alignment: .top)
        }
        .frame(width: 320, height: 360)
        .background(.bar, ignoresSafeAreaEdges: .top)
    }

    private func sample(_ label: String, ink: Color) -> some View {
        Text(label)
            .foregroundColor(ink)
            .frame(width: 80, height: 54)
    }
}
