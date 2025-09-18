import SwiftUI
import PencilKit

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

// MARK: - Zoomable + Scrollable SwiftUI container
struct ZoomHostingScrollView<Content: View>: UIViewControllerRepresentable {
    var minScale: CGFloat = 0.5
    var maxScale: CGFloat = 4.0
    var resetZoomOnUpdate: Bool = false
    var version: Int = 0
    @ViewBuilder var content: () -> Content

    func makeCoordinator() -> Coordinator { Coordinator(minScale: minScale, maxScale: maxScale, version: version) }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()

        // UIScrollView setup
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: vc.view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor)
        ])

        scroll.minimumZoomScale = minScale
        scroll.maximumZoomScale = maxScale
        scroll.zoomScale = 1.0
        scroll.bouncesZoom = false
        scroll.alwaysBounceVertical = true
        scroll.alwaysBounceHorizontal = false
        scroll.showsVerticalScrollIndicator = true
        scroll.showsHorizontalScrollIndicator = true
        scroll.contentInsetAdjustmentBehavior = .automatic
        scroll.delegate = context.coordinator

        if #available(iOS 13.4, *) {
            // Allow finger (.direct) touches to control scrolling/zooming, but exclude .pencil
            scroll.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            if let pinch = scroll.pinchGestureRecognizer {
                pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            }
        }

        // Host SwiftUI hierarchy directly in the scroll view
        let host = UIHostingController(rootView: content())
        vc.addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        scroll.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            // Fit width to scroll frame so content takes device width and grows vertically
            host.view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        host.didMove(toParent: vc)

        context.coordinator.scrollView = scroll
        context.coordinator.hostingController = host
        context.coordinator.zoomTargetView = host.view

        return vc
    }

    func updateUIViewController(_ vc: UIViewController, context: Context) {
        guard let host = context.coordinator.hostingController,
              let scroll = context.coordinator.scrollView else { return }
        if context.coordinator.currentVersion != version {
            host.rootView = content()
            context.coordinator.currentVersion = version
        }
        if resetZoomOnUpdate {
            if scroll.zoomScale != 1.0 {
                scroll.setZoomScale(1.0, animated: false)
            }
            // 上端が見切れる初期位置ズレを確実にリセット
            let target = CGPoint(x: -scroll.adjustedContentInset.left,
                                 y: -scroll.adjustedContentInset.top)
            if scroll.contentOffset != target {
                scroll.setContentOffset(target, animated: false)
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let minScale: CGFloat
        let maxScale: CGFloat
        weak var scrollView: UIScrollView?
        weak var hostingController: UIHostingController<Content>?
        weak var zoomTargetView: UIView?
        var currentVersion: Int

        init(minScale: CGFloat, maxScale: CGFloat, version: Int) {
            self.minScale = minScale
            self.maxScale = maxScale
            self.currentVersion = version
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { zoomTargetView }
        // No double-tap zoom recognizer added → effectively disabled

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let clamped = min(max(scrollView.zoomScale, minScale), maxScale)
            if scrollView.zoomScale != clamped {
                scrollView.setZoomScale(clamped, animated: false)
            }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            let clamped = min(max(scale, minScale), maxScale)
            if scale != clamped {
                scrollView.setZoomScale(clamped, animated: false)
            }
        }
    }
}

// NOTE: PostEditorView is now intended to be presented full-screen only. Any sheet-based presentation should be migrated to fullScreenCover or push navigation.
struct PostEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var blockStore: BlockStore
    // @Environment(\.safeAreaInsets) private var safeAreaInsets
    @State var post: Block
    /// 新規ポスト作成遷移かどうか（既存編集のときは false のまま）
    let isNew: Bool
    let boardBlock: Block?
    let onSave: (Block, [Block]) -> Void
    let dismissLabel: String
    let showsDismiss: Bool

    init(
        post: Block,
        isNew: Bool = false,
        boardBlock: Block?,
        onSave: @escaping (Block, [Block]) -> Void,
        dismissLabel: String = "キャンセル",
        showsDismiss: Bool = true
    ) {
        self._post = State(initialValue: post)
        self.isNew = isNew
        self.boardBlock = boardBlock
        self.onSave = onSave
        self.dismissLabel = dismissLabel
        self.showsDismiss = showsDismiss
    }

    @State private var focusedBlockId: UUID?
    @State private var preservedFocusId: UUID?
    @State private var isHandwritingMode = false
    @State private var canvasView = PKCanvasView()

    @State private var showBoardPopover = false
    @State private var boardIconFrame: CGRect = .zero
    @State private var shouldResetScroll = false
    @State private var contentVersion: Int = 0

    private let topThreshold: CGFloat = 120

    // MARK: - Unified block insertion entrypoints
    private enum AddTrigger { case emptyTap, plusButton }

    /// 空白タップ / プラスボタン すべての入口をここに集約
    private func addBlock(trigger: AddTrigger) {
        // 空白タップ時は先にポストのメタを保存（ボードIDなど）
        if trigger == .emptyTap { persistPost() }

        // --- Empty space tap behavior override ---
        if trigger == .emptyTap {
            if let last = blocksForPost.last {
                if last.type == .image {
                    // 最後が image → text ブロックを新規追加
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
                    // 最後が image 以外 → 追加せず最後のブロックへフォーカス
                    focusedBlockId = last.id
                    blockStore.saveBlocks()
                    return
                }
            } else {
                // ブロックが一つもない → text の新規ブロックを先頭に作成
                let newBlock = blockStore.createBlock(for: post.id, type: .text)
                focusedBlockId = newBlock.id
                blockStore.saveBlocks()
                return
            }
        }
        // --- End of empty space override ---

        // いずれかのブロックにフォーカスしている場合は、その直下に挿入
        if let focusedId = focusedBlockId, let idx = blockStore.blocks.firstIndex(where: { $0.id == focusedId && $0.postId == post.id }) {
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

        // 何もフォーカスがないときは、末尾に 1 つ作る（なければ先頭を作る）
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

    /// 現在のポスト内容を BlockStore に反映して保存
    private func persistPost() {
        // BlockStore に同一 ID のエントリがあれば置き換えて保存
        blockStore.replace(post)
        blockStore.saveBlocks()
    }

    private var availableBoards: [Board] {
        blockStore.blocks
            .filter { $0.type == .board }
            .map { Board(block: $0) }
    }

    private func assignPostAndBlocks(to boardId: UUID) {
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

    private func createBoard(title: String, iconUrl: String?) -> Block? {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let board = Block(
            id: UUID(),
            type: .board,
            content: title,
            parentId: nil,
            postId: nil,
            boardId: nil,
            order: 0
        )
        // If your Block supports props assignment for iconUrl, wire it here later.
        blockStore.add(board)
        blockStore.saveBlocks()
        return board
    }

    private var blocksForPost: [Block] {
        blockStore.blocks.filter { $0.postId == post.id }
    }

    var body: some View {
        return NavigationView {
            Group {
                if isHandwritingMode {
                    ZoomHostingScrollView(minScale: 1.0, maxScale: 4.0, resetZoomOnUpdate: shouldResetScroll, version: contentVersion) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .center, spacing: 8) {
                                Button {
                                    showBoardPopover.toggle()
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

                                let boardTitle: String = {
                                    if let boardBlock { return Board(block: boardBlock).title }
                                    return "（ボード未設定）"
                                }()
                                Text(boardTitle)
                                    .font(.body)
                                    .fontWeight(.semibold)

                                Text((post.createdAt ?? Date()).formatted(.dateTime.year().month().day().hour().minute()))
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

                            BlockEditorView(
                                postId: post.id,
                                focusedBlockId: $focusedBlockId,
                                onDuplicate: { blk in
                                    var duplicated = blk
                                    duplicated.id = UUID()
                                    blockStore.insert(duplicated, after: blk.id)
                                    blockStore.saveBlocks()
                                },
                                onDelete: { id in
                                    blockStore.deleteBlock(id: id)
                                    let siblings = blockStore.blocks.filter { $0.postId == post.id }
                                    focusedBlockId = siblings.dropLast().last?.id
                                    blockStore.saveBlocks()
                                }
                            )
                            .allowsHitTesting(!isHandwritingMode)

                            if isHandwritingMode {
                                HStack(alignment: .center, spacing: 0) {
                                    Color.clear
                                        .frame(width: 20)
                                        .padding(.trailing, 4)

                                    HandwritingCanvasView(canvasView: $canvasView)
                                        .zIndex(1)
                                }
                            }

                            if !isHandwritingMode {
                                Color.clear
                                    .frame(height: 80)
                                    .contentShape(Rectangle())
                                    .onTapGesture { addBlock(trigger: .emptyTap) }
                            }

                            Spacer(minLength: 32)
                        }
                        .contentShape(Rectangle())
                        .padding(.horizontal)
                    }
                } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 8) {
                            Button {
                                showBoardPopover.toggle()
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

                            let boardTitle: String = {
                                if let boardBlock { return Board(block: boardBlock).title }
                                return "（ボード未設定）"
                            }()
                            Text(boardTitle)
                                .font(.body)
                                .fontWeight(.semibold)

                            Text((post.createdAt ?? Date()).formatted(.dateTime.year().month().day().hour().minute()))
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

                        BlockEditorView(
                            postId: post.id,
                            focusedBlockId: $focusedBlockId,
                            onDuplicate: { blk in
                                var duplicated = blk
                                duplicated.id = UUID()
                                blockStore.insert(duplicated, after: blk.id)
                                blockStore.saveBlocks()
                            },
                            onDelete: { id in
                                blockStore.deleteBlock(id: id)
                                let siblings = blockStore.blocks.filter { $0.postId == post.id }
                                focusedBlockId = siblings.dropLast().last?.id
                                blockStore.saveBlocks()
                            }
                        )
                        .allowsHitTesting(!isHandwritingMode)

                        if isHandwritingMode {
                            HStack(alignment: .center, spacing: 0) {
                                Color.clear
                                    .frame(width: 20)
                                    .padding(.trailing, 4)

                                HandwritingCanvasView(canvasView: $canvasView)
                                    .zIndex(1)
                            }
                        }

                        if !isHandwritingMode {
                            Color.clear
                                .frame(height: 80)
                                .contentShape(Rectangle())
                                .onTapGesture { addBlock(trigger: .emptyTap) }
                        }

                        Spacer(minLength: 32)
                    }
                    .contentShape(Rectangle())
                    .padding(.horizontal)
                }
                .id(contentVersion)
                .onAppear {
                    if isNew && blocksForPost.isEmpty {
                        let newBlock = blockStore.createBlockAtStart(for: post.id, type: .text)
                        focusedBlockId = newBlock.id
                        blockStore.saveBlocks()
                    }
                    if shouldResetScroll == false {
                        shouldResetScroll = true
                        DispatchQueue.main.async { shouldResetScroll = false }
                    }
                }
            } // end else
            } // end Group
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 左端：キャンセル
                if showsDismiss {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(dismissLabel) {
                            dismiss()
                        }
                    }
                }
                // 右上：ポスト
                ToolbarItem(placement: .confirmationAction) {
                    Button("ポスト") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        _ = finalizeHandwritingIfNeeded(lock: true)
                        persistPost()
                        onSave(post, blocksForPost)
                        dismiss()
                    }
                }
                // 右上：手書き切替
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        toggleHandwritingMode()
                    } label: {
                        Image(systemName: isHandwritingMode ? "pencil.slash" : "pencil")
                    }
                }
                // 右上：ブロック追加
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        if isHandwritingMode {
                            // 手書きモード中の + 押下：
                            // 1) 何か描いていれば既存挙動（保存してOFF→ON）
                            // 2) 何も描いていなければ、OFFにして空ブロックを1つ追加→すぐON
                            let wasEmpty = canvasView.drawing.bounds.isEmpty
                            toggleHandwritingMode() // ON→OFF（何も無くても必ずOFFになる）
                            if wasEmpty {
                                addBlock(trigger: .plusButton) // 空ブロックを末尾に追加（フォーカス付与含む）
                            }
                            DispatchQueue.main.async {
                                toggleHandwritingMode() // OFF→ON（フォーカス退避、ズーム/オフセットのワンショット初期化）
                            }
                        } else {
                            addBlock(trigger: .plusButton)
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // Helper methods for PostEditorView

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
    
    /// 手書きキャンバスに描画があれば画像化して保存し、必要に応じてロック（手書きモードOFF）する
    @discardableResult
    private func finalizeHandwritingIfNeeded(lock: Bool = true) -> Bool {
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
            // ON → OFF: 何か描いていれば保存してロック / 何もなくても確実にOFFへ
            _ = finalizeHandwritingIfNeeded(lock: true)
            if isHandwritingMode { // 空キャンバス時は finalize が何もしないため、ここでOFFを保証
                isHandwritingMode = false
            }
            // One-shot reset when turning canvas OFF
            shouldResetScroll = true
            DispatchQueue.main.async { shouldResetScroll = false }
            // Restore focus after handwriting mode ends
            if let restoreId = preservedFocusId {
                focusedBlockId = restoreId
                preservedFocusId = nil
            }
        } else {
            // OFF → ON: 表示処理
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            isHandwritingMode = true
            // Preserve current focus and clear it to suppress auto-scroll in BlockEditorView
            preservedFocusId = focusedBlockId
            focusedBlockId = nil
            // One-shot reset when turning canvas ON
            shouldResetScroll = true
            DispatchQueue.main.async { shouldResetScroll = false }
        }
        contentVersion &+= 1
    }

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
                            .onTapGesture { onPicked(board.id) }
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
