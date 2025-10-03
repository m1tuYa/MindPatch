import SwiftUI
import UIKit

struct ReadOnlyBlockListView: View {
    @EnvironmentObject private var blockStore: BlockStore
    let postId: UUID
    /// テキスト系（手書き含む）として数える上限数
    var maxTextBlocks: Int = 6
    /// 画像は常に 1 枚まで（手書きは画像としてカウントしない）
    var allowOneImage: Bool = true
    /// 展開状態（サマリ→全文）
    @Binding var isExpanded: Bool

    var body: some View {
        let all = blocksSorted
        let (display, truncated) = isExpanded ? (mapItems(all), false)
                                              : summary(of: all)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(display, id: \.id) { item in
                HStack(alignment: .top) {
                    // 左側のボタン分のスペース（BlockView と同じ 24pt + 4pt）
                    Color.clear
                        .frame(width: 24, height: 20)
                        .padding(.trailing, 4)

                    // コンテンツ本体
                    VStack(alignment: .leading, spacing: 0) {
                        switch item.kind {
                        case .text(let text, let style):
                            let base = Text(text)
                            switch style {
                            case .body:
                                base
                                    .font(.body)
                                    .lineLimit(nil)
                            case .h1:
                                base
                                    .font(.title2)
                                    .bold()
                                    .lineLimit(nil)
                            case .h2:
                                base
                                    .font(.title3)
                                    .bold()
                                    .lineLimit(nil)
                            }
                        case .checkbox(let text, let checked):
                            HStack(spacing: 8) {
                                Image(systemName: checked ? "checkmark.square" : "square")
                                Text(text)
                            }
                            .font(.body)
                        case .image(let ui):
                            if let ui {
                                Image(uiImage: ui)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxHeight: 180)
                                    .clipped()
                                    .cornerRadius(8)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            if truncated {
                HStack(alignment: .top) {
                    // 左側のボタン分のスペース（BlockView と同じ 24pt + 4pt）
                    Color.clear
                        .frame(width: 24, height: 20)
                        .padding(.trailing, 4)

                    Button {
                        withAnimation(.easeInOut) { isExpanded = true }
                    } label: {
                        Text("さらに表示")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }
        }
        // .allowsHitTesting(false) // 内容は読み専。親の onTapGesture で編集を開く
    }
}

// MARK: - Private helpers
private extension ReadOnlyBlockListView {
    enum Style { case body, h1, h2 }
    enum ItemKind {
        case text(String, Style)
        case checkbox(String, Bool)
        case image(UIImage?)
    }
    struct Item: Identifiable { let id = UUID(); let kind: ItemKind }

    var blocksSorted: [Block] {
        blockStore.blocks
            .filter { $0.postId == postId }
            .sorted { a, b in
                if a.order == b.order {
                    let ad = a.createdAt ?? a.updatedAt ?? .distantPast
                    let bd = b.createdAt ?? b.updatedAt ?? .distantPast
                    return ad < bd
                }
                return a.order < b.order
            }
    }

    // 完全表示用に Block → Item へ変換
    func mapItems(_ all: [Block]) -> [Item] {
        all.compactMap { b in
            if isCheckbox(b) {
                let checked = (b.props?["checked"]?.value as? Bool) ?? false
                return Item(kind: .checkbox(b.content, checked))
            } else if isHeading(b) {
                let style: Style = (b.type == .heading1) ? .h1 : .h2
                return Item(kind: .text(b.content, style))
            } else if isTextual(b) || isHandwriting(b) || isList(b) {
                return Item(kind: .text(b.content, .body))
            } else if b.type == .image {
                return Item(kind: .image(loadUIImage(for: b)))
            } else {
                return nil
            }
        }
    }

    // サマリ作成：テキスト系（手書き含む）最大 maxTextBlocks、画像は 1 枚
    func summary(of all: [Block]) -> ([Item], Bool) {
        var items: [Item] = []
        var textCount = 0
        var imageShown = false
        var truncated = false

        for b in all {
            if isCheckbox(b) || isHeading(b) || isTextual(b) || isHandwriting(b) || isList(b) {
                if textCount < maxTextBlocks {
                    items.append(asTextualItem(b))
                    textCount += 1
                } else {
                    truncated = true
                    break
                }
            } else if b.type == .image {
                if allowOneImage && !imageShown {
                    items.append(Item(kind: .image(loadUIImage(for: b))))
                    imageShown = true
                }
                // 画像は枠外でもテキストの枠を食わないので続行
            }
        }
        return (items, truncated)
    }

    func asTextualItem(_ b: Block) -> Item {
        if isCheckbox(b) {
            let checked = (b.props?["checked"]?.value as? Bool) ?? false
            return Item(kind: .checkbox(b.content, checked))
        }
        if isHeading(b) {
            let style: Style = (b.type == .heading1) ? .h1 : .h2
            return Item(kind: .text(b.content, style))
        }
        return Item(kind: .text(b.content, .body)) // 手書きもここに含める（数え方だけテキスト扱い）
    }

    func loadUIImage(for block: Block) -> UIImage? {
        let fname = block.content
        guard !fname.isEmpty else { return nil }
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let url = docs.appendingPathComponent(fname)
            if FileManager.default.fileExists(atPath: url.path) {
                return UIImage(contentsOfFile: url.path)
            }
        }
        return UIImage(named: fname)
    }


    // MARK: Predicates
    func isHandwriting(_ b: Block) -> Bool {
        if b.type.rawValue.lowercased().contains("handwriting") { return true }
        if let v = b.props?["isHandwriting"]?.value as? Bool, v { return true }
        return false
    }
    func isTextual(_ b: Block) -> Bool {
        switch b.type { case .text: return true; default: return false }
    }
    func isHeading(_ b: Block) -> Bool {
        switch b.type { case .heading1, .heading2: return true; default: return false }
    }
    func isList(_ b: Block) -> Bool {
        switch b.type { case .list, .numberedList: return true; default: return false }
    }
    func isCheckbox(_ b: Block) -> Bool {
        switch b.type { case .checkbox: return true; default: return false }
    }
}
