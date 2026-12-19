import Foundation
import Kingfisher
import SwiftUI

@main
struct AspectRatioApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.red)
                    Rectangle().fill(.blue).frame(width: 12, height: 12)
                }
                .aspectRatio(CGSize(width: 2, height: 1), contentMode: .fit)
                .frame(width: 100, height: 80)

                StatefulPanel()
                    .scaledToFit()
                    .frame(width: 120, height: 80)

                HStack(spacing: 64) {
                    OverflowPanel()
                        .aspectRatio(2, contentMode: .fill)
                        .frame(width: 64, height: 48)
                    OverflowPanel()
                        .scaledToFill()
                        .frame(width: 64, height: 48)
                        .clipped()
                }

                KFImage(URL(string: "https://covers.pilotclaw.test/aspect-ratio"))
                    .placeholder { Color.gray }
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 60, height: 60)

                HStack(spacing: 0) {
                    Color.green.aspectRatio(2, contentMode: .fit)
                    Color.blue.frame(width: 24)
                }
                .frame(width: 160, height: 40)

                Text("Aspect ratio")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.white)
        }
    }
}

private struct StatefulPanel: View {
    @State private var wide = false

    var body: some View {
        Rectangle()
            .fill(wide ? Color.blue : Color.green)
            .frame(minWidth: 0, idealWidth: wide ? 80 : 40, idealHeight: 40)
            .onTapGesture { wide.toggle() }
    }
}

private struct OverflowPanel: View {
    @State private var tapped = false

    var body: some View {
        Rectangle()
            .fill(tapped ? Color.blue : Color.red)
            .frame(minWidth: 0, idealWidth: 80, idealHeight: 40)
            .onTapGesture { tapped.toggle() }
    }
}
