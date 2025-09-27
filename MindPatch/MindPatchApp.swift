import SwiftUI

@main
struct MindPatchApp: App {
    @StateObject private var blockStore = BlockStore()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(blockStore)
        }
    }
}
