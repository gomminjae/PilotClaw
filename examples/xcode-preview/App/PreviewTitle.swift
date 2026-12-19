import SwiftUI
import UIKit

struct PreviewTitle: View {
    let buttonTitle: String
    private static let background = UIColor(named: "PreviewArt/Background") ?? .clear
    @State private var alternate = false

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if alternate, let page = UIImage(named: "PreviewArt/Alternate") {
                    Image(uiImage: page)
                        .foregroundStyle(Color(red: 1, green: 1, blue: 0))
                } else {
                    Image("PreviewArt/Badge")
                }
            }
            .frame(width: 96, height: 64)
            .background(alternate ? Color(uiColor: Self.background) : Color("PreviewArt/Background"))
            Button {
                alternate.toggle()
            } label: {
                Text(buttonTitle)
                    .frame(width: 180, height: 30)
            }
        }
    }
}
