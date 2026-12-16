import SwiftUI

@main
struct TextLayoutApp: App {
    var body: some Scene {
        WindowGroup("Text layout") {
            VStack(alignment: .leading, spacing: 24) {
                (Text("Date: ").font(.system(size: 12)) + Text("2026").font(.system(size: 32)))
                    .foregroundColor(.black)
                    .background(Color(red: 1, green: 1, blue: 0))

                VStack(alignment: .leading, spacing: 48) {
                    Text("가나다라마바사아자차카타파하")
                        .background(Color(red: 1, green: 0, blue: 0))
                    Text("알렌 수학 실전 문제집과 한 권으로 끝내는 완전한 해설")
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Color(red: 0, green: 1, blue: 0))
                        .frame(height: 20, alignment: .top)
                    Text("2026 수능 대비 실전 모의고사")
                        .fixedSize()
                        .background(Color(red: 0, green: 0, blue: 1))
                }
                .font(.system(size: 20))
                .frame(width: 120, alignment: .leading)
                .environment(\.lineLimit, 1)
            }
        }
    }
}
