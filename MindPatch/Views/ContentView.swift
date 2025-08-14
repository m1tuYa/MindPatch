import SwiftUI

struct ContentView: View {
    @State private var selectedBoard: Board? = nil
    @StateObject private var blockStore = BlockStore()
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var isShowingBoards: Bool = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            if width < 700 {
                // コンパクト幅（Split Viewなど）: タイムライン単独をメインに。Boardsはシートで開く
                NavigationStack {
                    TimelineView(board: selectedBoard)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button {
                                    isShowingBoards = true
                                } label: {
                                    Image(systemName: "sidebar.left")
                                }
                                .accessibilityLabel("Boards を開く")
                            }
                        }
                }
                .sheet(isPresented: $isShowingBoards) {
                    SidebarView(
                        selectedBoard: $selectedBoard,
                        onSelectAny: {
                            // ボード選択後はシートを閉じてタイムラインを表示し続ける
                            isShowingBoards = false
                        }
                    )
                }
            } else {
                // 十分な幅: 従来どおりのサイドバー + タイムライン
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    SidebarView(
                        selectedBoard: $selectedBoard,
                        onSelectAny: {
                            // 広い幅では2カラムのままなので何もしない
                        }
                    )
                    .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
                } detail: {
                    TimelineView(board: selectedBoard)
                }
                .navigationSplitViewStyle(.balanced)
                .onAppear { columnVisibility = .all }
            }
        }
        .environmentObject(blockStore)
    }
}
