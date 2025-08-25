import Foundation

enum BlockType: String, Codable {
    case board, post, text, heading1, heading2, list, checkbox, numberedList, image
}

extension Block {
    static let unassignedBoardId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    static let unassignedPostId = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static func emptyPost() -> Block {
        Block(
            id: UUID(),
            type: .post,
            content: "",
            parentId: nil,
            postId: nil,
            boardId: Block.unassignedBoardId,
            listGroupId: nil,
            order: 0,
            createdAt: Date(),
            updatedAt: Date(),
            status: "draft",
            tags: [],
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: [:]
        )
    }

    static func emptyTextBlock(postId: UUID) -> Block {
        Block(
            id: UUID(),
            type: .text,
            content: "",
            parentId: nil,
            postId: postId,
            boardId: Block.unassignedBoardId,
            listGroupId: nil,
            order: 0,
            createdAt: Date(),
            updatedAt: Date(),
            status: "draft",
            tags: [],
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: [:]
        )
    }

    static func placeholder(id: UUID) -> Block {
        Block(
            id: id,
            type: .text,
            content: "",
            parentId: nil,
            postId: nil,
            boardId: Block.unassignedBoardId,
            listGroupId: nil,
            order: 0,
            createdAt: Date(),
            updatedAt: Date(),
            status: "placeholder",
            tags: [],
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: [:]
        )
    }

    static func unassignedPost(forBoard boardId: UUID) -> Block {
        Block(
            id: unassignedPostId,
            type: .post,
            content: "未所属ポスト",
            parentId: nil,
            postId: nil,
            boardId: boardId,
            listGroupId: nil,
            order: 0,
            createdAt: Date(),
            updatedAt: Date(),
            status: "system",
            tags: [],
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: ["isSystemReserved": AnyCodable(true)]
        )
    }

    static func unassignedBoard() -> Block {
        Block(
            id: Block.unassignedBoardId,
            type: .board,
            content: "未所属ボード",
            parentId: nil,
            postId: nil,
            boardId: nil,
            listGroupId: nil,
            order: 0,
            createdAt: Date(),
            updatedAt: Date(),
            status: "system",
            tags: [],
            isPinned: false,
            isCollapsed: false,
            style: nil,
            props: ["isSystemReserved": AnyCodable(true)]
        )
    }
}

struct Block: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var type: BlockType
    var content: String
    var parentId: UUID?
    var postId: UUID?
    var boardId: UUID?
    var listGroupId: UUID?
    var order: Float
    var createdAt: Date?
    var updatedAt: Date?
    var status: String? // "draft", "published", "archived"
    var tags: [String]?
    var isPinned: Bool?
    var isCollapsed: Bool?
    var style: String?
    var props: [String: AnyCodable]?

    // MARK: - Relationship props (typed accessors)
    var threadRootId: UUID? {
        get {
            if let v = props?["threadRootId"]?.value as? String { return UUID(uuidString: v) }
            if let u = props?["threadRootId"]?.value as? UUID { return u }
            return nil
        }
        set {
            var p = props ?? [:]
            p["threadRootId"] = newValue.map { AnyCodable($0.uuidString) }
            props = p
        }
    }

    var threadPrevId: UUID? {
        get {
            if let v = props?["threadPrevId"]?.value as? String { return UUID(uuidString: v) }
            if let u = props?["threadPrevId"]?.value as? UUID { return u }
            return nil
        }
        set {
            var p = props ?? [:]
            p["threadPrevId"] = newValue.map { AnyCodable($0.uuidString) }
            props = p
        }
    }

    var threadSeq: Int? {
        get { props?["threadSeq"]?.value as? Int }
        set {
            var p = props ?? [:]
            if let v = newValue { p["threadSeq"] = AnyCodable(v) } else { p.removeValue(forKey: "threadSeq") }
            props = p
        }
    }

    var branchParentBlockId: UUID? {
        get {
            if let v = props?["branchParentBlockId"]?.value as? String { return UUID(uuidString: v) }
            if let u = props?["branchParentBlockId"]?.value as? UUID { return u }
            return nil
        }
        set {
            var p = props ?? [:]
            p["branchParentBlockId"] = newValue.map { AnyCodable($0.uuidString) }
            props = p
        }
    }

    var quoteParentPostId: UUID? {
        get {
            if let v = props?["quoteParentPostId"]?.value as? String { return UUID(uuidString: v) }
            if let u = props?["quoteParentPostId"]?.value as? UUID { return u }
            return nil
        }
        set {
            var p = props ?? [:]
            p["quoteParentPostId"] = newValue.map { AnyCodable($0.uuidString) }
            props = p
        }
    }

    var isPost: Bool { self.type == .post }
}

struct AnyCodable: Codable, Equatable, Hashable {
    let value: AnyHashable

    init(_ value: Any) {
        if let hashableValue = value as? AnyHashable {
            self.value = hashableValue
        } else {
            self.value = "\(value)"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int.self) {
            value = intValue
        } else if let doubleValue = try? container.decode(Double.self) {
            value = doubleValue
        } else if let stringValue = try? container.decode(String.self) {
            value = stringValue
        } else if let boolValue = try? container.decode(Bool.self) {
            value = boolValue
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported type")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value.base {
        case let intValue as Int:
            try container.encode(intValue)
        case let doubleValue as Double:
            try container.encode(doubleValue)
        case let stringValue as String:
            try container.encode(stringValue)
        case let boolValue as Bool:
            try container.encode(boolValue)
        default:
            throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: container.codingPath, debugDescription: "Unsupported type"))
        }
    }
}
