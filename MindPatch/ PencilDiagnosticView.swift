import SwiftUI
import UIKit
import PencilKit

// MARK: - A PKCanvasView subclass that reports the UITouch type (pencil vs finger)
final class TouchReportingCanvas: PKCanvasView {
    var onTouchType: ((UITouch.TouchType) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if let t = touches.first {
            onTouchType?(t.type)
        }
    }
}

// MARK: - SwiftUI View for quick Pencil diagnostics
struct PencilDiagnosticView: View {
    @State private var drawing = PKDrawing()
    @State private var lastTouch: UITouch.TouchType? = nil
    @State private var pencilOnly: Bool = true

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Pencil Diagnostic")
                    .font(.title2).bold()
                Spacer()
            }

            Toggle(isOn: $pencilOnly) {
                Text("Pencil only (no finger drawing)")
            }
            .toggleStyle(.switch)

            HStack {
                Text("Last input:")
                Text(labelFor(lastTouch))
                    .fontWeight(.semibold)
                Spacer()
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundColor(.secondary)
                CanvasRepresentable(
                    drawing: $drawing,
                    pencilOnly: $pencilOnly,
                    onTouch: { lastTouch = $0 }
                )
                .cornerRadius(12)
            }
            .frame(height: 320)

            Text("If your stylus is recognized as 'Finger/Generic Stylus', it won't draw when 'Pencil only' is ON. Turn it OFF to confirm the stylus acts like finger input.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding()
    }

    private func labelFor(_ t: UITouch.TouchType?) -> String {
        switch t {
        case .pencil: return "Pencil"
        case .direct: return "Finger/Generic Stylus"
        case .indirect: return "Indirect/Trackpad"
        case .stylus?: return "Stylus (legacy)"
        case nil: return "(no touches yet)"
        @unknown default: return "Unknown"
        }
    }
}

// MARK: - UIViewRepresentable wrapper for PKCanvasView
struct CanvasRepresentable: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    @Binding var pencilOnly: Bool
    var onTouch: (UITouch.TouchType) -> Void

    func makeUIView(context: Context) -> TouchReportingCanvas {
        let view = TouchReportingCanvas(frame: .zero)
        view.backgroundColor = .white
        view.isOpaque = true
        if #available(iOS 14.0, *) {
            view.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        } else {
            view.allowsFingerDrawing = !pencilOnly
        }
        view.tool = PKInkingTool(.pen, color: .yellow, width: 3)
        view.onTouchType = { t in onTouch(t) }
        return view
    }

    func updateUIView(_ uiView: TouchReportingCanvas, context: Context) {
        uiView.drawing = drawing
        if #available(iOS 14.0, *) {
            uiView.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        } else {
            uiView.allowsFingerDrawing = !pencilOnly
        }
        uiView.tool = PKInkingTool(.pen, color: .yellow, width: 3)
    }
}

#Preview {
    PencilDiagnosticView()
}
