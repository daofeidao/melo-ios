import Foundation
import SwiftUI
import UIKit

#if targetEnvironment(macCatalyst)
import CoreAudio

// MARK: - 系统音量

enum MacVolume {
    static var current: Float {
        guard let device = defaultOutputDevice() else { return -1 }
        var addr = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioDevicePropertyVolumeScalar),
            mScope: AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput),
            mElement: AudioObjectPropertyElement(kAudioObjectPropertyElementMain))
        var v = Float32(0); var sz = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &sz, &v) == noErr else { return -1 }
        return v
    }
    static func set(_ volume: Float) {
        guard let device = defaultOutputDevice() else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioDevicePropertyVolumeScalar),
            mScope: AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput),
            mElement: AudioObjectPropertyElement(kAudioObjectPropertyElementMain))
        var v = Float32(max(0, min(1, volume)))
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }
    static func adjust(by delta: Float) {
        let vol = current
        guard vol >= 0 else { return }
        set(vol + delta)
    }
    private static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(kAudioObjectUnknown)
        var addr = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioHardwarePropertyDefaultOutputDevice),
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(kAudioObjectPropertyElementMain))
        var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &sz, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }
}

// MARK: - 设置键

enum MacGestureSettings {
    static let horizontalTabs    = "melo.mac.gesture.tabs"
    static let horizontalTracks  = "melo.mac.gesture.tracks"
    static let verticalVolume    = "melo.mac.gesture.volume"
    static let swipeDismiss      = "melo.mac.gesture.dismiss"
    static let keyboardShortcuts = "melo.mac.keys.enabled"
    static let tabSwipeMode      = "melo.mac.gesture.tabMode"

    static func on(_ key: String) -> Bool {
        let d = UserDefaults.standard
        if d.object(forKey: key) == nil { return true }
        return d.bool(forKey: key)
    }
    static func set(_ key: String, _ value: Bool) { UserDefaults.standard.set(value, forKey: key) }
    static func str(_ key: String, _ fallback: String) -> String {
        UserDefaults.standard.string(forKey: key) ?? fallback
    }
}

// MARK: - 手势 + 快捷键

final class MacGestures: NSObject, UIGestureRecognizerDelegate {

    static let shared = MacGestures()

    private let flickThreshold: CGFloat = 1000
    private let axisRatio: CGFloat = 1.5
    private var installed = false
    private var keyCaptureView: KeyCaptureUIView?
    private var keyCommands: [UIKeyCommand] = []

    func install() {
        guard !installed else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.installed else { return }
            guard let window = Self.keyWindow() else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.install() }
                return
            }
            self.attach(to: window)
            self.installed = true
            Diagnostics.mark("gestures: installed")
        }
    }

    private func attach(to window: UIWindow) {
        // ── 两指触控板滑动 ──
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFinger(_:)))
        pan.allowedScrollTypesMask = [.continuous, .discrete]
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delegate = self
        window.addGestureRecognizer(pan)

        // ── 三指滑动（需系统开启「三指拖移」）──
        let three = UIPanGestureRecognizer(target: self, action: #selector(handleThreeFinger(_:)))
        three.minimumNumberOfTouches = 3
        three.maximumNumberOfTouches = 3
        three.cancelsTouchesInView = false
        three.delaysTouchesBegan = false
        three.delegate = self
        window.addGestureRecognizer(three)

        // ── 快捷键：UIKeyCommand 挂在 window 上，走响应链，打字时自动让路 ──
        installKeyCommands(on: window)

        // ── 录制用的按键捕获视图 ──
        let captureView = KeyCaptureUIView(frame: .zero)
        captureView.isHidden = true
        window.addSubview(captureView)
        keyCaptureView = captureView

        // 录制时把 firstResponder 交给捕获视图
        NotificationCenter.default.addObserver(
            forName: .meloFocusKeyCapture, object: nil, queue: .main
        ) { [weak self] _ in
            self?.keyCaptureView?.becomeFirstResponder()
        }

        // 快捷键变更后刷新
        NotificationCenter.default.addObserver(
            forName: .meloRefreshKeyCommands, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.refreshKeyCommands(on: window)
        }
    }

    private func installKeyCommands(on window: UIWindow) {
        // UIKeyCommand 挂在 UIResponder.keyCommands 上（见 UIWindow 扩展），
        // 这里只负责触发刷新通知
        NotificationCenter.default.post(name: .meloRefreshKeyCommands, object: nil)
    }

    private func refreshKeyCommands(on window: UIWindow) {
        // 同上，keyCommands 是计算属性，下次按键时自动读最新值
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    // MARK: 两指手势

    @objc private func handleTwoFinger(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .ended || recognizer.state == .cancelled else { return }
        guard let view = recognizer.view else { return }

        let velocity = recognizer.velocity(in: view)
        let isHorizontal = abs(velocity.x) >= abs(velocity.y) * axisRatio
        let isVertical   = abs(velocity.y) >= abs(velocity.x) * axisRatio
        let playerOpen   = PlayerEngine.shared.opensFullPlayer

        // 卡片（设置等）盖在最上层时，手势绝不能穿透。
        // 之前这里会照常切栏目 / 调音量，底下 tab 在卡片底下换掉，
        // 卡片上两指一滑就整个卡住。这里只认「向右滑 = 退出卡片」。
        if GestureContext.sheetOpen {
            if isHorizontal, velocity.x > 0 {
                Diagnostics.mark("gesture 2f: sheet right→dismiss")
                NotificationCenter.default.post(name: .meloDismissSettings, object: nil)
            }
            return
        }

        if isHorizontal {
            let goForward = velocity.x < 0
            if playerOpen {
                guard MacGestureSettings.on(MacGestureSettings.horizontalTracks) else { return }
                Diagnostics.mark("gesture 2f: \(goForward ? "left→next" : "right→prev")")
                if goForward { PlayerEngine.shared.next() } else { PlayerEngine.shared.previous() }
            } else {
                // 右滑先当「返回」：关掉卡片（设置等）、退回上一个页面。
                // 只有在四个主栏目（没有可返回的页面）才轮到切栏目。
                if !goForward, navigateBackIfPossible() { return }
                // 左滑在二级页面里不切栏目——把手势让给页面自己的横向交互
                if goForward, canNavigateBack() { return }

                let mode = MacGestureSettings.str(MacGestureSettings.tabSwipeMode, "two-bg")
                guard mode != "off", MacGestureSettings.on(MacGestureSettings.horizontalTabs) else { return }
                // 用户要求：不再判断滑动快慢（快慢阈值经常导致「没反应」）。
                // 改为纯位置判断——鼠标落在横向可滚动的列表上就只滚列表，
                // 落在空白处就切栏目。
                if mode == "two-bg" {
                    let point = recognizer.location(in: view)
                    if isOnScrollView(at: point, in: view) { return }
                }
                switchTab(goForward ? 1 : -1)
            }
        } else if isVertical {
            if playerOpen {
                // 播放页打开时：两指下滑关闭播放页；两指上滑打开「播放源」面板。
                if velocity.y > 0 {
                    guard MacGestureSettings.on(MacGestureSettings.swipeDismiss) else { return }
                    // 浮层（播放源/待播清单）开着时，下滑先关浮层，别直接退播放页
                    if PlayerEngine.shared.sheetOpen {
                        Diagnostics.mark("gesture 2f: down→close sheet")
                        NotificationCenter.default.post(name: .meloCloseSheet, object: nil)
                        return
                    }
                    Diagnostics.mark("gesture 2f: down→close")
                    PlayerEngine.shared.opensFullPlayer = false
                } else {
                    Diagnostics.mark("gesture 2f: up→open sources")
                    NotificationCenter.default.post(name: .meloOpenPlayerSource, object: nil)
                }
                return
            }
            // 鼠标落在可滚动内容上时，两指上下 = 滚动列表。
            // 手势识别器和 ScrollView 是同时工作的（cancelsTouchesInView = false），
            // 不拦的话每滚一下就顺手调一次系统音量，设置页那种长列表更是滚一路调一路，
            // 频繁走 CoreAudio 直接把界面拖死。
            if isOnScrollView(at: recognizer.location(in: view), in: view) { return }

            let tab = UserDefaults.standard.integer(forKey: "melo.mac.currentTab")
            // 资料库页（tab 2）双指下滑：打开设置；上滑仍是音量。
            if tab == 2 && velocity.y > 0 {
                Diagnostics.mark("gesture 2f: library down→open settings")
                NotificationCenter.default.post(name: .meloOpenSettings, object: nil)
                return
            }
            guard MacGestureSettings.on(MacGestureSettings.verticalVolume) else { return }
            let delta: Float = velocity.y < 0 ? 0.05 : -0.05
            MacVolume.adjust(by: delta)
        }
    }

    // MARK: 三指手势

    @objc private func handleThreeFinger(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .ended || recognizer.state == .cancelled else { return }
        guard let view = recognizer.view else { return }
        // 卡片在前时不切栏目
        guard !GestureContext.sheetOpen else { return }
        guard MacGestureSettings.str(MacGestureSettings.tabSwipeMode, "two-bg") == "three" else { return }

        let velocity = recognizer.velocity(in: view)
        guard abs(velocity.x) >= flickThreshold,
              abs(velocity.x) >= abs(velocity.y) * axisRatio else { return }
        guard MacGestureSettings.on(MacGestureSettings.horizontalTabs) else { return }

        let goForward = velocity.x < 0
        Diagnostics.mark("gesture 3f: tab \(goForward ? "→" : "←")")
        switchTab(goForward ? 1 : -1)
    }

    /// 鼠标落在「可滚动的列表」上时，滑动只滚列表、不切栏目。
    /// 用户要求：歌曲列表 / 排行榜歌单列表都属于这种，滑动不切栏；
    /// 落在空白处才切栏。
    // MARK: 页面层级（决定两指左右滑是「切栏目」还是「返回」）

    /// 最上层的 presented 控制器（设置卡片、全屏页）。没有则 nil。
    private static func topPresented(from root: UIViewController) -> UIViewController? {
        var vc = root
        while let presented = vc.presentedViewController { vc = presented }
        return vc === root ? nil : vc
    }

    /// 窗口上真正可见的那条导航栈。
    /// SwiftUI 的 NavigationView 在 Catalyst 上可能是 nav / split / tab 几种层叠，逐个兼容；
    /// 只认已经挂在窗口上的子控制器，避免拿到别的栏目的栈。
    private static func activeNavigation(from vc: UIViewController?) -> UINavigationController? {
        guard let vc = vc else { return nil }
        if let nav = vc as? UINavigationController { return nav }
        if let tab = vc as? UITabBarController, let selected = tab.selectedViewController {
            return activeNavigation(from: selected)
        }
        if let split = vc as? UISplitViewController, let detail = split.viewControllers.last {
            return activeNavigation(from: detail)
        }
        for child in vc.children.reversed() where child.isViewLoaded && child.view.window != nil {
            if let found = activeNavigation(from: child) { return found }
        }
        return nil
    }

    /// 是否停在二级页面（有卡片盖着，或导航栈里不止一页）。
    /// 只有返回 false 时——也就是四个主栏目本身——左右滑才允许切栏目。
    private func canNavigateBack() -> Bool {
        if !MacBackCenter.shared.isEmpty { return true }
        guard let root = Self.keyWindow()?.rootViewController else { return false }
        if Self.topPresented(from: root) != nil { return true }
        if let nav = Self.activeNavigation(from: root), nav.viewControllers.count > 1 { return true }
        return false
    }

    /// 尝试返回上一级，返回 true 表示这次手势已被「返回」消费。
    ///
    /// 优先让页面自己 dismiss（SwiftUI 的状态机才不会错乱）；
    /// 页面没登记时再兜底去动 UIKit 的导航栈。
    @discardableResult
    private func navigateBackIfPossible() -> Bool {
        if MacBackCenter.shared.goBack() {
            Diagnostics.mark("gesture 2f: back → page dismiss")
            return true
        }
        guard let root = Self.keyWindow()?.rootViewController else { return false }
        if let presented = Self.topPresented(from: root) {
            presented.dismiss(animated: true)
            Diagnostics.mark("gesture 2f: back → dismiss presented")
            return true
        }
        if let nav = Self.activeNavigation(from: root), nav.viewControllers.count > 1 {
            let depth = nav.viewControllers.count - 1
            nav.popViewController(animated: true)
            Diagnostics.mark("gesture 2f: back → pop (depth \(depth))")
            return true
        }
        return false
    }

    private func isOnScrollView(at point: CGPoint, in view: UIView) -> Bool {
        guard let hit = view.hitTest(point, with: nil) else { return false }
        var current: UIView? = hit
        while let v = current {
            if let sv = v as? UIScrollView {
                let canScrollH = sv.contentSize.width > sv.bounds.width + 1
                let canScrollV = sv.contentSize.height > sv.bounds.height + 1
                return canScrollH || canScrollV
            }
            current = v.superview
        }
        return false
    }

    /// 切栏目：不循环。滑到最左（第 0 栏）再左滑就停住，最右同理。
    private func switchTab(_ direction: Int) {
        let cur = UserDefaults.standard.integer(forKey: "melo.mac.currentTab")
        let next = cur + direction
        guard next >= 0, next <= 3 else {
            Diagnostics.mark("gesture: tab 已到边界 (\(cur)\(direction > 0 ? "→" : "←") 越界)")
            return
        }
        UserDefaults.standard.set(next, forKey: "melo.mac.currentTab")
        NotificationCenter.default.post(name: .meloSwitchTab, object: nil, userInfo: ["index": next])
        Diagnostics.mark("gesture: tab → \(next)")
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// 找到当前 firstResponder（遍历视图树）
extension UIView {
    var currentFirstResponder: UIView? {
        if isFirstResponder { return self }
        for sub in subviews {
            if let r = sub.currentFirstResponder { return r }
        }
        return nil
    }
}

/// UIKeyCommand 的 action：从 AppDelegate 的 keyCommands 派发到这里。
/// 文本框聚焦时不抢按键（AppDelegate.keyCommands 里已做同样判断）。
extension MacGestures {
    @objc func handleShortcutAction(_ command: UIKeyCommand) {
        if let fr = Self.keyWindow()?.currentFirstResponder,
           fr is UITextField || fr is UITextView { return }
        guard MacGestureSettings.on(MacGestureSettings.keyboardShortcuts) else { return }
        guard let raw = command.propertyList as? String,
              let action = ShortcutStore.Action(rawValue: raw) else { return }
        ShortcutStore.perform(action)
    }
}

// MARK: - 「右滑返回」的页面登记表

/// 让二级页面自己登记一个 dismiss 动作。
///
/// 直接对 SwiftUI 的导航栈调 `popViewController` 有风险：UIKit 退了一页，
/// SwiftUI 自己的状态还以为在栈里，之后同样的 NavigationLink 可能点不动。
/// 所以由页面自己 `@Environment(\.dismiss)` 收尾，手势只负责叫「栈顶那一页」。
final class MacBackCenter {
    static let shared = MacBackCenter()
    private var handlers: [(id: UUID, action: () -> Void)] = []

    var isEmpty: Bool { handlers.isEmpty }

    func register(_ id: UUID, action: @escaping () -> Void) {
        handlers.removeAll { $0.id == id }
        handlers.append((id, action))
    }

    func unregister(_ id: UUID) {
        handlers.removeAll { $0.id == id }
    }

    /// 返回栈顶那一页；没有登记则返回 false，交给调用方兜底
    @discardableResult
    func goBack() -> Bool {
        guard let last = handlers.last else { return false }
        last.action()
        return true
    }
}

/// 挂在二级页面的根视图上：出现时登记、消失时撤销。
struct MacBackScope: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { MacBackCenter.shared.register(id) { dismiss() } }
            .onDisappear { MacBackCenter.shared.unregister(id) }
    }
}

extension View {
    /// Mac：把这一页登记为「右滑可返回」。iOS 上不存在这个修饰器。
    func macBackScope() -> some View { modifier(MacBackScope()) }
}
#endif
