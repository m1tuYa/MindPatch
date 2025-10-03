import SwiftUI
import PencilKit

/// 見た目とレイアウトに特化したコンテンツ View
/// - Toolbar は親（PostEditorView）でも持てるが、ここに置く場合は onCancel/onPost をコールバックで受け取る
struct PostEditorContentView: View {
    @ObservedObject var vm: PostEditorViewModel
    @EnvironmentObject var blockStore: BlockStore

    // ヘッダ表示用に外部から受け取る（親が渡す）
    let boardBlock: Block?
    let showsDismiss: Bool
    let dismissLabel: String

    // アクションは親から注入（画面閉じや保存）
    let onCancel: () -> Void
    let onPost: (_ post: Block, _ blocks: [Block]) -> Void

    var body: some View {
        Group {
            if vm.isHandwritingMode {
                ZoomHostingScrollView(
                    minScale: 1.0,
                    maxScale: 4.0,
                    resetZoomOnUpdate: vm.shouldResetScroll,
                    version: vm.contentVersion
                ) {
                    EditorBody(vm: vm, boardBlock: boardBlock)
                }
            } else {
                ScrollView {
                    EditorBody(vm: vm, boardBlock: boardBlock)
                }
                .id(vm.contentVersion)
                .onAppear {
                    // 新規作成でブロックが空なら1つ作る
                    if vm.blocksForPost.isEmpty {
                        let newBlock = blockStore.createBlockAtStart(for: vm.post.id, type: .text)
                        vm.focusedBlockId = newBlock.id
                        blockStore.saveBlocks()
                    }
                    // スクロール初期位置の一度きりリセット
                    if vm.shouldResetScroll == false {
                        vm.shouldResetScroll = true
                        DispatchQueue.main.async { vm.shouldResetScroll = false }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDismiss {
                ToolbarItem(placement: .cancellationAction) {
                    Button(dismissLabel) { onCancel() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("ポスト") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    _ = vm.finalizeHandwritingIfNeeded(lock: true)
                    vm.persistPost()
                    onPost(vm.post, vm.blocksForPost)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    vm.toggleHandwritingMode()
                } label: {
                    Image(systemName: vm.isHandwritingMode ? "pencil.slash" : "pencil")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    if vm.isHandwritingMode {
                        let wasEmpty = vm.canvasView.drawing.bounds.isEmpty
                        vm.toggleHandwritingMode() // ON→OFF
                        if wasEmpty {
                            vm.addBlock(trigger: .plusButton)
                        }
                        DispatchQueue.main.async { vm.toggleHandwritingMode() } // OFF→ON
                    } else {
                        vm.addBlock(trigger: .plusButton)
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

// MARK: - Editor Body (ヘッダ＋本文)
private struct EditorBody: View {
    @ObservedObject var vm: PostEditorViewModel
    @EnvironmentObject var blockStore: BlockStore

    let boardBlock: Block?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(vm: vm, boardBlock: boardBlock)

            BlockEditorView(
                postId: vm.post.id,
                focusedBlockId: $vm.focusedBlockId,
                onDuplicate: { blk in
                    var duplicated = blk
                    duplicated.id = UUID()
                    blockStore.insert(duplicated, after: blk.id)
                    blockStore.saveBlocks()
                },
                onDelete: { id in
                    blockStore.deleteBlock(id: id)
                    let siblings = blockStore.blocks.filter { $0.postId == vm.post.id }
                    vm.focusedBlockId = siblings.dropLast().last?.id
                    blockStore.saveBlocks()
                }
            )
            .allowsHitTesting(!vm.isHandwritingMode)

            if vm.isHandwritingMode {
                HStack(alignment: .center, spacing: 0) {
                    Color.clear
                        .frame(width: 20)
                        .padding(.trailing, 4)
                    HandwritingCanvasView(canvasView: $vm.canvasView)
                        .zIndex(1)
                }
            }

            if !vm.isHandwritingMode {
                Color.clear
                    .frame(height: 80)
                    .contentShape(Rectangle())
                    .onTapGesture { vm.addBlock(trigger: .emptyTap) }
            }

            Spacer(minLength: 32)
        }
        .contentShape(Rectangle())
        .padding(.horizontal)
    }
}

// MARK: - Header
private struct Header: View {
    @ObservedObject var vm: PostEditorViewModel
    @EnvironmentObject var blockStore: BlockStore

    let boardBlock: Block?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                vm.showBoardPopover.toggle()
            } label: {
                if let boardBlock {
                    Board(block: boardBlock).iconImage
                        .resizable()
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "folder")
                        .resizable()
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $vm.showBoardPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                BoardPickerPopover(
                    vm: vm
                )
                .environmentObject(blockStore)
                .frame(minWidth: 260)
                .padding(.vertical, 8)
            }

            let boardTitle: String = {
                if let boardBlock { return Board(block: boardBlock).title }
                return "（ボード未設定）"
            }()
            Text(boardTitle)
                .font(.body)
                .fontWeight(.semibold)

            Text((vm.post.createdAt ?? Date()).formatted(.dateTime.year().month().day().hour().minute()))
                .font(.caption)
                .foregroundColor(.gray)

            Spacer()

            Menu {
                Button("編集", action: {})
                Button("削除", role: .destructive, action: {})
            } label: {
                Image(systemName: "ellipsis")
                    .padding(.top, 4)
            }
        }
    }
}

// MARK: - BoardPickerPopover
private struct BoardPickerPopover: View {
    @EnvironmentObject var blockStore: BlockStore
    @ObservedObject var vm: PostEditorViewModel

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
                                vm.assignPostAndBlocks(to: board.id)
                                vm.showBoardPopover = false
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
                    vm.assignPostAndBlocks(to: bid)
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
