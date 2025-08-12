import SwiftUI

struct ContentView: View {
    @State private var selectedBoard: Board? = nil
    @StateObject private var blockStore = BlockStore()
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            Group {
                if width < 700 {
                    // コンパクト幅（Split View など）ではサイドバーを出さずに、タイムラインを優先表示
                    TimelineView(board: selectedBoard)
                } else {
                    // 十分な幅では2カラム（サイドバー + タイムライン）
                    NavigationSplitView(columnVisibility: $columnVisibility) {
                        SidebarView(
                            selectedBoard: $selectedBoard,
                            onSelectAny: {
                                // 2カラム時はシステムに任せる
                            }
                        )
                    } detail: {
                        TimelineView(board: selectedBoard)
                            .toolbar { }
                    }
                    .navigationSplitViewStyle(.balanced)
                }
            }
            .onChange(of: width) { _, newWidth in
                // 幅が十分なら自動、狭ければ detailOnly に（2カラムケースのみ意味がある）
                columnVisibility = (newWidth < 700) ? .detailOnly : .automatic
            }
        }
        .environmentObject(blockStore)
    }
}
