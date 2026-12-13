import SwiftUI

/// 播放页下滑手势（overlay 方案）。enabled=false 时不挂任何手势。
/// 保留 enabled 是为了「浮层打开时不接管」等场景。
struct DismissGestureModifier: ViewModifier {
    let enabled: Bool
    /// 拖动中回调（translation、predictedEndTranslation）
    var onChanged: (CGSize, CGSize) -> Void
    /// 松手回调（translation、predictedEndTranslation）
    var onEnd: (CGSize, CGSize) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.gesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { value in
                        guard value.translation.height > 0 else { return }
                        var t = Transaction()
                        t.animation = nil
                        t.disablesAnimations = true
                        withTransaction(t) {
                            onChanged(value.translation, value.predictedEndTranslation)
                        }
                    }
                    .onEnded { value in
                        onEnd(value.translation, value.predictedEndTranslation)
                    }
            )
        } else {
            content
        }
    }
}

/// 播放页呈现：**只用 overlay**（等价于 Apple Music 的做法）。
///
/// 为什么不用 UISheetPresentationController（.sheet）：
///   - `.large` detent 的高度只是「完全展开框架」的约 90%，顶部天然留约 10% 的缝，
///     没有公开 API 能去掉；硬改 presentedView.frame 又会让 SwiftUI 按新高度重排，
///     表现为「封面整体上移」，靠补 padding 也很难做稳。
///   - Apple Music 本身也不是 sheet：它是自定义 presentation（或 fullScreen + pan），
///     所以能做到「从屏幕最顶端就铺满 + grabber 自绘 + 跟手下拉」三全。
///   - overlay 天然满足：全屏覆盖、下滑时整页跟手下移、底下 TabView 实时透出。
///
/// 因此此前的「系统动画(验证)」开关及其 SheetDetentBridge 一并停用。
struct PlayerPresentationModifier: ViewModifier {
    @EnvironmentObject private var player: PlayerEngine

    func body(content: Content) -> some View {
        content.overlay(
            Group {
                if player.opensFullPlayer {
                    PlayerView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea()
                        .zIndex(999)
                        .transition(.opacity)
                }
            }
        )
    }
}
