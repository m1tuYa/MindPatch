import SwiftUI
import PencilKit

@MainActor
struct HandwritingCanvasView: View {
    @Binding var canvasView: PKCanvasView

    var body: some View {
        PKCanvasFixedHost(canvasView: $canvasView)
            .frame(maxWidth: .infinity, minHeight: 280, maxHeight: 280, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(
                Rectangle()
                    .stroke(Color.yellow.opacity(0.6), lineWidth: 1.5)
            )
            .accessibilityLabel("手書きキャンバス")
    }
}

@MainActor
private struct PKCanvasFixedHost: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView

    func makeUIView(context: Context) -> PKCanvasView {
        let pk = canvasView
        assert(Thread.isMainThread, "PKCanvasFixedHost.makeUIView must run on the main thread")
        pk.backgroundColor = .clear
        pk.isOpaque = false
        pk.layer.backgroundColor = UIColor.clear.cgColor
        pk.isScrollEnabled = false
        pk.alwaysBounceVertical = false
        pk.alwaysBounceHorizontal = false
        pk.minimumZoomScale = 1.0
        pk.maximumZoomScale = 1.0
        pk.isMultipleTouchEnabled = true
        if #available(iOS 14.0, *) { pk.drawingPolicy = .pencilOnly } else { pk.allowsFingerDrawing = false }
        if !(pk.tool is PKInkingTool) || pk.tool is PKEraserTool {
            pk.tool = PKInkingTool(.pen, color: .black, width: 3)
        }

        // Eliminate any automatic insets/offsets and indicators
        if #available(iOS 11.0, *) {
            pk.contentInsetAdjustmentBehavior = .never
        }
        pk.contentInset = .zero
        pk.scrollIndicatorInsets = .zero
        pk.contentOffset = .zero
        pk.showsVerticalScrollIndicator = false
        pk.showsHorizontalScrollIndicator = false

        // Prevent PKToolPicker from adding insets (avoid deprecated .windows / shared(for:))
        if #available(iOS 14.0, *), pk.window?.windowScene != nil {
            let picker = PKToolPicker()
            picker.setVisible(false, forFirstResponder: pk)
            picker.removeObserver(pk)
        }

        if #available(iOS 13.0, *) {
            pk.automaticallyAdjustsScrollIndicatorInsets = false
        }
        // Ensure a sane content size and zero offset from the very first layout
        pk.contentSize = CGSize(width: max(1, pk.bounds.width), height: max(1, pk.bounds.height))
        pk.setContentOffset(.zero, animated: false)

        return pk
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        assert(Thread.isMainThread, "PKCanvasFixedHost.updateUIView must run on the main thread")
        if #available(iOS 11.0, *) {
            uiView.contentInsetAdjustmentBehavior = .never
        }
        uiView.contentInset = .zero
        uiView.scrollIndicatorInsets = .zero
        uiView.showsVerticalScrollIndicator = false
        uiView.showsHorizontalScrollIndicator = false

        // If the tool picker attaches after being on-screen, neutralize its effects (non-deprecated API)
        if #available(iOS 14.0, *), uiView.window?.windowScene != nil {
            let picker = PKToolPicker()
            picker.setVisible(false, forFirstResponder: uiView)
            picker.removeObserver(uiView)
        }

        // Reset stray offsets that may be retained across view updates
        if uiView.contentOffset != .zero {
            uiView.setContentOffset(.zero, animated: false)
        }

        if #available(iOS 13.0, *) {
            uiView.automaticallyAdjustsScrollIndicatorInsets = false
        }
        // Re-apply in next run loop to win races with system adjustments
        DispatchQueue.main.async {
            if #available(iOS 11.0, *) {
                uiView.contentInsetAdjustmentBehavior = .never
            }
            uiView.contentInset = .zero
            uiView.scrollIndicatorInsets = .zero
            uiView.setContentOffset(.zero, animated: false)
            uiView.contentSize = CGSize(width: max(1, uiView.bounds.width), height: max(1, uiView.bounds.height))
        }
    }
}
