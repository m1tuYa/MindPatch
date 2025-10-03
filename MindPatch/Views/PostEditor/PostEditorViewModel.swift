import SwiftUI
import PencilKit

/// PostEditor の操作ロジック/状態をまとめる ViewModel
@MainActor
final class PostEditorViewModel: ObservableObject {
    // MARK: - Published States (元 PostEditorView の @State を移管)
    @Published var post: Block
    @Published var focusedBlockId: UUID?
    @Published var preservedFocusId: UUID?
    @Published var isHandwritingMode: Bool = false
    @Published var canvasView: PKCanvasView = PKCanvasView()

    @Published var showBoardPopover: Bool = false
    @Published var shouldResetScroll: Bool = false
    @Published var contentVersion: Int = 0

    // ヘッダのポップオーバ矢印判定などで利用（必要に応じて書き換え可）
    let topThreshold: CGFloat = 120

    // MARK: - Dependencies
    private var blockStore: BlockStore!

    // MARK: - Init
    init(post: Block, blockStore: BlockStore? = nil) {
        self.post = post
        self.blockStore = blockStore
    }

    func inject(blockStore: BlockStore) {
        if self.blockStore == nil {
            self.blockStore = blockStore
        }
    }

    // MARK: - Derived
    var blocksForPost: [Block] {
        blockStore.blocks.filter { $0.postId == post.id }
    }

    // MARK: - Public Operations (画面から呼ぶアクション)
    enum AddTrigger { case emptyTap, plusButton }

    func addBlock(trigger: AddTrigger) {
        // 空白タップではまずポストのメタを保存
        if trigger == .emptyTap {
            persistPost()
        }

        // --- Empty space tap override ---
        if trigger == .emptyTap {
            if let last = blocksForPost.last {
                if last.type == .image {
                    let newBlock = Block(
                        id: UUID(),
                        type: .text,
                        content: "",
                        parentId: last.parentId,
                        postId: post.id,
                        boardId: last.boardId,
                        order: last.order + 1
                    )
                    blockStore.insert(newBlock, after: last.id)
                    focusedBlockId = newBlock.id
                    blockStore.saveBlocks()
                    return
                } else {
                    focusedBlockId = last.id
                    blockStore.saveBlocks()
                    return
                }
            } else {
                // ブロックが一つもない
                let newBlock = blockStore.createBlock(for: post.id, type: .text)
                focusedBlockId = newBlock.id
                blockStore.saveBlocks()
                return
            }
        }
        // --- End override ---

        // 何かにフォーカスしているならその直下に
        if let focusedId = focusedBlockId,
           let idx = blockStore.blocks.firstIndex(where: { $0.id == focusedId && $0.postId == post.id }) {
            let curr = blockStore.blocks[idx]
            let baseType = curr.type
            let newType: BlockType = (trigger == .plusButton && baseType == .image) ? .text : baseType
            let newBlock = Block(
                id: UUID(),
                type: newType,
                content: "",
                parentId: curr.parentId,
                postId: post.id,
                boardId: curr.boardId,
                order: curr.order + 1
            )
            blockStore.insert(newBlock, after: focusedId)
            focusedBlockId = newBlock.id
            blockStore.saveBlocks()
            return
        }

        // 末尾に1つ（なければ先頭に）
        if let last = blocksForPost.last {
            let newBlock = Block(
                id: UUID(),
                type: .text,
                content: "",
                parentId: last.parentId,
                postId: post.id,
                boardId: last.boardId,
                order: last.order + 1
            )
            blockStore.insert(newBlock, after: last.id)
            focusedBlockId = newBlock.id
            blockStore.saveBlocks()
        } else {
            let newBlock = blockStore.createBlock(for: post.id, type: .text)
            focusedBlockId = newBlock.id
            blockStore.saveBlocks()
        }
    }

    func persistPost() {
        blockStore.replace(post)
        blockStore.saveBlocks()
    }

    func assignPostAndBlocks(to boardId: UUID) {
        // update local state first
        post.boardId = boardId
        blockStore.replace(post)
        // update blocks under this post
        let ids = blockStore.blocks.filter { $0.postId == post.id }.map { $0.id }
        for id in ids {
            if let idx = blockStore.index(of: id) {
                var b = blockStore.blocks[idx]
                b.boardId = boardId
                blockStore.replace(b)
            }
        }
        blockStore.saveBlocks()
    }

    @discardableResult
    func insertNewBlockBelow(_ id: UUID) -> UUID? {
        guard let index = blockStore.blocks.firstIndex(where: { $0.id == id && $0.postId == post.id }) else { return nil }
        let current = blockStore.blocks[index]
        let newBlock = Block(
            id: UUID(),
            type: current.type,
            content: "",
            parentId: current.parentId,
            postId: post.id,
            boardId: current.boardId,
            order: current.order + 1
        )
        blockStore.insert(newBlock, after: id)
        blockStore.saveBlocks()
        return newBlock.id
    }

    // MARK: - Handwriting
    @discardableResult
    func finalizeHandwritingIfNeeded(lock: Bool = true) -> Bool {
        guard isHandwritingMode, !canvasView.drawing.bounds.isEmpty else { return false }
        let fullImage = canvasView.drawing.image(from: canvasView.bounds, scale: UIScreen.main.scale)
        if let trimmed = trimBottomTransparent(from: fullImage) {
            let filename = saveImageToDocuments(trimmed)
            if let lastBlock = blocksForPost.last {
                let imageBlock = Block(
                    id: UUID(),
                    type: .image,
                    content: filename,
                    parentId: lastBlock.parentId,
                    postId: lastBlock.postId,
                    boardId: lastBlock.boardId,
                    order: lastBlock.order + 1
                )
                blockStore.insert(imageBlock, after: lastBlock.id)
                blockStore.saveBlocks()
            } else {
                // ブロックがまだ無い場合は最初の画像ブロックとして追加
                let imageBlock = blockStore.createBlock(for: post.id, type: .image)
                if let idx = blockStore.index(of: imageBlock.id) {
                    var b = blockStore.blocks[idx]
                    b.content = filename
                    blockStore.replace(b)
                    blockStore.saveBlocks()
                }
            }
        }
        // 次の描写用にキャンバスをリセット
        canvasView.drawing = PKDrawing()
        if lock { isHandwritingMode = false }
        return true
    }

    func toggleHandwritingMode() {
        if isHandwritingMode {
            // ON → OFF
            _ = finalizeHandwritingIfNeeded(lock: true)
            if isHandwritingMode { // 空キャンバス時 finalize が何もしないのでOFFを保証
                isHandwritingMode = false
            }
            // One-shot reset when turning canvas OFF
            shouldResetScroll = true
            DispatchQueue.main.async { self.shouldResetScroll = false }
            // Restore focus
            if let restoreId = preservedFocusId {
                focusedBlockId = restoreId
                preservedFocusId = nil
            }
        } else {
            // OFF → ON
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            isHandwritingMode = true
            // Preserve focus and clear to suppress BlockEditorView auto-scroll
            preservedFocusId = focusedBlockId
            focusedBlockId = nil
            // One-shot reset when turning canvas ON
            shouldResetScroll = true
            DispatchQueue.main.async { self.shouldResetScroll = false }
        }
        contentVersion &+= 1
    }

    // MARK: - Imaging helpers
    func trimBottomTransparent(from image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        guard let dataProvider = cgImage.dataProvider else { return nil }
        guard let pixelData = dataProvider.data else { return nil }
        let data: UnsafePointer<UInt8> = CFDataGetBytePtr(pixelData)

        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = 4

        var cropHeight = height
        outerLoop: for y in stride(from: height - 1, through: 0, by: -1) {
            for x in 0 ..< width {
                let pixelIndex = (y * width + x) * bytesPerPixel
                let alpha = data[pixelIndex + 3]
                if alpha != 0 {
                    break outerLoop
                }
            }
            cropHeight -= 1
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: cropHeight)
        guard let croppedCgImage = cgImage.cropping(to: rect) else { return nil }
        return UIImage(cgImage: croppedCgImage, scale: image.scale, orientation: image.imageOrientation)
    }

    func saveImageToDocuments(_ image: UIImage) -> String {
        let filename = UUID().uuidString + ".png"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(filename)
        if let data = image.pngData() {
            try? data.write(to: url)
        }
        return filename
    }
}
