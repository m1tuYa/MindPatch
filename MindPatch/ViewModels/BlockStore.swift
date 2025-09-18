import Foundation
import Combine
import SwiftUI
import UIKit

// MARK: - Repository abstraction (non-breaking)
// Use a new name to avoid collision with existing `BlockRepository` static helpers used elsewhere.
protocol BlocksRepository {
    func loadFromDocuments() -> [Block]?
    func loadSample() -> [Block]
    func saveToDocuments(_ blocks: [Block]) throws
    var documentFileURL: URL { get }
}

// MARK: - Thread indexing helpers
extension BlockStore {
    func posts(inThreadRoot root: UUID) -> [Block] {
        blocks.filter { $0.isPost && $0.threadRootId == root }
              .sorted { (a, b) in
                  if let sa = a.threadSeq, let sb = b.threadSeq, sa != sb { return sa < sb }
                  let ad = a.createdAt ?? a.updatedAt ?? .distantPast
                  let bd = b.createdAt ?? b.updatedAt ?? .distantPast
                  return ad < bd
              }
    }

    func maxSeq(forRoot root: UUID) -> Int? {
        posts(inThreadRoot: root).compactMap { $0.threadSeq }.max()
    }

    func findNext(wherePrev prevId: UUID) -> Block? {
        blocks.first { $0.isPost && $0.threadPrevId == prevId }
    }

    func findPost(by id: UUID) -> Block? {
        blocks.first { $0.id == id && $0.isPost }
    }

    // MARK: - Relationship creation APIs
    @discardableResult
    func createThreadNext(after post: Block) -> Block {
        precondition(post.isPost, "createThreadNext requires a post")
        let root = post.threadRootId ?? post.id
        let nextSeq = (maxSeq(forRoot: root) ?? 0) + 1
        var new = createPost(boardId: post.boardId)
        new.threadRootId = root
        new.threadPrevId = post.id
        new.threadSeq = nextSeq
        replace(new)
        // Create an empty first content block for the new post so users can edit Blocks (not Post text)
        _ = createBlockAtStart(for: new.id, type: .text)
        saveBlocks()
        return new
    }

    @discardableResult
    func createBranch(from block: Block) -> Block {
        var post = createPost(boardId: block.boardId)
        // Postは本文を持たないため、テキストはBlockとして作成
        post.branchParentBlockId = block.id
        replace(post)

        // 元ブロックのタイプと内容を引き継いだ子ブロックを作成
        var first = createBlockAtStart(for: post.id, type: block.type)
        first.content = block.content
        replace(first)

        saveBlocks()
        return post
    }

    @discardableResult
    func createQuote(from parent: Block) -> Block {
        precondition(parent.isPost, "createQuote requires a parent post")
        var post = createPost(boardId: parent.boardId)

        // 親ポストの先頭コンテンツブロックのテキストを引用元として取得
        let firstSourceText = blocks
            .first { $0.postId == parent.id && $0.type != .post && $0.type != .board }?
            .content ?? ""
        let quote = firstSourceText.isEmpty ? "引用" : "引用: \(firstSourceText)"

        // Postは本文を持たないため、引用文はBlockとして作成
        var first = createBlockAtStart(for: post.id, type: .text)
        first.content = quote
        replace(first)

        post.quoteParentPostId = parent.id
        replace(post)
        saveBlocks()
        return post
    }

    // MARK: - Minimal validation
    func validateRelationships() {
        let posts = blocks.filter { $0.isPost }
        var seqSet = Set<String>()
        for p in posts {
            if let root = p.threadRootId {
                if p.threadPrevId == nil && root != p.id {
                    // ルートなのに self.id 以外を指している → 自動修正
                    if let idx = index(of: p.id) {
                        var fix = blocks[idx]
                        fix.threadRootId = p.id
                        blocks[idx] = fix
                    }
                }
                if let s = p.threadSeq {
                    let key = "\(root.uuidString)#\(s)"
                    assert(!seqSet.contains(key), "Duplicate (root, seq): \(key)")
                    seqSet.insert(key)
                }
            }
            if let qp = p.quoteParentPostId {
                assert(findPost(by: qp) != nil, "Invalid quoteParentPostId for \(p.id)")
            }
            if let bp = p.branchParentBlockId {
                assert(blocks.contains(where: { $0.id == bp }), "Invalid branchParentBlockId for \(p.id)")
            }
        }
    }
}

// Default JSON repository that reads/writes blockData.json atomically.
// Internally, it can still reuse existing static helpers if needed later.
struct JSONBlocksRepository: BlocksRepository {
    private let fm = FileManager.default

    var documentDirectoryURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var documentFileURL: URL {
        documentDirectoryURL.appendingPathComponent("blockData.json")
    }
    private var sampleFileURL: URL? {
        // If you have a bundled sample file, adjust this as appropriate.
        // Fallback: nil -> callers should provide sample blocks programmatically.
        nil
    }

    func loadFromDocuments() -> [Block]? {
        guard fm.fileExists(atPath: documentFileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: documentFileURL)
            return try JSONDecoder().decode([Block].self, from: data)
        } catch {
            print("❌ JSONBlocksRepository.loadFromDocuments error:", error)
            return nil
        }
    }

    func loadSample() -> [Block] {
        // Try bundled sample JSON if present, otherwise fallback to existing static repository or minimal seed.
        if let sampleFileURL, let data = try? Data(contentsOf: sampleFileURL), let blocks = try? JSONDecoder().decode([Block].self, from: data) {
            return blocks
        }
        // Fallback: use existing static helpers if they exist, otherwise return empty.
        if let blocks = BlockRepository.loadBlocksFromDocumentDirectory() {
            return blocks
        } else {
            return BlockRepository.loadBlocks()
        }
    }

    func saveToDocuments(_ blocks: [Block]) throws {
        let data = try JSONEncoder().encode(blocks)
        // Atomic write: write to a temp file and replace
        let tmpURL = documentDirectoryURL.appendingPathComponent(UUID().uuidString + ".tmp")
        try data.write(to: tmpURL, options: .atomic)
        if fm.fileExists(atPath: documentFileURL.path) {
            _ = try fm.replaceItemAt(documentFileURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: documentFileURL)
        }
    }
}

// MARK: - Store
@MainActor
final class BlockStore: ObservableObject {
    @Published private(set) var blocks: [Block] = []

    private let repo: BlocksRepository
    private var saveWorkItem: DispatchWorkItem?

    init(repo: BlocksRepository = JSONBlocksRepository()) {
        self.repo = repo
        loadBlocks()
    }

    // MARK: Load / Save
    func loadBlocks() {
        if let saved = repo.loadFromDocuments() {
            self.blocks = saved
        } else {
            self.blocks = repo.loadSample()
            try? repo.saveToDocuments(self.blocks)
        }
    }

    func scheduleSave(after delay: TimeInterval = 0.5) {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func saveNow() {
        do {
            try repo.saveToDocuments(self.blocks)
        } catch {
            print("❌ BlockStore.saveNow failed:", error)
        }
    }

    // Backward-compatible callsite
    func saveBlocks() {
        scheduleSave()
    }

    // MARK: Query helpers
    func posts(boardId: UUID?) -> [Block] {
        // 「未所属ポスト」（システム予約のダミーポスト）は常に除外
        let allPosts = blocks.filter {
            $0.type == .post
            && $0.status != "system"
            && $0.id != Block.unassignedPostId
        }
        // boardId 指定時はそのボードのポストのみ、未指定なら全ボードの通常ポストを返す
        if let boardId = boardId {
            return allPosts.filter { $0.boardId == boardId }
        } else {
            return allPosts
        }
    }

    func blocks(for postId: UUID) -> [Block] {
        blocks.filter { $0.postId == postId && $0.type != .post && $0.type != .board }
    }

    func boardBlock(for boardId: UUID?) -> Block? {
        guard let boardId else { return nil }
        return blocks.first { $0.id == boardId && $0.type == .board }
    }

    func index(of id: UUID) -> Int? {
        blocks.firstIndex { $0.id == id }
    }

    func binding(for id: UUID) -> Binding<Block>? {
        guard let i = index(of: id) else { return nil }
        return Binding<Block>(
            get: { self.blocks[i] },
            set: { newValue in
                self.blocks[i] = newValue
                self.scheduleSave()
            }
        )
    }

    // MARK: Single-item helpers
    func add(_ block: Block) {
        blocks.append(block)
        scheduleSave()
    }

    func replace(_ block: Block) {
        if let i = index(of: block.id), i < blocks.count {
            blocks[i] = block
            scheduleSave()
        }
    }

    func remove(id: UUID) {
        blocks.removeAll { $0.id == id }
        scheduleSave()
    }

    // MARK: Mutations (consistency enforced here)
    @discardableResult
    func createPost(boardId: UUID?) -> Block {
        let now = Date()
        let post = Block(
            id: UUID(),
            type: .post,
            content: "",
            parentId: nil,
            postId: nil,
            boardId: boardId ?? Block.unassignedBoardId,
            order: (blocks.map { $0.order }.max() ?? 0) + 10,
            createdAt: now,
            updatedAt: now,
            status: "draft",
            tags: nil,
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: nil
        )
        blocks.append(post)
        scheduleSave()
        return post
    }

    @discardableResult
    func createBlock(for postId: UUID, type: BlockType = .text) -> Block {
        let now = Date()
        let block = Block(
            id: UUID(),
            type: type,
            content: "",
            parentId: nil,
            postId: postId,
            boardId: nil,
            order: (blocks.filter { $0.postId == postId }.map { $0.order }.max() ?? 0) + 10,
            createdAt: now,
            updatedAt: now,
            status: "draft",
            tags: nil,
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: nil
        )
        blocks.append(block)
        scheduleSave()
        return block
    }

    // Insert a block right after a target block id
    func insert(_ block: Block, after afterId: UUID) {
        if let idx = index(of: afterId) {
            blocks.insert(block, at: idx + 1)
            scheduleSave()
        }
    }

    // Insert as the first content block of a post
    func insertAtStart(_ block: Block, for postId: UUID) {
        if let firstIdx = blocks.firstIndex(where: { $0.postId == postId }) {
            blocks.insert(block, at: firstIdx)
        } else {
            blocks.append(block)
        }
        scheduleSave()
    }

    @discardableResult
    func createBlockAtStart(for postId: UUID, type: BlockType = .text) -> Block {
        let now = Date()
        let block = Block(
            id: UUID(),
            type: type,
            content: "",
            parentId: nil,
            postId: postId,
            boardId: nil,
            order: (blocks.filter { $0.postId == postId }.map { $0.order }.min() ?? 0) - 1,
            createdAt: now,
            updatedAt: now,
            status: "draft",
            tags: nil,
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: nil
        )
        insertAtStart(block, for: postId)
        return block
    }

    /// Create a content block at the end (最大order+10) of the specified post and persist (debounced)
    @discardableResult
    func createBlockAtEnd(for postId: UUID, type: BlockType = .text) -> Block {
        let now = Date()
        // 既存 post 内ブロックの最大 order を取得し、その +10 を末尾として採用
        let maxOrder = blocks
            .filter { $0.postId == postId && $0.type != .post && $0.type != .board }
            .map { $0.order }
            .max() ?? 0
        let block = Block(
            id: UUID(),
            type: type,
            content: "",
            parentId: nil,
            postId: postId,
            boardId: nil,
            order: maxOrder + 10,
            createdAt: now,
            updatedAt: now,
            status: "draft",
            tags: nil,
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: nil
        )
        blocks.append(block)
        scheduleSave()
        return block
    }

    // Update parent relationship safely
    func setParent(of id: UUID, to parentId: UUID?) {
        if let idx = index(of: id) {
            blocks[idx].parentId = parentId
            scheduleSave()
        }
    }

    func deleteBlock(id: UUID) {
        remove(id: id)
    }

    // MARK: - Boards
    /// Create a new Board block and persist it. Returns the created block.
    @discardableResult
    func createBoard(title: String = "新規ボード", iconUrl: String? = nil) -> Block {
        let now = Date()
        var props: [String: AnyCodable]? = nil
        if let iconUrl {
            props = ["iconUrl": AnyCodable(iconUrl)]
        }
        let board = Block(
            id: UUID(),
            type: .board,
            content: title,
            parentId: nil,
            postId: nil,
            boardId: nil,
            order: (blocks.filter { $0.type == .board }.map { $0.order }.max() ?? 0) + 10,
            createdAt: now,
            updatedAt: now,
            status: "draft",
            tags: nil,
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: props
        )
        blocks.append(board)
        scheduleSave()
        return board
    }

    /// Rename board title and persist.
    func renameBoard(id: UUID, to newTitle: String) {
        guard let idx = blocks.firstIndex(where: { $0.id == id && $0.type == .board }) else { return }
        blocks[idx].content = newTitle
        blocks[idx].updatedAt = Date()
        scheduleSave()
    }

    // MARK: - Board icon update (save image to Documents/BoardIcons and update props.iconUrl)
    @MainActor func updateBoardIcon(boardId: UUID, image: UIImage) {
        // Ensure target board exists
        guard let idx = blocks.firstIndex(where: { $0.id == boardId && $0.type == .board }) else { return }

        // Prepare directory and path
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let iconsDir = docs.appendingPathComponent("BoardIcons", isDirectory: true)
        try? fm.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        // Use deterministic filename so later overwrites update the same path
        let filename = boardId.uuidString + ".png"
        let fileURL = iconsDir.appendingPathComponent(filename)

        // Write PNG atomically
        if let data = image.pngData() {
            let tmp = iconsDir.appendingPathComponent(UUID().uuidString + ".tmp")
            do {
                try data.write(to: tmp, options: .atomic)
                if fm.fileExists(atPath: fileURL.path) {
                    _ = try fm.replaceItemAt(fileURL, withItemAt: tmp)
                } else {
                    try fm.moveItem(at: tmp, to: fileURL)
                }
            } catch {
                try? fm.removeItem(at: tmp)
                print("❌ updateBoardIcon write failed:", error)
            }
        }

        // Update props.iconUrl to relative path "BoardIcons/<uuid>.png"
        var b = blocks[idx]
        var props = b.props ?? [:]
        // props is [String: AnyCodable]
        props["iconUrl"] = AnyCodable("BoardIcons/\(filename)")
        b.props = props
        blocks[idx] = b

        // Invalidate loader cache using the same cache key (relative iconUrl)
        BoardIconLoader.shared.invalidate(for: "BoardIcons/\(filename)")

        scheduleSave()
    }
}
