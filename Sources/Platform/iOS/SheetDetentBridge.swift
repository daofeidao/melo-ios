import SwiftUI
import UIKit
import Combine

/// 内部浮层开/关时发的通知：让 SheetDetentBridge 临时禁用/恢复系统 sheet 的可交互 dismiss。
extension Notification.Name {
    static let meloInnerSheetToggle = Notification.Name("melo.innerSheet.toggle")
}

/// A 方案验证用的桥接件：把播放页用 .sheet 呈现，并在 sheet 出现后，
/// 通过 UISheetPresentationController 把它配置成「真·全屏 + 无短横条 + 系统下滑」。
///
/// 背景：iOS 15 上 SwiftUI 的 .sheet 默认是 medium（半屏），纯 SwiftUI 拿不到
/// large detent。必须桥接 UIKit 的 UISheetPresentationController 去改。
/// 这是「Apple Music 风格下滑」的关键 —— 系统原生可交互 dismiss 的跟手程度，
/// 是手写 DragGesture 永远追不上的。
///
/// 但只设 detents=.large + prefersGrabberVisible=false 还不够：`.large` detent 下
/// `presentedView.frame.origin.y != 0`（系统给的卡片偏移），配合
/// `largestUndimmedDetentIdentifier = .large`（下层不变暗），那条缝就直接露出下面
/// 的页面 → 就是「横条上方半屏没填满」。`preferredCornerRadius=0` 只去圆角，
/// 改不了 origin.y，所以必须在转场期间连续多帧把 presentedView 的 frame 拉成
/// containerView.bounds（贴顶全屏）。
///
/// 短横条（grabber）是系统 sheet 自带元素，`prefersGrabberVisible = false` 已尽力，
/// 不再为此做视图树 hack —— 按用户要求不在无法消除的系统元素上浪费算力。
///
/// 用法：放在 .sheet 内容里，用一个 0×0 的透明视图去拿 presentationController。
/// 时机：sheet 已经 present、viewDidAppear 之后，sheetPresentationController 才可用。
struct SheetDetentBridge: UIViewControllerRepresentable {
    /// 回调：拿到 UISheetPresentationController 后，把配置结果告诉外面（供诊断）
    var onConfigured: ((Bool, String) -> Void)? = nil

    func makeUIViewController(context: Context) -> Controller {
        let c = Controller()
        c.onConfigured = onConfigured
        return c
    }

    func updateUIViewController(_ c: Controller, context: Context) {
        c.onConfigured = onConfigured
        c.tryConfigure()
    }

    final class Controller: UIViewController {
        var onConfigured: ((Bool, String) -> Void)?
        private var toggleCancellable: AnyCancellable?
        private var didReport = false
        /// 顶部空隙只记一条诊断，避免多帧刷屏
        private var didLogEdge = false
        /// 转场纠错的剩余次数（sheet 弹出动画约 0.4s，按 0.05s 一帧覆盖）
        private var fixTicks = 0

        /// 沿 parent 链找到 sheet 真正被 present 的那个 root VC（SwiftUI 的 hosting VC）。
        ///
        /// 关键：UIKit 的 `presentationController` 属性会自动沿 parent 链向上查找，
        /// 但 `isModalInPresentation` 不会 —— 它只作用于设置的那个 VC 自己。
        /// 本 Controller 是塞进 sheet 内容里的 0×0 子 VC，直接 `self.isModalInPresentation = x`
        /// 设的是这个子 VC，对系统 sheet 的可交互 dismiss 完全无效（这就是上一版
        /// 「下拉清单仍会关掉播放页」的根因）。必须设到 parent 链的顶端。
        private func sheetRootVC() -> UIViewController {
            var vc: UIViewController = self
            while let parent = vc.parent { vc = parent }
            return vc
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // 这里 self 是被 SwiftUI .sheet 包起来的 VC；真正的 sheet 呈现控制器
            // 在 self.presentationController 上（iOS 15 是 UISheetPresentationController）。
            // 稍微延迟一帧，确保 sheet 的 presentationController 已经建立。
            DispatchQueue.main.async { [weak self] in
                self?.tryConfigure()
            }
            // 转场期间连续纠错：系统会在弹出动画的每一帧重新摆放 presentedView，
            // 单次设置会被覆盖掉（这就是「设了 grabber=false 却还能看到短横条」的根因）。
            startTransitionFixes()
            // 内部浮层开/关时，重新评估 isModalInPresentation。
            toggleCancellable = NotificationCenter.default
                .publisher(for: .meloInnerSheetToggle)
                .sink { [weak self] note in
                    guard let self, let open = note.object as? Bool else { return }
                    self.sheetRootVC().isModalInPresentation = open
                    Diagnostics.mark("sheet bridge: innerSheet open=\(open) → isModalInPresentation=\(open)")
                }
        }

        /// 转场后连续约 1.2s 执行贴边修正，覆盖弹出动画 + 系统的延迟重摆。
        private func startTransitionFixes() {
            fixTicks = 24
            tickFixes()
        }

        private func tickFixes() {
            guard fixTicks > 0 else { return }
            fixTicks -= 1
            applyEdgeFixes()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.tickFixes()
            }
        }

        /// 每次布局都纠正一次：系统在尺寸变化/旋转/浮层开合时也会重置。
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            applyEdgeFixes()
        }

        /// 沿 parent 链找真正的 UISheetPresentationController。
        ///
        /// 为什么不能只用 `self.presentationController`：本 VC 是被 SwiftUI 的 .sheet
        /// 塞进一层 hosting VC 里的 0×0 子 VC，`presentationController` 在部分版本/
        /// 时机下会返回 nil 或返回中间那层（不是 sheet 本身）。逐层上溯最稳。
        private func findSheetController() -> UISheetPresentationController? {
            if let s = presentationController as? UISheetPresentationController { return s }
            var vc: UIViewController? = self
            while let cur = vc {
                if let s = cur.presentationController as? UISheetPresentationController { return s }
                vc = cur.parent
            }
            return nil
        }

        func tryConfigure() {
            guard let sheet = findSheetController() else {
                if !didReport {
                    didReport = true
                    onConfigured?(false, "parent 链上找不到 UISheetPresentationController")
                    Diagnostics.mark("sheet bridge: ✗ 找不到 UISheetPresentationController")
                }
                return
            }
            // 关键 1：detent 设成 .large（贴边全屏），去掉 medium 半屏
            sheet.detents = [.large()]
            // 关键 2：底层不 dim（.large 时允许看到/点到底层页面）
            sheet.largestUndimmedDetentIdentifier = .large
            // 关键 3：顶部不显示 grabber 小横条（Apple Music 播放页没有）
            sheet.prefersGrabberVisible = false
            // 关键 4：圆角必须设 0。之前设 16 —— large detent 下系统会把 sheet 画成
            // 顶部圆角的卡片，圆角缺口处露出底下页面，看起来就是「顶部有一条空白、
            // 不贴边」。Apple Music 播放页是直角贴边全屏。
            sheet.preferredCornerRadius = 0

            // 关键 5：内部浮层（音源/清单）打开时，临时禁用系统 sheet 的可交互 dismiss。
            // 否则用户下拉清单会穿透到播放页 sheet，把它一起关掉。浮层关闭后恢复，
            // 播放页又能正常下滑 dismiss。必须设到 parent 链顶端的 root VC。
            sheetRootVC().isModalInPresentation = PlayerEngine.shared.sheetOpen

            applyEdgeFixes()
            if !didReport {
                didReport = true
                onConfigured?(true, "detents=large, grabber=off, radius=0, edgeCover=on")
            }
        }

        /// 贴边全屏（幂等，可反复调用）。
        ///
        /// 根因：`.large` detent 的高度是「完全展开框架」的比例（约屏幕 90%），
        /// `presentedView.frame.origin.y` 因此不是 0，顶部会留一段（刘海机 ≈ 安全区高度）。
        /// `largegestUndimmedDetentIdentifier = .large` 让下层不变暗，那段就直接露出下层
        /// 页面 → 「横条上方没填满」。
        ///
        /// 补偿量的取值：用 `containerView.safeAreaInsets.top`（刘海机 ≈47~59pt，正好等于
        /// 系统留出的那段），而不是读 `presentedView.frame.minY` —— 后者在转场动画期间
        /// 是中间值（可能几百 pt），拿它当内边距会把内容推到屏幕外。
        private func applyEdgeFixes() {
            guard let sheet = findSheetController(),
                  let container = sheet.containerView else { return }
            if sheet.prefersGrabberVisible { sheet.prefersGrabberVisible = false }
            if sheet.preferredCornerRadius != 0 { sheet.preferredCornerRadius = 0 }
            guard let presented = sheet.presentedView else { return }
            if presented.layer.cornerRadius != 0 { presented.layer.cornerRadius = 0 }

            let gap = presented.frame.minY
            if gap > 0.5 {
                // 系统确实留了顶部空隙：把 sheet 拉到贴顶，同时让内容补同量内边距，
                // 做到「背景向上延长、内容原位不动」。
                let comp = container.safeAreaInsets.top > 1 ? container.safeAreaInsets.top : gap
                if abs(comp - PlayerEngine.shared.sheetTopExtra) > 0.5 {
                    PlayerEngine.shared.sheetTopExtra = comp
                }
                presented.frame = container.bounds
                if !didLogEdge {
                    didLogEdge = true
                    Diagnostics.mark("sheet bridge: 顶部空隙 \(Int(gap))pt → 贴顶，内容补 \(Int(comp))pt")
                }
            } else if PlayerEngine.shared.sheetTopExtra != 0 {
                // 系统本来就贴顶（部分 iOS 版本的 .large 行为）：不能补内边距，
                // 否则内容反而被推下去。
                PlayerEngine.shared.sheetTopExtra = 0
            }
        }
    }
}
