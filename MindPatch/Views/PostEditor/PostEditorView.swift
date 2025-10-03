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

    // 画面間受け渡し用（従来と同じインターフェイスを維持）
    @State var post: Block
    let isNew: Bool
    let boardBlock: Block?
    let onSave: (Block, [Block]) -> Void
    let dismissLabel: String
    let showsDismiss: Bool

    // 新規: ViewModel を保持（BlockStore は onAppear で注入）
    @StateObject private var vm: PostEditorViewModel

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
        // BlockStore はここでは取得できないため、まずは post のみで初期化
        _vm = StateObject(wrappedValue: PostEditorViewModel(post: post))
    }

    var body: some View {
        NavigationView {
            PostEditorContentView(
                vm: vm,
                boardBlock: boardBlock,
                showsDismiss: showsDismiss,
                dismissLabel: dismissLabel,
                onCancel: { dismiss() },
                onPost: { p, blocks in
                    onSave(p, blocks)
                    dismiss()
                }
            )
            .environmentObject(blockStore)
        }
        .onAppear {
            // 初回表示時に BlockStore を ViewModel へ注入
            vm.inject(blockStore: blockStore)
        }
    }
}
