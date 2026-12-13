import SwiftUI
import UIKit

/// 「左边缘右滑关闭」——用 UIKit 的 `UIScreenEdgePanGestureRecognizer` 实现。
///
/// 为什么不用 SwiftUI 的 DragGesture：
///   SwiftUI 手势挂在某个视图上，要和页面里的大量 Button、横向滚动、List 一起
///   参与识别竞争，很容易被内部控件吞掉（表现就是「滑了没反应」）。
///   而系统返回手势是窗口级、只在屏幕左缘起手、自带防误触，手感最接近原生。
///   这里把手势挂到 window 上，等价系统返回手势，且只有播放页存在时才挂。
///
/// 用法：放在播放页最外层当 0 尺寸背景，通过回调把位移交给 SwiftUI。
struct EdgeSwipeBack: UIViewRepresentable {
    var enabled: Bool
    /// 拖动中：横向位移（pt）
    var onChanged: (CGFloat) -> Void
    /// 松手：当前位移、预测位移（含速度惯性）
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        // 视图刚创建时还没有 window，延后一帧再挂
        DispatchQueue.main.async { context.coordinator.attach(from: v) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attach(from: uiView)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: EdgeSwipeBack
        private var gesture: UIScreenEdgePanGestureRecognizer?

        init(_ parent: EdgeSwipeBack) { self.parent = parent }

        func attach(from view: UIView) {
            guard parent.enabled else { detach(); return }
            guard let window = view.window else { return }
            if let g = gesture, g.view === window { return }
            detach()
            let g = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle(_:)))
            g.edges = .left
            g.delegate = self
            g.cancelsTouchesInView = false
            window.addGestureRecognizer(g)
            gesture = g
            Diagnostics.mark("edge swipe: 已挂到 window（左缘右滑关闭）")
        }

        func detach() {
            if let g = gesture {
                g.view?.removeGestureRecognizer(g)
                gesture = nil
                Diagnostics.mark("edge swipe: 已移除")
            }
        }

        @objc private func handle(_ g: UIScreenEdgePanGestureRecognizer) {
            guard let host = g.view else { return }
            let t = g.translation(in: host)
            switch g.state {
            case .changed:
                if t.x > 0 { parent.onChanged(t.x) }
            case .ended, .cancelled, .failed:
                let vx = g.velocity(in: host).x
                // 预测终点 ≈ 当前位置 + 速度 × 0.25s，和系统手势的判定一致
                parent.onEnded(max(0, t.x), max(0, t.x + vx * 0.25))
            default:
                break
            }
        }

        /// 和页面内的滚动手势共存，不互相阻塞
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
