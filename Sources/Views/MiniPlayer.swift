import SwiftUI

/// 首页迷你播放条。
///
/// 布局约束（用户指定）：
///   - 上边缘位置与高度保持不变（内容行高不变，只是去掉原来的悬浮感）；
///   - 左右铺满、下边缘直接和 TabBar 贴靠，中间不留空隙 —— 用 safeAreaInset
///     挂在 TabBar 正上方，并且这里不再加水平/底部内边距、不做圆角；
///   - 背景是磨砂玻璃（.ultraThinMaterial）＋一层可调不透明度的底色，
///     透明度在「设置 → 快捷手势设置」里调整，越大越实、越小越透。
struct MiniPlayerBar: View {
    @EnvironmentObject private var player: PlayerEngine
    @Binding var showPlayer: Bool

    /// 磨砂层底色的不透明度（设置里可调）
    @AppStorage("melo.miniPlayerOpacity") private var bgOpacity: Double = 0.72

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                // 顶部一条 0.5pt 细线：和 TabBar 连成一体的同时保留一点层次，
                // 不至于让播放条和导航栏糊成一片。
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.5)

                HStack(spacing: 10) {
                    ArtworkView(url: track.artwork, size: 40, corner: 5)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.secondaryLabel)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Button {
                        player.toggle()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(width: 36, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
            }
            // 磨砂玻璃：Material 负责模糊，底色负责可调的不透明度
            .background(
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Rectangle().fill(Color(UIColor.systemBackground).opacity(bgOpacity))
                }
            )
            .contentShape(Rectangle())
            .onTapGesture { showPlayer = true }
        }
    }
}
