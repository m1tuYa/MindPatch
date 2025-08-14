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
                    // サイドバーでの選択後は常にタイムラインをメインに戻す
                    columnVisibility = .detailOnly
                }
            )
        } detail: {
            TimelineView(board: selectedBoard)
        }
        .navigationSplitViewStyle(.balanced)
        // アプリ起動やサイズ変化で自動的に列が出ても、常にタイムラインをメインに
        .onAppear { columnVisibility = .detailOnly }
        .onChange(of: columnVisibility) { _, newValue in
            // どんな理由でも .detailOnly 以外になったら即座に戻す（常にタイムラインをメインに）
            if newValue != .detailOnly { columnVisibility = .detailOnly }
        }
        .environmentObject(blockStore)
    }
}
