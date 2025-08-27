import SwiftUI
import PencilKit

// MARK: - Resizable Handwriting Canvas (fixed width, vertical resize via top/bottom handles)
struct HandwritingCanvasView: View {
    @Binding var canvasView: PKCanvasView
    @Binding var height: CGFloat

    // 高さの最小/最大
    var minHeight: CGFloat = 120
    var maxHeight: CGFloat = 1200

    @State private var startHeightTop: CGFloat = 0
    @State private var startHeightBottom: CGFloat = 0

    var body: some View {
        ZStack {
            // PKCanvas をホストする UIKit ブリッジ
            PKCanvasHost(canvasView: $canvasView)
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            // 黄色の枠
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color.yellow, lineWidth: 2)
                .allowsHitTesting(false)

            // 上ハンドル（中央の点）
            VStack(spacing: 0) {
                Circle()
                    .fill(Color.yellow)
                    .frame(width: 10, height: 10)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if startHeightTop == 0 { startHeightTop = height }
                                let newH = startHeightTop - value.translation.height
                                height = max(minHeight, min(maxHeight, newH))
                            }
                            .onEnded { _ in startHeightTop = 0 }
                    )
                Spacer(minLength: 0)
            }
            .padding(.top, -7) // 枠から半分はみ出す見た目

            // 下ハンドル（中央の点）
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Circle()
                    .fill(Color.yellow)
                    .frame(width: 10, height: 10)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if startHeightBottom == 0 { startHeightBottom = height }
                                let newH = startHeightBottom + value.translation.height
                                height = max(minHeight, min(maxHeight, newH))
                            }
                            .onEnded { _ in startHeightBottom = 0 }
                    )
            }
            .padding(.bottom, -7)
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height) // 横幅は親に合わせて固定、縦だけ可変
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("手書きキャンバス")
    }
}

// MARK: - UIKit host for PKCanvasView (pencil-only, no internal scrolling)
private struct PKCanvasHost: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.layer.backgroundColor = UIColor.clear.cgColor

        // PKCanvasView は UIScrollView 継承 → 自前のスクロール/ズームを無効化
        canvasView.isScrollEnabled = false
        canvasView.alwaysBounceVertical = false
        canvasView.alwaysBounceHorizontal = false
        canvasView.minimumZoomScale = 1.0
        canvasView.maximumZoomScale = 1.0
        canvasView.isMultipleTouchEnabled = true // 2本指操作は外側へ

        // Pencil のみ描画
        if #available(iOS 14.0, *) {
            canvasView.drawingPolicy = .pencilOnly
        } else {
            canvasView.allowsFingerDrawing = false
        }

        // デフォルトのインクツール
        canvasView.tool = PKInkingTool(.pen, color: .black, width: 3)
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        if #available(iOS 14.0, *) {
            uiView.drawingPolicy = .pencilOnly
        } else {
            uiView.allowsFingerDrawing = false
        }
        if uiView.tool is PKEraserTool {
            uiView.tool = PKInkingTool(.pen, color: .black, width: 3)
        }
    }
}
