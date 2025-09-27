private struct _ViewFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}
private extension View {
    func _onGlobalFrameChange(_ handler: @escaping (CGRect) -> Void) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear
                    .preference(key: _ViewFrameKey.self, value: proxy.frame(in: .global))
            }
        )
        .onPreferenceChange(_ViewFrameKey.self, perform: handler)
    }
}


import SwiftUI
import UIKit

// MARK: Policy
// Post.title / Post.text は非推奨。本文は Block に集約する。
// タイムラインでは既存ブロックのインライン編集禁止。新規追加直後のみ編集可。
// 子ポストは Block.props.childPostId、親参照は Post.parentBlockRef を利用（モデル側で導入）。

struct PostView: View {
    @EnvironmentObject var blockStore: BlockStore
    // @Environment(\.safeAreaInsets) private var safeAreaInsets

    let post: Block
    let boardBlock: Block?
    @Binding var focusedBlockId: UUID?
    @Binding var selectedBlockId: UUID?
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onDuplicate: (Block) -> Void

    // Derived
    private var blocksForPost: [Block] {
        blockStore.blocks.filter { $0.postId == post.id }
    }
    private var availableBoards: [Board] {
        blockStore.blocks
            .filter { $0.type == .board }
            .map { Board(block: $0) }
    }

    @State private var isPresentingEditor = false
    @State private var showBoardPopover = false
    @State private var boardIconFrame: CGRect = .zero
    private let topThreshold: CGFloat = 120
    @State private var draftRelated: Block? = nil

    // タイムライン編集可ブロックID（新規追加時のみセット）
    @State private var editableBlockId: UUID? = nil

    // MARK: - Thread helpers
    /// 連続ポスト（thread）の親を辿ってルートを求める
    private func threadRoot(of p: Block) -> Block {
        var curr = p
        while let pid = curr.parentId,
              let parentIdx = blockStore.blocks.firstIndex(where: { $0.id == pid && $0.type == .post }) {
            curr = blockStore.blocks[parentIdx]
        }
        return curr
    }

    /// 指定ポストの直下にある thread 子（最も新しいものを優先）
    private func threadChild(of p: Block) -> Block? {
        let children = blockStore.blocks.filter { $0.type == .post && $0.parentId == p.id }
        return children.sorted { (a, b) in
            let ad = a.createdAt ?? a.updatedAt ?? .distantPast
            let bd = b.createdAt ?? b.updatedAt ?? .distantPast
            return ad < bd
        }.last
    }

    /// チェーンの中での index（ルート=1, 次=2, ...）
    private func threadIndex(of p: Block) -> Int {
        let root = threadRoot(of: p)
        var idx = 1
        var curr = root
        while curr.id != p.id, let child = threadChild(of: curr) {
            idx += 1
            curr = child
            if idx > 10_000 { break } // 安全弁
        }
        return idx
    }

    /// 指定ポストの直後に続く連番（= そのポストの位置 + 1）
    private func threadNextIndex(after p: Block) -> Int { threadIndex(of: p) + 1 }

    /// 末尾の " (数字)" を1つだけ取り除く（例: "タイトル (2)" → "タイトル"）
    private func stripTrailingIndex(_ s: String) -> String {
        if let range = s.range(of: #" \(\d+\)$"#, options: .regularExpression) {
            return String(s[..<range.lowerBound])
        }
        return s
    }
    
    /// 引用ポストの親（引用元）を取得（新propsベース）
    private var quotedParent: Block? {
        guard let pid = post.quoteParentPostId else { return nil }
        return blockStore.findPost(by: pid)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            BlockEditorView(
                postId: post.id,
                focusedBlockId: Binding(
                    get: {
                        // タイムラインでは既存ブロックを編集不可。
                        // 直前に追加されたブロック（editableBlockId）のみにフォーカスを許可。
                        (focusedBlockId == editableBlockId) ? focusedBlockId : nil
                    },
                    set: { newValue in
                        // 新規追加ブロックのみフォーカスの変更を受け付ける
                        if newValue == editableBlockId { focusedBlockId = newValue }
                    }
                ),
                onDuplicate: onDuplicate,
                onDelete: { _ in
                    onDelete()
                    blockStore.saveBlocks()
                },
                isTimelineMode: true,
                selectedBlockId: $selectedBlockId
            )
            // 引用元カード（Twitterの引用リポスト風に本文の下に表示）
            if let quoted = quotedParent {
                // 左端はアイコン＋ブロックボタン分を空けてカードを配置（約44pt）
                QuotedPostCard(post: quoted, leadingInset: 44)
                    .environmentObject(blockStore)
            }

            Divider()
        }
        .padding(.horizontal)
        .onAppear {
            // タイムラインでは既存ブロック編集をロック
            editableBlockId = nil
            // 外部から誤って既存ブロックにフォーカスが渡っても無効化
            if focusedBlockId != editableBlockId { focusedBlockId = nil }
        }
        .fullScreenCover(isPresented: $isPresentingEditor) {
            PostEditorView(
                post: post,
                boardBlock: boardBlock,
                onSave: { _, _ in
                    blockStore.saveBlocks()
                    isPresentingEditor = false
                }
            )
            .environmentObject(blockStore)
        }
        .fullScreenCover(item: $draftRelated) { new in
            PostEditorView(
                post: new,
                isNew: true,
                boardBlock: boardBlock,
                onSave: { _, _ in
                    blockStore.saveBlocks()
                    draftRelated = nil
                },
                dismissLabel: "キャンセル",
                showsDismiss: true
            )
            .environmentObject(blockStore)
        }
    }

    // MARK: - Subviews
    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Button { showBoardPopover.toggle() } label: {
                (boardBlock.map { Board(block: $0).iconImage } ?? Image(systemName: "folder"))
                    .resizable()
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
            }
            ._onGlobalFrameChange { rect in
                boardIconFrame = rect
            }
            .popover(
                isPresented: $showBoardPopover,
                attachmentAnchor: .rect(.bounds),
                arrowEdge: (boardIconFrame.minY < topThreshold ? .top : .bottom)
            ) {
                BoardPickerPopover(
                    post: post,
                    onPicked: { boardId in
                        assignPostAndBlocks(to: boardId)
                        showBoardPopover = false
                    }
                )
                .environmentObject(blockStore)
                .frame(minWidth: 260)
                .padding(.vertical, 8)
            }
            HStack(alignment: .center, spacing: 4) {
                // タイトルは表示せず、同位置にボード名をBlock相当サイズ＋やや太字で表示
                if let boardBlock, boardBlock.id != Block.unassignedBoardId {
                    Text(Board(block: boardBlock).title)
                        .font(.body)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .foregroundColor(.gray)
                }

                Text((post.createdAt ?? Date()).formatted(.dateTime.year().month().day().hour().minute()))
                    .font(.caption)
                    .foregroundColor(.gray)

                Spacer()

                Menu {
                    Button("ブロックを追加") {
                        addNewBlockAndFocus()
                    }
                    Button("連続ポストを作成") {
                        let new = blockStore.createThreadNext(after: post)
                        draftRelated = new
                    }
                    Button("引用ポストを作成") {
                        let new = blockStore.createQuote(from: post)
                        draftRelated = new
                    }
                    Button("編集") { isPresentingEditor = true }
                    Button("削除", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis").padding(.top, 4)
                }
            }
        }
    }

    private func addNewBlockAndFocus() {
        let newBlock = blockStore.createBlockAtEnd(for: post.id, type: .text)
        // タイムラインでは「新規追加した1件のみ」インライン編集許可
        editableBlockId = newBlock.id
        focusedBlockId = newBlock.id
        blockStore.saveBlocks()
    }

    private func assignPostAndBlocks(to boardId: UUID) {
        if let idx = blockStore.index(of: post.id) {
            var updated = blockStore.blocks[idx]
            updated.boardId = boardId
            blockStore.replace(updated)
        }
        let targetIds = blockStore.blocks
            .filter { $0.postId == post.id }
            .map { $0.id }
        for bid in targetIds {
            if let bidx = blockStore.index(of: bid) {
                var b = blockStore.blocks[bidx]
                b.boardId = boardId
                blockStore.replace(b)
            }
        }
        blockStore.saveBlocks()
    }
}

private struct QuotedPostCard: View {
    @EnvironmentObject var blockStore: BlockStore
    let post: Block
    let leadingInset: CGFloat

    // 表示対象ブロック（先頭から最大10件、order→作成日時順）
    private var firstBlocks: [Block] {
        blockStore.blocks
            .filter { $0.postId == post.id }
            .sorted { a, b in
                if a.order == b.order {
                    let ad = a.createdAt ?? a.updatedAt ?? .distantPast
                    let bd = b.createdAt ?? b.updatedAt ?? .distantPast
                    return ad < bd
                }
                return a.order < b.order
            }
            .prefix(10)
            .map { $0 }
    }

    private func loadUIImage(for block: Block) -> UIImage? {
        let fname = block.content
        guard !fname.isEmpty else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let url = docs?.appendingPathComponent(fname)
        if let path = url?.path, FileManager.default.fileExists(atPath: path) {
            return UIImage(contentsOfFile: path)
        }
        return UIImage(named: fname)
    }

    private var boardIcon: Image {
        if let b = blockStore.boardBlock(for: post.boardId) {
            return Board(block: b).iconImage
        }
        return Image(systemName: "folder")
    }

    private var dateText: String {
        (post.updatedAt ?? post.createdAt ?? Date()).formatted(
            .dateTime.year().month().day().hour().minute()
        )
    }

    private var boardTitle: String {
        if let b = blockStore.boardBlock(for: post.boardId) {
            if b.id == Block.unassignedBoardId { return "" }
            return Board(block: b).title
        }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Header: icon + title + date（タイムライン風）
            HStack(spacing: 6) {
                boardIcon
                    .resizable()
                    .frame(width: 18, height: 18)
                    .clipShape(Circle())

                if !boardTitle.isEmpty {
                    Text(boardTitle)
                        .font(.headline)
                        .lineLimit(1)
                }

                Spacer()

                Text(dateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // 本文：通常表示で最大10ブロック
            VStack(alignment: .leading, spacing: 6) {
                ForEach(firstBlocks, id: \.id) { blk in
                    switch blk.type {
                    case .text, .heading1, .heading2, .list, .checkbox, .numberedList:
                        Text(blk.content)
                            .font(blk.type == .heading1 ? .title3 : (blk.type == .heading2 ? .headline : .body))
                            .lineLimit(nil)
                    case .image:
                        if let ui = loadUIImage(for: blk) {
                            Image(uiImage: ui)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 240)
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color(.separator), lineWidth: 0.5)
                                )
                        } else {
                            // フォールバック
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(.tertiarySystemFill))
                                VStack(spacing: 4) {
                                    Image(systemName: "photo")
                                        .imageScale(.medium)
                                        .foregroundStyle(.secondary)
                                    Text("画像")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(height: 160)
                        }
                    case .board, .post:
                        // ここではネストの見出しは簡略化
                        EmptyView()
                    }
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(.separator), lineWidth: 0.8)
        )
        .padding(.leading, leadingInset)
    }
}

private struct BoardPickerPopover: View {
    @EnvironmentObject var blockStore: BlockStore
    let post: Block
    let onPicked: (UUID) -> Void

    @State private var editingBoardId: UUID?
    @FocusState private var focusedBoardTitleId: UUID?

    private var availableBoards: [Board] {
        blockStore.blocks
            .filter { $0.type == .board }
            .map { Board(block: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(availableBoards) { board in
                HStack(spacing: 8) {
                    board.iconImage
                        .resizable()
                        .frame(width: 20, height: 20)
                        .clipShape(Circle())

                    if editingBoardId == board.id {
                        TextField(
                            "ボード名",
                            text: Binding(
                                get: {
                                    if let idx = blockStore.index(of: board.id) {
                                        return blockStore.blocks[idx].content
                                    }
                                    return board.title
                                },
                                set: { newValue in
                                    if let idx = blockStore.index(of: board.id) {
                                        var b = blockStore.blocks[idx]
                                        b.content = newValue
                                        blockStore.replace(b)
                                    }
                                }
                            )
                        )
                        .focused($focusedBoardTitleId, equals: board.id)
                        .onAppear { focusedBoardTitleId = board.id }
                    } else {
                        Text(board.title)
                            .onTapGesture {
                                onPicked(board.id)
                            }
                    }
                }
                .contentShape(Rectangle())
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(.secondarySystemBackground))
                        .opacity(0.0001)
                )
            }

            Divider().padding(.vertical, 4)

            Button {
                let newId = createBoardAndBeginEditing()
                if let bid = newId {
                    // 生成直後にこのポストへ関連付けも行う
                    onPicked(bid)
                    editingBoardId = bid
                    focusedBoardTitleId = bid
                }
            } label: {
                Label("新規ボード", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 4)
    }

    private func createBoardAndBeginEditing() -> UUID? {
        let board = Block(
            id: UUID(),
            type: .board,
            content: "新規ボード",
            parentId: nil,
            postId: nil,
            boardId: nil,
            order: 0
        )
        blockStore.add(board)
        blockStore.saveBlocks()
        return board.id
    }
}

