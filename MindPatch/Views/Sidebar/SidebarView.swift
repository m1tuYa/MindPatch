import SwiftUI
import PhotosUI

struct SidebarView: View {
    @EnvironmentObject var blockStore: BlockStore
    @Binding var selectedBoard: Board?
    var onSelectAny: () -> Void = {}

    @State private var editingBoardId: UUID?

    private var boards: [Board] {
        blockStore.blocks
            .filter { $0.type == .board && $0.id != Block.unassignedBoardId }
            .map { Board(block: $0) }
            .sorted { lhs, rhs in
                lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    var body: some View {
        List {
            Button {
                let newBoard = blockStore.createBoard()
                // select it and start editing its title inline
                selectedBoard = Board(block: newBoard)
                editingBoardId = newBoard.id
                onSelectAny()
            } label: {
                Label("+ 新規ボード", systemImage: "plus")
            }

            Button {
                // Reset selection to show default timeline
                selectedBoard = nil
                onSelectAny()
            } label: {
                Text("📌 ホーム（全て表示）")
            }
            .buttonStyle(.plain)

            ForEach(boards) { board in
                BoardRow(
                    board: board,
                    editingBoardId: $editingBoardId,
                    selectedBoard: $selectedBoard,
                    onSelect: onSelectAny
                )
            }
        }
        .navigationTitle("Boards")
    }
}

// MARK: - Board row with icon and inline menu, supports inline editing
private struct BoardRow: View {
    @EnvironmentObject var blockStore: BlockStore
    let board: Board
    @Binding var editingBoardId: UUID?
    @Binding var selectedBoard: Board?
    var onSelect: () -> Void = {}
    @State private var pickerItem: PhotosPickerItem?
    @FocusState private var focusedBoardId: UUID?
    @State private var showDeleteConfirm = false

    var body: some View {
        HStack(spacing: 8) {
            board.iconImage
                .resizable()
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 3))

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
                            blockStore.renameBoard(id: board.id, to: newValue)
                        }
                    )
                )
                .focused($focusedBoardId, equals: board.id)
                .onAppear { focusedBoardId = board.id }
                .onSubmit { editingBoardId = nil }
            } else {
                Text(board.title)
                    .lineLimit(1)
            }

            Spacer()

            Menu {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("アイコンを変更", systemImage: "photo")
                }
                Button("名称を変更") { editingBoardId = board.id; focusedBoardId = board.id }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("削除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.medium)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // Select the board row (even while editing we keep selection coherent)
            selectedBoard = board
            onSelect()
        }
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            Task { @MainActor in
                if let data = try? await newValue.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    blockStore.updateBoardIcon(boardId: board.id, image: uiImage)
                }
            }
        }
        .alert("ボードを削除しますか？", isPresented: $showDeleteConfirm) {
            Button("削除", role: .destructive) {
                deleteBoard()
            }
            Button("キャンセル", role: .cancel) { }
        } message: {
            Text("このボードに紐づくポスト・ブロックの boardId は「未所属」に移動します。")
        }
    }

    private func deleteBoard() {
        // Reassign all posts/blocks under this board to the Unassigned board
        let targetId = board.id
        let unassigned = Block.unassignedBoardId
        for blk in blockStore.blocks {
            guard blk.boardId == targetId else { continue }
            if let idx = blockStore.index(of: blk.id) {
                var updated = blockStore.blocks[idx]
                updated.boardId = unassigned
                blockStore.replace(updated)
            }
        }
        // Remove the board block itself
        blockStore.remove(id: targetId)
        blockStore.saveBlocks()
        // If this board was selected, reset to default timeline
        if selectedBoard?.id == targetId {
            selectedBoard = nil
        }
    }
}
