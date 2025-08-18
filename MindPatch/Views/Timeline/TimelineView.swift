import SwiftUI
import Foundation

struct TimelineView: View {
    let board: Board?
    @EnvironmentObject var blockStore: BlockStore
    @State private var focusedBlockId: UUID? = nil
    @State private var isPresentingPostEditor = false
    @State private var isPresentingFullEditor = false
    @State private var draftPost = Block.emptyPost()
    @State private var showJumpToLatest: Bool = false
    // Viewport height for visibility checks
    @State private var viewportHeight: CGFloat = 0
    // 初回スクロール制御用
    @State private var initialScrollPositionId: UUID? = nil
    @State private var didSetInitialPosition = false
    @State private var expandedClusters: Set<UUID> = []

    // MARK: - Sorting
    private enum SortMode: String, CaseIterable {
        case customOrder // pinned first, then order desc (Twitter-like default)
        case updatedDesc
        case updatedAsc
        case createdDesc
        case createdAsc

        var title: String {
            switch self {
            case .customOrder: return "デフォルト（ピン → order↓）"
            case .updatedDesc: return "更新日 ↓"
            case .updatedAsc:  return "更新日 ↑"
            case .createdDesc: return "作成日 ↓"
            case .createdAsc:  return "作成日 ↑"
            }
        }
    }

    @State private var sortMode: SortMode = .customOrder
    /// 新しいポストを上に表示する（Twitter ライク）
    @State private var newestOnTop: Bool = true

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        postList
                    }
                }
                .scrollPosition(id: $initialScrollPositionId, anchor: newestOnTop ? .top : .bottom)
                .coordinateSpace(name: "timelineScroll")
                .background(
                    GeometryReader { vp in
                        Color.clear
                            .onAppear { viewportHeight = vp.size.height }
                            .onChange(of: vp.size) { _, newSize in
                                viewportHeight = newSize.height
                            }
                    }
                )

                VStack {
                    if newestOnTop {
                        // Top-center when jumping up to latest
                        if let latestId = latestAnchorPostId(), showJumpToLatest {
                            HStack {
                                Spacer()
                                Button(action: {
                                    withAnimation(.easeInOut) {
                                        proxy.scrollTo(latestId, anchor: .top)
                                    }
                                }) {
                                    Image(systemName: "chevron.up.circle.fill")
                                        .resizable()
                                        .frame(width: 28, height: 28)
                                        .padding(12)
                                        .background(Color(.systemBackground))
                                        .clipShape(Circle())
                                        .shadow(radius: 4)
                                }
                                Spacer()
                            }
                            .transition(.opacity)
                            .padding(.top, 6)
                        }
                        Spacer()
                    } else {
                        // Bottom-center when jumping down to latest
                        Spacer()
                        if let latestId = latestAnchorPostId(), showJumpToLatest {
                            HStack {
                                Spacer()
                                Button(action: {
                                    withAnimation(.easeInOut) {
                                        proxy.scrollTo(latestId, anchor: .bottom)
                                    }
                                }) {
                                    Image(systemName: "chevron.down.circle.fill")
                                        .resizable()
                                        .frame(width: 28, height: 28)
                                        .padding(12)
                                        .background(Color(.systemBackground))
                                        .clipShape(Circle())
                                        .shadow(radius: 4)
                                }
                                Spacer()
                            }
                            .transition(.opacity)
                            .padding(.bottom, 6)
                        }
                    }

                    // FAB stays bottom-right as before
                    HStack {
                        Spacer()
                        Menu {
                            Button {
                                let newPost = blockStore.createPost(boardId: board?.id)
                                draftPost = newPost
                                isPresentingPostEditor = true
                            } label: { Label("新規ポスト", systemImage: "plus") }
                        } label: {
                            Image(systemName: "plus")
                                .resizable()
                                .frame(width: 20, height: 20)
                                .padding()
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .clipShape(Circle())
                                .shadow(radius: 4)
                        }
                    }
                    .padding(.bottom, 8)
                    .padding(.trailing, 20)
                }
            }
            .navigationTitle(board?.title ?? "Timeline")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // 並び替えモード
                        Picker("並び替え", selection: $sortMode) {
                            ForEach(SortMode.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        // 新しい順を上に表示（Twitterライク）
                        Toggle(isOn: $newestOnTop) {
                            Text("新しい順を上に表示")
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                    }
                    .accessibilityLabel("並び替え")
                }
            }
            .sheet(isPresented: $isPresentingPostEditor) {
                ZStack {
                    Color.white.ignoresSafeArea()
                    PostEditorView(
                        post: draftPost,
                        isNew: true,
                        boardBlock: boardBlock(for: draftPost.boardId),
                        onSave: { _, _ in blockStore.saveBlocks() },
                        canPromoteToFullScreen: true,
                        onPromoteToFullScreen: {
                            isPresentingFullEditor = true
                            isPresentingPostEditor = false
                        }
                    )
                }
            }
            .fullScreenCover(isPresented: $isPresentingFullEditor) {
                ZStack {
                    Color.white.ignoresSafeArea()
                    PostEditorView(
                        post: draftPost,
                        isNew: true,
                        boardBlock: boardBlock(for: draftPost.boardId),
                        onSave: { _, _ in blockStore.saveBlocks() },
                        canPromoteToFullScreen: false,
                        onPromoteToFullScreen: nil,
                        dismissLabel: "キャンセル",
                        showsDismiss: true
                    )
                }
            }
            .onAppear {
                // 初回はレイアウト前に位置IDをセットして、アニメ無しで開始位置を固定
                if !didSetInitialPosition {
                    initialScrollPositionId = latestAnchorPostId()
                    didSetInitialPosition = true
                }
            }
            .onChange(of: newestOnTop) { _, _ in
                initialScrollPositionId = latestAnchorPostId()
            }
            .onChange(of: sortMode) { _, _ in
                initialScrollPositionId = latestAnchorPostId()
            }
            .onChange(of: board?.id) { _, _ in
                didSetInitialPosition = false
                initialScrollPositionId = latestAnchorPostId()
            }
        }
    }

    private var postList: some View {
        ForEach(clusteredItems()) { item in
            switch item {
            case .single(let post):
                PostView(
                    post: post,
                    boardBlock: boardBlock(for: post.boardId),
                    focusedBlockId: $focusedBlockId,
                    onEdit: { },
                    onDelete: {
                        blockStore.remove(id: post.id)
                    },
                    onDuplicate: { duplicated in
                        var newBlock = duplicated
                        newBlock.id = UUID()
                        blockStore.add(newBlock)
                    }
                )
                .id(post.id)
                .background(
                    Group {
                        if post.id == latestAnchorPostId() {
                            GeometryReader { proxy in
                                Color.clear
                                    .onAppear { updateJumpButtonVisibility(with: proxy) }
                                    .onChange(of: proxy.frame(in: .named("timelineScroll"))) { _, _ in
                                        updateJumpButtonVisibility(with: proxy)
                                    }
                            }
                        } else {
                            Color.clear
                        }
                    }
                )

            case .cluster(let rootId, let posts, let total):
                let head = representativeHead(in: posts)
                VStack(alignment: .leading, spacing: 6) {
                    PostView(
                        post: head,
                        boardBlock: boardBlock(for: head.boardId),
                        focusedBlockId: $focusedBlockId,
                        onEdit: { },
                        onDelete: { blockStore.remove(id: head.id) },
                        onDuplicate: { duplicated in
                            var newBlock = duplicated
                            newBlock.id = UUID()
                            blockStore.add(newBlock)
                        }
                    )
                    .id(head.id)

                    let remaining = max(0, total - 1)
                    if remaining > 0 {
                        Button {
                            if expandedClusters.contains(head.id) {
                                expandedClusters.remove(head.id)
                            } else {
                                expandedClusters.insert(head.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: expandedClusters.contains(head.id) ? "chevron.up" : "chevron.down")
                                Text(expandedClusters.contains(head.id) ? "この続きを非表示" : "この続きを表示 (\(remaining))")
                            }
                            .font(.caption)
                            .padding(.vertical, 2)
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .buttonStyle(.plain)
                    }

                    if expandedClusters.contains(head.id) {
                        ForEach(fullThread(for: rootId).dropFirst(), id: \.id) { p in
                            PostView(
                                post: p,
                                boardBlock: boardBlock(for: p.boardId),
                                focusedBlockId: $focusedBlockId,
                                onEdit: { },
                                onDelete: { blockStore.remove(id: p.id) },
                                onDuplicate: { duplicated in
                                    var newBlock = duplicated
                                    newBlock.id = UUID()
                                    blockStore.add(newBlock)
                                }
                            )
                            .id(p.id)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func postsToDisplay() -> [Block] {
        blockStore.posts(boardId: board?.id)
    }

    private func blocksForPost(_ postId: UUID) -> [Block] {
        blockStore.blocks(for: postId)
    }

    // MARK: - Sorting Helpers
    private func sortedPosts() -> [Block] {
        let posts = postsToDisplay()
        let pinned = posts.filter { $0.isPinned == true }
        let others = posts.filter { ($0.isPinned ?? false) == false }

        let sortKeyUpdated: (Block) -> Date = { blk in
            (blk.updatedAt ?? blk.createdAt ?? Date.distantPast)
        }
        let sortKeyCreated: (Block) -> Date = { blk in
            (blk.createdAt ?? blk.updatedAt ?? Date.distantPast)
        }
        let sortKeyOrder: (Block) -> Double = { blk in
            Double(blk.order)
        }

        let sortedPinned: [Block]
        let sortedOthers: [Block]

        switch sortMode {
        case .customOrder:
            // Twitter-like: order desc
            sortedPinned = pinned.sorted { sortKeyOrder($0) > sortKeyOrder($1) }
            sortedOthers = others.sorted { sortKeyOrder($0) > sortKeyOrder($1) }
        case .updatedDesc:
            sortedPinned = pinned.sorted { sortKeyUpdated($0) > sortKeyUpdated($1) }
            sortedOthers = others.sorted { sortKeyUpdated($0) > sortKeyUpdated($1) }
        case .updatedAsc:
            sortedPinned = pinned.sorted { sortKeyUpdated($0) < sortKeyUpdated($1) }
            sortedOthers = others.sorted { sortKeyUpdated($0) < sortKeyUpdated($1) }
        case .createdDesc:
            sortedPinned = pinned.sorted { sortKeyCreated($0) > sortKeyCreated($1) }
            sortedOthers = others.sorted { sortKeyCreated($0) > sortKeyCreated($1) }
        case .createdAsc:
            sortedPinned = pinned.sorted { sortKeyCreated($0) < sortKeyCreated($1) }
            sortedOthers = others.sorted { sortKeyCreated($0) < sortKeyCreated($1) }
        }

        var merged = sortedPinned + sortedOthers
        if newestOnTop {
            // as-is（新しい順を上）
            return merged
        } else {
            // 新しい順を下：並べ替え結果を逆順で表示
            merged.reverse()
            return merged
        }
    }

    private func boardBlock(for boardId: UUID?) -> Block? {
        blockStore.boardBlock(for: boardId)
    }

    /// 最新アンカー（上配置 or 下配置）へスクロール
    private func scrollToLatest(using proxy: ScrollViewProxy, animated: Bool) {
        guard let id = latestAnchorPostId() else { return }
        let action = {
            proxy.scrollTo(id, anchor: newestOnTop ? .top : .bottom)
        }
        if animated {
            withAnimation(.easeInOut) { action() }
        } else {
            action()
        }
    }

    // MARK: - Jump-to-latest helpers
    /// Returns the post ID that should be considered the "latest" anchor.
    private func latestAnchorPostId() -> UUID? {
        let posts = sortedPosts()
        if newestOnTop {
            return posts.first?.id
        } else {
            return posts.last?.id
        }
    }

    /// Update the visibility of the jump-to-latest button based on whether the latest row is sufficiently on screen.
    private func updateJumpButtonVisibility(with proxy: GeometryProxy) {
        // Measure the latest row relative to our ScrollView coordinate space
        let frame = proxy.frame(in: .named("timelineScroll"))
        // If viewportHeight is zero (early), avoid toggling until we have a size
        guard viewportHeight > 0 else { return }

        // Visible when the top-aligned latest is at/within the top edge (newestOnTop)
        // or when bottom-aligned latest is at/within the bottom edge (!newestOnTop)
        let isVisible: Bool
        if newestOnTop {
            isVisible = frame.minY >= 0 && frame.minY < viewportHeight
        } else {
            isVisible = frame.maxY <= viewportHeight && frame.maxY > 0
        }

        let shouldShow = !isVisible
        if showJumpToLatest != shouldShow {
            DispatchQueue.main.async { showJumpToLatest = shouldShow }
        }
    }

    // MARK: - Thread helpers & item model
    /// 親を辿ってスレッドのルートポストを返す
    private func threadRoot(of post: Block) -> Block {
        var curr = post
        while let pid = curr.parentId, let parent = blockStore.blocks.first(where: { $0.id == pid && $0.type == .post }) {
            curr = parent
        }
        return curr
    }

    /// タイムライン描画用のアイテム
    private enum TimelineItem: Identifiable {
        case single(Block)
        case cluster(rootId: UUID, posts: [Block], total: Int)
        var id: UUID {
            switch self {
            case .single(let p): return p.id
            case .cluster(let rootId, let posts, _): return posts.first?.id ?? rootId
            }
        }
    }
    /// 指定 rootId のフルスレッド（非連続も含む）を時系列で返す
    private func fullThread(for rootId: UUID) -> [Block] {
        blockStore.blocks
            .filter { $0.type == .post && threadRoot(of: $0).id == rootId }
            .sorted { (a, b) in
                let ad = a.createdAt ?? a.updatedAt ?? .distantPast
                let bd = b.createdAt ?? b.updatedAt ?? .distantPast
                return ad < bd
            }
    }
    /// クラスタ（同一rootで隣接して現れた区間）の代表ポストを選ぶ
    /// 方針: クラスタ内で最も親に近い（= parentId がクラスタ内に存在しない）ポストを代表にする
    private func representativeHead(in posts: [Block]) -> Block {
        guard posts.count > 1 else { return posts.first! }
        let idSet = Set(posts.map { $0.id })
        // 親がクラスタ内に「いない」ものが候補
        let candidates = posts.filter { p in
            guard let pid = p.parentId else { return true }
            return !idSet.contains(pid)
        }
        if let head = candidates.min(by: { (a, b) in
            // 安定化：古い方を優先（createdAt → updatedAt）
            let ad = a.createdAt ?? a.updatedAt ?? .distantPast
            let bd = b.createdAt ?? b.updatedAt ?? .distantPast
            return ad < bd
        }) {
            return head
        }
        // 念のためフォールバック
        return posts.first!
    }

    private func clusteredItems() -> [TimelineItem] {
        let posts = sortedPosts()
        var result: [TimelineItem] = []
        var buffer: [Block] = []
        var currentRoot: UUID?

        func flush() {
            guard !buffer.isEmpty else { return }
            if buffer.count >= 2 {
                let rootId = currentRoot ?? buffer.first!.id
                // root に属する全ポスト件数（非連続も含む合計）
                let total = blockStore.blocks.filter { $0.type == .post && threadRoot(of: $0).id == rootId }.count
                result.append(.cluster(rootId: rootId, posts: buffer, total: total))
            } else {
                result.append(.single(buffer[0]))
            }
            buffer.removeAll(); currentRoot = nil
        }

        for p in posts {
            let root = threadRoot(of: p).id
            if currentRoot == nil || currentRoot == root {
                currentRoot = root
                buffer.append(p)
            } else {
                flush()
                currentRoot = root
                buffer = [p]
            }
        }
        flush()
        return result
    }
}
