import SwiftUI

struct ContentView: View {
    @State private var selectedBoard: Board? = nil
    @StateObject private var blockStore = BlockStore()
    @State private var columnVisibility: NavigationSplitViewVisibility = .detailOnly

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                selectedBoard: $selectedBoard,
                onSelectAny: {
                    withAnimation(.easeInOut) {
                        columnVisibility = .detailOnly
                    }
                }
            )
        } detail: {
            TimelineView(board: selectedBoard)
                .toolbar {
                }
        }
        .environmentObject(blockStore)
    }
}
