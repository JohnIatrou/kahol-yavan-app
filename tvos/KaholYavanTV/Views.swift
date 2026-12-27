import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 50) {
                    Header()
                    LiveCard()
                    if !store.latest.isEmpty {
                        Row(title: "פרקים אחרונים") {
                            ForEach(store.latest) { EpisodeCard(episode: $0) }
                        }
                    }
                    if !store.playlists.isEmpty {
                        Row(title: "פלייליסטים") {
                            ForEach(store.playlists) { PlaylistCard(playlist: $0) }
                        }
                    }
                    if !store.shows.isEmpty {
                        Row(title: "התכניות") {
                            ForEach(store.shows) { ShowCard(show: $0) }
                        }
                    }
                    if !store.studio.most.isEmpty {
                        Row(title: "הכי מושמעים השבוע") { ForEach(store.studio.most) { SongCard(song: $0) } }
                    }
                    if !store.studio.fresh.isEmpty {
                        Row(title: "שירים חדשים") { ForEach(store.studio.fresh) { SongCard(song: $0) } }
                    }
                }
                .padding(.vertical, 40)
            }
            .background(LinearGradient(colors: [Brand.night, Brand.deep], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationDestination(for: Show.self) { ShowView(show: $0) }
        }
    }
}

struct Header: View {
    var body: some View {
        HStack(spacing: 20) {
            Image("Logo").resizable().scaledToFit().frame(height: 90)
            PlusPill()
            Text("כחול יוון פלוס").font(.system(size: 52, weight: .heavy))
            Spacer()
        }
        .padding(.horizontal, 80)
    }
}

struct PlusPill: View {
    var body: some View {
        Capsule().fill(Brand.gold).frame(width: 74, height: 40)
            .overlay(Image(systemName: "plus").font(.system(size: 26, weight: .black)).foregroundColor(Brand.deep))
    }
}

struct LiveCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player

    private var onAir: Bool { player.item == .live && (player.playing || player.loading) }

    var body: some View {
        HStack(alignment: .center, spacing: 50) {
            Cover(url: store.studio.now?.cover ?? "", size: 300)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Text("● LIVE").font(.system(size: 24, weight: .heavy)).foregroundColor(Brand.live)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Brand.live, lineWidth: 2))
                    Text("רדיו כחול יוון").font(.system(size: 30, weight: .bold)).foregroundColor(Brand.sky)
                }
                Text("עכשיו בשידור").font(.system(size: 24)).foregroundColor(Brand.muted)
                Text(store.studio.now?.title ?? "מוזיקה יוונית 24 שעות").font(.system(size: 52, weight: .heavy)).lineLimit(2)
                if let a = store.studio.now?.artist, !a.isEmpty {
                    Text(a).font(.system(size: 32)).foregroundColor(Brand.muted)
                }
                if !store.studio.nextName.isEmpty {
                    Text("בהמשך: \(store.studio.nextName) \(store.studio.nextStart)").font(.system(size: 24)).foregroundColor(Brand.gold)
                }
                if store.offline {
                    Text("אין חיבור לאינטרנט כרגע").font(.system(size: 24)).foregroundColor(Brand.live)
                }
            }
            Spacer()
            Button {
                onAir ? player.pause() : player.playLive()
            } label: {
                Group {
                    if onAir && player.loading { ProgressView() } else {
                        Image(systemName: onAir ? "pause.fill" : "play.fill").font(.system(size: 60, weight: .bold))
                    }
                }
                .frame(width: 150, height: 150)
            }
            .buttonStyle(.card)
            .clipShape(Circle())
        }
        .padding(40)
        .background(RoundedRectangle(cornerRadius: 36).fill(Brand.card.opacity(0.7)))
        .padding(.horizontal, 80)
        .focusSection()
    }
}

struct Row<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title).font(.system(size: 36, weight: .bold)).padding(.horizontal, 80)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 40) { content }
                    .padding(.horizontal, 80).padding(.vertical, 30)
            }
        }
        .focusSection()
    }
}

struct Cover: View {
    let url: String
    var size: CGFloat = 260

    var body: some View {
        ZStack {
            LinearGradient(colors: [Brand.sky, Color.blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let u = URL(string: url), !url.isEmpty {
                AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { Image("Logo").resizable().scaledToFit().padding(30) }
            } else {
                Image("Logo").resizable().scaledToFit().padding(30)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

struct EpisodeCard: View {
    let episode: Episode
    @EnvironmentObject var player: Player

    var body: some View {
        Button { player.play(episode) } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    Cover(url: episode.picture, size: 300)
                    Image(systemName: player.isCurrent(episode) && player.playing ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 70)).foregroundColor(.white.opacity(0.9))
                }
                Text(episode.title).font(.system(size: 24, weight: .bold)).lineLimit(2).frame(width: 300, alignment: .leading)
                Text(episode.label).font(.system(size: 20)).foregroundColor(Brand.muted).lineLimit(1)
                if player.isCurrent(episode), player.duration > 0 {
                    ProgressView(value: player.position, total: player.duration).frame(width: 300)
                }
            }
            .padding(16)
        }
        .buttonStyle(.card)
    }
}

struct PlaylistCard: View {
    let playlist: Playlist
    @EnvironmentObject var player: Player

    var body: some View {
        Button { player.play(playlist.episode) } label: {
            ZStack(alignment: .bottom) {
                Cover(url: "", size: 260)
                Text(playlist.title).font(.system(size: 24, weight: .bold)).foregroundColor(Brand.deep)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Capsule().fill(Color.white)).padding(.bottom, 20)
            }
        }
        .buttonStyle(.card)
    }
}

struct ShowCard: View {
    let show: Show

    var body: some View {
        NavigationLink(value: show) {
            VStack(alignment: .leading, spacing: 8) {
                Cover(url: show.picture, size: 260)
                Text(show.name).font(.system(size: 24, weight: .bold)).lineLimit(2).frame(width: 260, alignment: .leading)
                Text(show.when).font(.system(size: 20)).foregroundColor(Brand.muted).lineLimit(1)
            }
            .padding(16)
        }
        .buttonStyle(.card)
    }
}

struct SongCard: View {
    let song: Song

    var body: some View {
        Button {} label: {
            VStack(alignment: .leading, spacing: 6) {
                Cover(url: song.cover, size: 200)
                Text(song.title).font(.system(size: 22, weight: .bold)).lineLimit(1).frame(width: 200, alignment: .leading)
                Text(song.artist).font(.system(size: 18)).foregroundColor(Brand.muted).lineLimit(1).frame(width: 200, alignment: .leading)
            }
            .padding(12)
        }
        .buttonStyle(.card)
    }
}

struct ShowView: View {
    let show: Show
    @State private var episodes: [Episode] = []
    @State private var page = 1
    @State private var pages = 1
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 40) {
                    Cover(url: show.picture, size: 260)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(show.name).font(.system(size: 50, weight: .heavy))
                        Text(show.when).font(.system(size: 28)).foregroundColor(Brand.gold)
                        Text("\(show.count) פרקים").font(.system(size: 24)).foregroundColor(Brand.muted)
                    }
                }
                .padding(.horizontal, 80)
                if failed { Text("אין חיבור לאינטרנט כרגע").foregroundColor(Brand.live).padding(.horizontal, 80) }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(340), spacing: 40), count: 5), alignment: .leading, spacing: 40) {
                    ForEach(episodes) { e in
                        EpisodeCard(episode: e).onAppear { if e == episodes.last { Task { await more() } } }
                    }
                }
                .padding(.horizontal, 80)
            }
            .padding(.vertical, 40)
        }
        .background(Brand.deep.ignoresSafeArea())
        .task { if episodes.isEmpty { await more() } }
    }

    private func more() async {
        guard page <= pages else { return }
        do {
            let r = try await Api.episodes(show: show.id, page: page)
            episodes += r.items.filter(\.playable)
            pages = max(r.pages, 1)
            page += 1
            failed = false
        } catch { failed = true }
    }
}
