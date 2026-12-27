import SwiftUI

@main
struct KaholYavanTVApp: App {
    @StateObject private var store = Store()
    @StateObject private var player = Player.shared

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(player)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
                .task { await store.start() }
        }
    }
}

enum Brand {
    static let deep = Color(red: 0x08 / 255, green: 0x12 / 255, blue: 0x2B / 255)
    static let night = Color(red: 0x0D / 255, green: 0x1A / 255, blue: 0x3A / 255)
    static let card = Color(red: 0x1E / 255, green: 0x2D / 255, blue: 0x55 / 255)
    static let sky = Color(red: 0x37 / 255, green: 0xB8 / 255, blue: 0xEB / 255)
    static let live = Color(red: 0xE5 / 255, green: 0x48 / 255, blue: 0x4D / 255)
    static let gold = Color(red: 0xF4 / 255, green: 0xB7 / 255, blue: 0x40 / 255)
    static let muted = Color(red: 0x9A / 255, green: 0xA6 / 255, blue: 0xC2 / 255)
}
