import SwiftUI

struct ContentView: View {
    @State private var selectedBoard: Board? = nil
    @EnvironmentObject private var blockStore: BlockStore
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var isShowingBoards: Bool = false
    @State private var selectedTab: AppTab = .timeline
    @State private var isPresentingNewPost: Bool = false
    @State private var draftPost: Block? = nil

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if selectedTab == .timeline {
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
                } else {
                    // まだ未実装のタブはダミー表示
                    VStack(spacing: 12) {
                        Image(systemName: placeholderIcon(for: selectedTab))
                            .font(.system(size: 28, weight: .semibold))
                        Text(placeholderTitle(for: selectedTab))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            TabBarView(selectedTab: $selectedTab, onCreate: {
                let newPost = blockStore.createPost(boardId: selectedBoard?.id)
                draftPost = newPost
                isPresentingNewPost = true
            })
        }
        .fullScreenCover(isPresented: $isPresentingNewPost) {
            ZStack {
                Color.white.ignoresSafeArea()
                if let post = draftPost {
                    PostEditorView(
                        post: post,
                        isNew: true,
                        boardBlock: blockStore.boardBlock(for: post.boardId),
                        onSave: { _, _ in blockStore.saveBlocks() }
                    )
                } else {
                    ProgressView()
                }
            }
        }
    }

    private func placeholderTitle(for tab: AppTab) -> String {
        switch tab {
        case .timeline: return ""
        case .shuffle: return "シャッフルは準備中です"
        case .boards: return "ボードは準備中です"
        case .create: return ""
        case .mindmap: return "マップは準備中です"
        case .settings: return "設定は準備中です"
        }
    }

    private func placeholderIcon(for tab: AppTab) -> String {
        switch tab {
        case .timeline: return "list.bullet.rectangle"
        case .shuffle: return "shuffle"
        case .boards: return "square.grid.2x2"
        case .create: return "plus.circle.fill"
        case .mindmap: return "point.3.connected.trianglepath.dotted"
        case .settings: return "gearshape"
        }
    }
}
