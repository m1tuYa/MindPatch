import SwiftUI
import PencilKit

/// Apple Pencil（互換含む）専用で描画するための SwiftUI ラッパ
struct HandwritingCanvasView: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .white

        // Ensure truly white, opaque background even in Dark Mode
        canvasView.isOpaque = true
        canvasView.layer.backgroundColor = UIColor.white.cgColor

        // PKCanvasView は UIScrollView を継承 → 自前のスクロール/ズームを止める
        canvasView.isScrollEnabled = false
        canvasView.alwaysBounceVertical = false
        canvasView.alwaysBounceHorizontal = false
        canvasView.minimumZoomScale = 1.0
        canvasView.maximumZoomScale = 1.0
        canvasView.isMultipleTouchEnabled = true // 2本指操作は外側（ZoomHostingScrollView）へ

        // 描画ポリシー：Pencil のみ受け付ける
        if #available(iOS 14.0, *) {
            canvasView.drawingPolicy = .pencilOnly
        } else {
            canvasView.allowsFingerDrawing = false
        }

        // デフォルトツール（稀に「未設定」で描けない見え方を回避）
        canvasView.tool = PKInkingTool(.pen, color: .black, width: 3)
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        if #available(iOS 14.0, *) {
            uiView.drawingPolicy = .pencilOnly
        } else {
            uiView.allowsFingerDrawing = false
        }
        // もし消しゴムのまま残っていたら、ペンに戻す（運用方針に合わせて調整可）
        if uiView.tool is PKEraserTool {
            uiView.tool = PKInkingTool(.pen, color: .black, width: 3)
        }
    }
}
