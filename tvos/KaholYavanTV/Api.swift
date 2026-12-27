import Foundation

// The same site API as the phone and Android TV app (lib/api.dart): /lym/v1/... through ?rest_route=.
let baseURL = "https://leylotyavan.co.il"
let fallbackStream = "https://icecast.live/listen/livegreece/livegreece"

private func s(_ v: Any?) -> String {
    if let v = v as? String { return v }
    if let v = v as? NSNumber { return v.stringValue }
    return ""
}
private func i(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? Int(s(v)) ?? 0 }
private func d(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? Double(s(v)) ?? 0 }
private func list(_ v: Any?) -> [[String: Any]] { (v as? [Any])?.compactMap { $0 as? [String: Any] } ?? [] }

/// "12:00–14:00" inside Hebrew text stays in order.
func ltrTimes(_ text: String) -> String {
    guard let re = try? NSRegularExpression(pattern: #"(\d{1,2}:\d{2})\s*[–-]\s*(\d{1,2}:\d{2})"#) else { return text }
    let r = NSRange(text.startIndex..., in: text)
    return re.stringByReplacingMatches(in: text, range: r, withTemplate: "\u{2066}$1–$2\u{2069}")
}

struct Song: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let artist: String
    let cover: String
    let isNew: Bool

    init(_ j: [String: Any]) {
        title = s(j["title"]); artist = s(j["artist"]); cover = s(j["cover"]); isNew = (j["isNew"] as? Bool) == true
    }
    init(title: String, artist: String) { self.title = title; self.artist = artist; cover = ""; isNew = false }
}

struct Studio {
    var now: Song?
    var recent: [Song] = []
    var most: [Song] = []
    var fresh: [Song] = []
    var showName = ""
    var nextName = ""
    var nextStart = ""

    init() {}
    init(_ j: [String: Any]) {
        if let n = j["now"] as? [String: Any], !s(n["title"]).isEmpty { now = Song(n) }
        func songs(_ k: String) -> [Song] { list(j[k]).map(Song.init).filter { !$0.title.isEmpty } }
        recent = songs("recent"); most = songs("most"); fresh = songs("new")
        let show = j["show"] as? [String: Any] ?? [:]
        showName = s(show["name"]); nextName = s(show["nextName"]); nextStart = s(show["nextStart"])
    }
}

struct Show: Identifiable, Hashable {
    let id: Int
    let name: String
    let count: Int
    let when: String
    let picture: String

    init(_ j: [String: Any]) {
        id = i(j["id"]); name = s(j["name"]); count = i(j["count"]); when = ltrTimes(s(j["when"]))
        let host = s(j["host"]); picture = host.isEmpty ? s(j["image"]) : host
    }
}

struct Episode: Identifiable, Hashable {
    let id: Int
    let title: String
    let label: String
    let audio: String
    let duration: Double
    let picture: String
    let show: Int

    init(_ j: [String: Any]) {
        id = i(j["id"]); title = s(j["title"]); label = s(j["label"]); audio = s(j["audio"])
        duration = d(j["duration"]); show = i(j["show"])
        let host = s(j["host"]); picture = host.isEmpty ? s(j["image"]) : host
    }
    init(id: Int, title: String, label: String, audio: String, duration: Double) {
        self.id = id; self.title = title; self.label = label; self.audio = audio; self.duration = duration; picture = ""; show = 0
    }
    var playable: Bool { !audio.isEmpty }
}

struct Playlist: Identifiable, Hashable {
    var id: String { key }
    let key: String
    let title: String
    let audio: String
    let duration: Double

    init(_ j: [String: Any]) { key = s(j["key"]); title = s(j["title"]); audio = s(j["audio"]); duration = d(j["duration"]) }

    var episode: Episode {
        Episode(id: 900000 + abs(key.hashValue) % 100000, title: title, label: "פלייליסט · רדיו כחול יוון", audio: audio, duration: duration)
    }
}

enum Api {
    static func url(_ route: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents(string: baseURL + "/")!
        c.queryItems = [URLQueryItem(name: "rest_route", value: route)] + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    static func get(_ route: String, _ query: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: url(route, query), timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    static func stream() async -> String {
        let j = try? await get("/lym/v1/app/config")
        let v = s(j?["stream"])
        return v.isEmpty ? fallbackStream : v
    }
    static func studio() async throws -> Studio { Studio(try await get("/lym/v1/studio")) }
    static func shows() async throws -> [Show] { list(try await get("/lym/v1/app/shows")["shows"]).map(Show.init) }
    static func episodes(show: Int = 0, page: Int = 1) async throws -> (items: [Episode], pages: Int) {
        let j = try await get("/lym/v1/app/episodes", ["show": "\(show)", "page": "\(page)"])
        return (list(j["episodes"]).map(Episode.init), i(j["pages"]))
    }
    static func playlists() async throws -> [Playlist] {
        list(try await get("/lym/v1/app/playlists")["playlists"]).map(Playlist.init).filter { !$0.audio.isEmpty }
    }
}

/// What the home screen shows; the studio board refreshes every 20 seconds.
@MainActor
final class Store: ObservableObject {
    @Published var studio = Studio()
    @Published var shows: [Show] = []
    @Published var latest: [Episode] = []
    @Published var playlists: [Playlist] = []
    @Published var offline = false

    func start() async {
        Player.shared.stream = await Api.stream()
        async let a: () = loadLists()
        async let b: () = refreshStudio()
        _ = await (a, b)
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            await refreshStudio()
            if shows.isEmpty { await loadLists() }
        }
    }

    func refreshStudio() async {
        do { studio = try await Api.studio(); offline = false } catch { offline = true }
        Player.shared.updateLiveInfo(studio)
    }

    func loadLists() async {
        if let v = try? await Api.shows() { shows = v.filter { $0.count > 0 } }
        if let v = try? await Api.episodes() { latest = v.items.filter(\.playable) }
        if let v = try? await Api.playlists() { playlists = v }
    }
}
