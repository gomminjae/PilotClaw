import SwiftUI

@main
struct StackSpacingApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(SpacingCase.allCases, id: \.self) { sample in
                        HStack(alignment: .top, spacing: 0) {
                            horizontalPair(sample)
                            probe("H \(sample.rawValue) end", width: 16, height: 16)
                        }
                    }
                }
                HStack(alignment: .top, spacing: 4) {
                    ForEach(SpacingCase.allCases, id: \.self) { sample in
                        VStack(alignment: .leading, spacing: 0) {
                            verticalPair(sample)
                            probe("V \(sample.rawValue) end", width: 16, height: 16)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func horizontalPair(_ sample: SpacingCase) -> some View {
        switch sample {
        case .literal:
            HStack(alignment: .top, spacing: -1) { pair("H", sample) }
        #if os(WASI)
        case .integer:
            let points: Int = 3
            HStack(alignment: .top, spacing: points) { pair("H", sample) }
        case .defaultInteger:
            HStack(alignment: .top, spacing: stackDefaultSpacing) { pair("H", sample) }
        #endif
        default:
            HStack(alignment: .top, spacing: sample.points) { pair("H", sample) }
        }
    }

    @ViewBuilder
    private func verticalPair(_ sample: SpacingCase) -> some View {
        switch sample {
        case .literal:
            VStack(alignment: .leading, spacing: -1) { pair("V", sample) }
        #if os(WASI)
        case .integer:
            let points: Int = 3
            VStack(alignment: .leading, spacing: points) { pair("V", sample) }
        case .defaultInteger:
            VStack(alignment: .leading, spacing: stackDefaultSpacing) { pair("V", sample) }
        #endif
        default:
            VStack(alignment: .leading, spacing: sample.points) { pair("V", sample) }
        }
    }

    @ViewBuilder
    private func pair(_ axis: String, _ sample: SpacingCase) -> some View {
        probe("\(axis) \(sample.rawValue) first", width: 24, height: 20)
        probe("\(axis) \(sample.rawValue) second", width: 32, height: 28)
    }

    private func probe(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        Button(action: {}) { Color.blue.frame(width: width, height: height) }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            #if !os(WASI)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { rect in
                print("STACK_SPACING \(name): \(rect.minX), \(rect.minY), \(rect.width), \(rect.height)")
            }
            #endif
    }
}

private enum SpacingCase: String, CaseIterable {
    case automatic, zero, fractional, negative, literal, integer, defaultInteger

    var points: CGFloat? {
        switch self {
        case .automatic, .defaultInteger: nil
        case .zero: 0
        case .fractional: 3.25
        case .negative: -2.5
        case .literal: -1
        case .integer: 3
        }
    }
}
