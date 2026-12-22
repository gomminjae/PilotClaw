import SwiftUI

struct Trail: Decodable, Identifiable {
    let id: String
    let name: String
    let distance: String
    let description: String
    let illustration: String
}

struct TrailCatalog: View {
    let trails: [Trail]
    @State private var favorites: Set<Trail.ID> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(trails) { trail in
                        let isFavorite = favorites.contains(trail.id)
                        let label = "\(trail.name), \(trail.distance)"
                        NavigationLink {
                            TrailDetail(trail: trail, favorites: $favorites)
                        } label: {
                            TrailRow(trail: trail, isFavorite: isFavorite)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isFavorite ? "\(label), favorite" : label)
                        Divider()
                    }
                }
                .padding(.horizontal, 16)
            }
            .navigationTitle("Trail catalog")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct TrailRow: View {
    let trail: Trail
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(trail.illustration)
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(trail.name).font(.headline)
                Text(trail.distance).font(.subheadline).foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isFavorite {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Color(red: 0.8, green: 0, blue: 0.2))
                    .accessibilityHidden(true)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 18))
                .foregroundStyle(Color(red: 0, green: 0.35, blue: 0.8))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
    }
}

private struct TrailDetail: View {
    let trail: Trail
    @Binding var favorites: Set<Trail.ID>

    private var isFavorite: Bool { favorites.contains(trail.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Image(trail.illustration)
                    .resizable()
                    .scaledToFit()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel("\(trail.name) illustration")
                Text(trail.distance).font(.headline)
                Text(trail.description)
                Button {
                    if isFavorite {
                        favorites.remove(trail.id)
                    } else {
                        favorites.insert(trail.id)
                    }
                } label: {
                    Label(isFavorite ? "Remove favorite" : "Add favorite",
                          systemImage: isFavorite ? "heart.fill" : "heart")
                        .imageScale(.large)
                        .frame(width: 176, height: 44, alignment: .center)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
        }
        .navigationTitle(trail.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
