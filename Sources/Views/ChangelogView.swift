import SwiftUI

struct ChangelogEntry: Identifiable {
    let version: String
    let date: String
    let notes: [String]

    var id: String { version }
}

/// 版本更新细节。藏在「版本号连点 7 次」后面，平时不占地方。
enum Changelog {
    static var entries: [ChangelogEntry] {
        [
            ChangelogEntry(version: "4.9.7", date: "2026-12-13", notes: [
                "修「苹果扫安卓二维码，安卓收不到苹果的数据」：两端同步 JSON 的字段名原来不通用——苹果发 savedCollections / likedArtists / importedPlaylists / customGenres、曲目写 sourceID，安卓读的是 collections / artists / playlists / genres、sourceId，而且苹果曲目没有显式 id，安卓会把整包当成空数据。现在统一成同一份传输格式，并兼容旧版本字段。",
                "同步发送端会显示接收端真实导入结果，不再无论成功失败都提示「已发送」。",
                "修「扫一扫黑屏」：相机预览层原来只在创建时按 0×0 的初始尺寸设了一次 frame，之后不再跟随布局；现在随视图尺寸实时更新，并显式处理相机权限被拒 / 无可用相机的情况，给出可点击的「打开系统设置」。",
                "播放页底部改为和安卓一致的两栏：左下时钟 = 音源与音质，右下三条横线 = 播放历史 / 待播清单；收起播放页改用下拉手势，不再单独占一个按钮。",
            ]),
            ChangelogEntry(version: "4.9.6", date: "2026-12-12", notes: [
                "修复「音乐源 → 来源绑定 → 编辑艺人绑定」按钮点不开：整页为拖动排序常驻编辑态会让 List 里的按钮失效，现改为 plain 样式绕过拦截。",
                "「编辑艺人绑定」支持选择任意内置源 / 自定义源，不再固定歌曲宝。",
                "Hi·FLAC 广告拦截增强：目标时长未知时改用候选集中位数做基准，带约 12 秒酷狗广告的拼装文件作为离群值被拒收。",
            ]),
            ChangelogEntry(version: "4.9.5", date: "2026-12-12", notes: [
                "修复缓存与本地库混居：以前缓存文件直接写进本地音乐目录，被当成导入音乐，同一首歌出现「网络身份 + 本地文件身份」两条记录——从本地库点播刚下载过的歌时按文件路径查缓存键必然未命中，于是重复下载、最近播放出现两条。",
                "缓存目录独立为 AudioCache，首次启动自动把旧缓存（含索引）整体搬迁过去，已下载的歌曲不用重下。",
                "本地库扫描不再收编缓存文件。",
                "最近播放 / 播放历史改按「歌名 + 艺人」识别同一首歌，并把旧的双条记录一次性合并。",
            ]),
            ChangelogEntry(version: "4.9.4", date: "2026-12-12", notes: [
                "重写缓存管理（根因修复，不只是打补丁）：以前有 5 条各自独立的规则会让缓存「命中不了」——① 音源开关/锁定源一变就删文件；② 缓存键用 track.id，同一首歌在不同页面 id 不同，键跟着变；③ 写缓存要等播放稳定 30 秒、切歌就取消，听不到 30 秒等于一首都没存；④ 索引全量覆盖写、没有备份，写坏就全丢；⑤ StreamCache 里的直链抢在本地文件前面，明明下载过还是走网络。",
                "新的唯一判据：索引里有这篇文件、文件在磁盘上、长度正常 → 直接播本地，0 网络。音源开关、音质档位、锁定源都不再删除文件。只有手动删除、清除缓存、主动换音质、文件损坏才删。",
                "缓存键改成「歌的身份」：YouTube 用 videoId，平台曲目用 source:id，都没有就用「艺人+标题+时长」指纹。同一首歌从任何入口点进来都命中同一份文件；换源找到的同一首歌也能复用。",
                "写缓存提前到起播后 3 秒，且不再因切歌取消 —— 按曲目存，跟当前在放哪首无关。并发限 2 首，不和起播抢带宽。",
                "索引加了 .bak 备份；命中时不再每次都写盘（60 秒最多一次）。升级前的旧缓存会自动迁移到新键，不用重新下载。",
                "「高级诊断」顶部新增「音频缓存」一栏：直接显示最近一次是命中本地文件还是未命中，以及原因。",
            ]),
            ChangelogEntry(version: "4.9.3", date: "2026-12-12", notes: [
                "缓存优先于「锁定音源」：解析顺序原本是「锁定源 → 本地文件 → 缓存」，只要曾经手动选过音源（或开了指定源模式），就永远跳过缓存、每次重新下载——这正是「点了歌还在重新下载缓存」的成因。现在缓存检查提到最前：本地已有文件就直接播，不联网、不解析。",
                "顺带修「拖进度条到没缓冲的地方会卡」：缓存没命中时播的是网络流，拖到未缓冲区间就要现等；缓存优先后，命中缓存的歌整首都在本地，拖到哪都能立刻播。",
            ]),
            ChangelogEntry(version: "4.9.2", date: "2026-12-11", notes: [
                "修「缓存好像没用、每次播放都重新下载」：cachedURL 里原本有一条规则 —— 缓存音质低于当前设置音质就判过期、把文件删掉重下。只要设置是 high/lossless、而某次实际拿到的是 normal，就会永远命中不了。现在不再因音质差异删缓存（低音质也能播），要升级请在播放页手动重新缓存。",
                "修「启动时反复清缓存」：旧版缓存清理那段没有一次性标记，每次初始化都会跑；索引文件一旦写失败，下次启动又读回旧索引、又清一遍。现在加了 melo.cache.purged.legacy.v1 标记，只清一次。",
            ]),
            ChangelogEntry(version: "4.9.1", date: "2026-12-11", notes: [
                "缓存默认永不清理：听过的歌一直留着，不再按「最久没播放」淘汰（设置 → 存储 里可关掉这个开关，回到按上限淘汰）。目的是加快加载、省流量。",
                "专辑图跟着缓存一起留：封面磁盘缓存从 Caches 搬到 Documents/ArtworkCache（Caches 会被系统在存储紧张时清空，清了离线就没图），并排除 iCloud 备份；缓存音频落盘时顺手把封面预取到本地。离线播放也有专辑图了。",
            ]),
            ChangelogEntry(version: "4.9.0", date: "2026-12-11", notes: [
                "移除「蓝牙自动化播放」：iOS 在 App 后台且未播放时会挂起进程，收不到蓝牙事件，这个方案本身走不通，删掉免得误导。要「连车载自动播」请用系统自动化（快捷指令 → 自动化 → 蓝牙）。",
                "「打开 App 时自动播放」扩充为 6 种内容：我的收藏 / 最近播放 / 收藏的专辑 / 收藏的歌单 / 指定歌单（下拉）/ 指定专辑（名字或 browseId）。选项后面带数量，选之前就知道会播什么。",
                "修复启动变慢：起播不再强制推出全屏播放页（播放页要渲染模糊大图和封面，一进 App 就弹会明显卡一下）。现在只后台起播，迷你播放条上能看到。",
            ]),
            ChangelogEntry(version: "4.8.3", date: "2026-12-11", notes: [
                "新增「打开 App 时自动播放」（设置 → 播放）：可指定歌单 / 专辑 / 单曲，冷启动进界面时自动起播；只在本进程第一次触发一次，从后台切回来不会重复播。",
                "蓝牙自动化补了一个坑：如果蓝牙在 App 启动前就已经连着，系统不会再发「新设备可用」事件，光等通知永远不会触发。现在启动后 1.2 秒会主动查一次当前音频路由，已连蓝牙就直接按规则走。",
                "自动化播放的状态行也会显示「启动时检查」的结果，方便确认到底走没走到匹配逻辑。",
            ]),
            ChangelogEntry(version: "4.8.2", date: "2026-12-11", notes: [
                "修「自动化播放不触发」：根因是音频会话只在真正起播时才 setActive，而系统的路由变化通知只在会话活跃时才会发 —— 没人放歌的时候 App 根本收不到「蓝牙连上了」。现在启动时用 .mixWithOthers 主动激活会话：能收到通知，又不会把别人正在放的音乐掐掉。",
                "自动化播放设置里加了状态行：显示「最近一次检测到的音频输出（设备名 · 类型 · 原因）」，没收到过就提示先去连一次设备。查问题时不用再猜。",
                "加了一条明确的出口说明：iOS 在 App 后台且没在播放时会挂起进程，收不到蓝牙事件，所以「上车自动播」必须用系统自动化（快捷指令 → 自动化 → 连接到蓝牙 → 运行 Melo 的「播放歌单」）；设置里给了直达快捷指令的入口。",
            ]),
            ChangelogEntry(version: "4.8.1", date: "2026-12-11", notes: [
                "自动化播放改成点选设备：进编辑页会列出「当前连着的蓝牙」+「之前连过的设备」，点一行就选中，不用手打（手打仍保留兜底）。",
                "新增触发条件三项：只在没在播放时自动播 / 断开蓝牙时自动暂停 / 只播前 N 首（0 为全部）。",
                "规则列表每条下面直接显示它的深链（melo://playlist/… 或 melo://album/…），可长按复制。",
                "深链支持专辑名：melo://album/太阳之子 会先搜索再打开第一个专辑结果 —— 之前把名字当 browseId 去拉，所以才会「App 打开了但专辑页空着」。MPREb_ 开头的仍按 ID 直开。",
            ]),
            ChangelogEntry(version: "4.8.0", date: "2026-12-11", notes: [
                "新增「自动化播放」（设置 → 播放）：连上指定蓝牙设备时，自动播放某个歌单或专辑。点 + 添加规则，设备名可以用「用当前连着的设备」直接取，也可以从历史设备里选；目标选歌单（下拉）或专辑（填 browseId）。左滑删除规则。",
                "规则编辑页会把对应深链显示出来（melo://playlist/<uuid> 或 melo://album/<browseId>），可直接选中复制，拿去配快捷指令。",
                "触发原理：iOS 只在蓝牙音频路由切换时通知 App（连上耳机/车载并把声音切过去）。蓝牙连了但音频没切的情况不会触发，这是系统限制。",
            ]),
            ChangelogEntry(version: "4.7.2", date: "2026-12-11", notes: [
                "补齐深链（URL Scheme）：注册 melo://，支持 melo://album/<browseId>、melo://playlist/<id>、melo://search?q=关键词。这是 Apple Music 用 music:// 开专辑的同一套机制 —— 之前本 App 既没有 URL Scheme、内部也没有深链路由，所以快捷指令只能弹层。",
                "打开专辑改为全屏页面呈现（带导航栏和关闭），不再是一张 sheet 卡片；配合深链，任何 App / 快捷指令「打开 URL」动作 / Safari 都能直接跳进来。",
                "App Intents 的三个动作保留；「打开 URL」动作填 melo://album/MPREb_xxx 也能用（iOS 15 可用这条兜底）。",
            ]),
            ChangelogEntry(version: "4.7.0", date: "2026-12-11", notes: [
                "支持 iOS 快捷指令 / Siri（iOS 16 及以上）：新增三个动作 —— 播放歌单（可选 App 里已导入的歌单）、打开专辑（填 browseId）、搜索（填关键词并直接出结果）。",
                "自动化用法：快捷指令 → 新建自动化 → 添加动作 → 搜索「Melo」即可看到这三项；也可以直接在快捷指令里搜「Melo」。Siri 短语：\"用 Melo 播放歌单\" / \"用 Melo 搜索\" / \"用 Melo 打开专辑\"。",
                "打开专辑走的是弹层呈现（不是推导航栈），因为搜索/资料库用的是旧式 NavigationLink 栈，无法从外部 push。",
            ]),
            ChangelogEntry(version: "4.6.13", date: "2026-12-11", notes: [
                "播放条透明度并进「外观」小节，不再单独占一个「播放条」分区。",
                "高级诊断并进「音乐源」小节（和音源设置同一组），不再单独分区。",
                "删除设置页里的解释性小字（音量键、备份恢复、艺人页、下拉设置、同步开关五处），只留标题和控件。",
            ]),
            ChangelogEntry(version: "4.6.12", date: "2026-12-11", notes: [
                "设置页分区重排：高级诊断从「关于」移到「音乐源」下面；迷你播放条透明度从「快捷手势」移到「外观」下面；备份与恢复上移到「同步」下面。",
                "项目 GitHub 地址移到「设置 → 关于 → 作者」下面（原来在更新记录页顶部，现在两处都有入口更绕，只保留设置里这一处）。",
                "左边缘右滑关闭播放页打开后，下滑关闭会停用（两种关闭方式互斥）。",
            ]),
            ChangelogEntry(version: "4.6.8", date: "2026-12-10", notes: [
                "底部导航栏改成磨砂玻璃：原来是 configureWithOpaqueBackground + 实色底，TabBar 是一块不透明色块，列表滚过去透不出来。现在改成透明底 + 系统超薄材质模糊（systemUltraThinMaterial），只留 18% 底色保证图标文字清晰。",
                "补齐 4.4.5 之后的更新记录（之前一直停在这一版，后面几版都没写）。",
            ]),
            ChangelogEntry(version: "4.6.7", date: "2026-12-10", notes: [
                "左边缘右滑关闭播放页：改用 UIKit 的 UIScreenEdgePanGestureRecognizer，直接挂到 window 上。之前用 SwiftUI DragGesture，会和页面里的大量按钮、横向滚动抢识别，滑了没反应。现在只在屏幕左缘起手、系统负责防误触，和系统返回手势同源；过 1/3 屏宽或甩得够快就关闭，否则弹簧回弹。",
                "该手势默认关闭，需要到 设置 → 快捷手势设置 → 左边缘右滑关闭播放页 手动打开（避免和页面内横向操作冲突）。",
                "新增设置「艺人页默认展开专辑与歌曲」：打开后进入艺人页专辑和歌曲直接全部铺开；关闭则先收起（专辑横向预览 5 张、歌曲 8 首），仍可点分区右侧「显示全部」。",
                "播放页入场动画从 easeOut 换成 spring，更接近系统弹起的手感。",
            ]),
            ChangelogEntry(version: "4.6.5", date: "2026-12-10", notes: [
                "播放页彻底放弃系统 sheet：那个「播放页下滑用系统动画(验证)」开关连同整套 SheetDetentBridge 一并删除。原因是 iOS 的 .large sheet 只有屏幕 90% 高，顶部那条缝是系统设计、没有公开 API 能去掉，硬改 frame 又会让封面整体上移。Apple Music 播放页本身也不是 sheet，它用自定义 presentation 做到全屏 + 可下拉；本 App 对应的做法就是 overlay。现在统一走 overlay：全屏覆盖、下滑整页跟手、底下 TabView 实时透出。",
                "首页迷你播放条：上边缘高度不变，左右铺满、下边缘直接贴住 TabBar 不留缝；磨砂玻璃半透明 + 顶部 0.5pt 发丝线；透明度可在 设置 → 快捷手势设置 调节。",
            ]),
            ChangelogEntry(version: "4.6.0", date: "2026-12-10", notes: [
                "跨设备同步：手机端新增「扫一扫」，扫车机/大屏上的二维码自动连接并推送「音源设置 + 收藏 + 自建分类」，全程不用手动输入验证码；接收端已有数据时先弹窗确认再覆盖。",
                "分类浏览继续补强：年代 / 中医预置分类、+ 号自建分类、长按改名改关键词或删除、分类内可单独移除某个歌单。",
            ]),
            ChangelogEntry(version: "4.4.5", date: "2026-12-10", notes: [
                "音乐源行排版修正：编辑态常开会自动给行加左侧缩进、给右侧拖动把手留宽度，原来 12pt 间距 + 固定宽按钮一挤，文字不齐还很挤。现在间距收到 8pt、名称与状态优先占位、登录按钮固定宽度、开关缩到 0.88，并去掉行的额外缩进。",
                "修「设置里拖过的音源顺序，播放页的音源面板没跟着变」：面板原来读的是内置固定顺序，现在读拖动后的顺序。",
                "修「从备份恢复点了文件没反应」：换成原生 UIDocumentPicker（asCopy = true，先复制进沙盒再读），不再依赖 fileImporter —— 它和 fileExporter 挂一起会互相顶掉，而且安全作用域 URL 经常读失败。",
            ]),
            ChangelogEntry(version: "4.4.4", date: "2026-12-10", notes: [
                "修「控制中心卡片不显示本 App 图标、点击无落点」：上一版加的 ExternalContentIdentifier 在 iOS 15 上会被当成「外部内容」，系统反而不把会话归属给本 App。已移除，只保留标准队列字段 + beginReceivingRemoteControlEvents。",
            ]),
            ChangelogEntry(version: "4.4.3", date: "2026-12-10", notes: [
                "播放页下拉更跟手：拖动过程改成显式空事务（不再走隐式动画插值），整页位移交给 GPU 合成，不再逐帧重绘模糊底图与歌词；另外整页加了合成组，长按拖动那种发涩感基本没了。",
                "松手衔接：原来一松手播放页就原地消失，看着很突兀。现在先顺着手指方向滑出屏幕再关闭，快速一甩也会直接关闭（用预测位移判断）。",
            ]),
            ChangelogEntry(version: "4.4.2", date: "2026-12-10", notes: [
                "修「锁屏 / 控制中心的正在播放卡片点不进 App」：补上 beginReceivingRemoteControlEvents 声明，并给 Now Playing 补了 ExternalContentIdentifier 与队列序号——缺这两样时，卡片能显示、上下曲也能控制，但系统不认为这个会话「属于」本 App，点击就没有落点。",
            ]),
            ChangelogEntry(version: "4.4.1", date: "2026-12-10", notes: [
                "修「资料库下拉概率性不触发」：三个原因一起处理——① 只在 isDragging 时判定，松手回弹那一下 isDragging 已是 false，拉到阈值后立刻松手就被漏掉，现在松手后有 0.45s 判定窗口；② 冷却从 2s 缩到 0.8s，连续尝试不会被静默挡住；③ 列表重建后旧监听失效，现在会自动重新挂上。",
            ]),
            ChangelogEntry(version: "4.4.0", date: "2026-12-10", notes: [
                "新增「跨设备同步（接收）」：设置 → 个人 → 跨设备同步，这台设备会显示二维码与配对码；手机扫码后把音源设置、收藏与自建分类推过来。（手机端的「扫一扫并发送」下一版补）",
                "修「从备份恢复时点了 JSON 文件没反应」：导入器原来和导出器挂在同一条修饰链上，iOS 15/16 会把其中一个顶掉。现在导入器单独挂在背景层，各走各的。",
            ]),
            ChangelogEntry(version: "4.3.4", date: "2026-12-10", notes: [
                "修「音乐源拖不动」（第三次，这次找到真因）：SwiftUI 的 editMode 只能挂在 List 上，挂在 Section 上不起作用——前两版就是这么空的。现在整页开启编辑态，音乐源每行右侧有系统拖动把手，按住行也能直接拖。为配合编辑态，「编辑艺人绑定」改成以卡片方式打开。",
                "快捷手势的「触发距离」也改成自己填：默认 120pt，可填 40–300pt，不再是固定选项。",
                "音量键双击间隔的说明里补了默认值（80–300ms）。",
            ]),
            ChangelogEntry(version: "4.3.3", date: "2026-12-10", notes: [
                "修「分类下所有歌单打开都是同一首歌（柴可夫斯基）」：这是上一版加缓存时把缓存键写成了固定字符串，所有歌单共用一个缓存槽，于是第一个歌单的内容被当成全部。缓存键已改成「平台 + 歌单 id」，各歌单互不干扰；旧的错误缓存不会再被读到。",
            ]),
            ChangelogEntry(version: "4.3.2", date: "2026-12-10", notes: [
                "音量键「双击间隔」改成自己填：两个输入框分别填最短和最长毫秒数，默认 80–300ms；最短不低于 80、最长不超过 900，填反了会自动把最长抬到最短 + 50。",
            ]),
            ChangelogEntry(version: "4.3.1", date: "2026-12-09", notes: [
                "修「资料库下拉完全没反应」：上一版把条件堆成四条，其中「列表内容高度必须大于容器高度」在 SwiftUI 的 List 上并不可靠，直接把触发卡死了。现在只保留两条必须的——拉出距离够、方向基本垂直。",
                "设置新增「快捷手势设置」：资料库下拉打开设置可以单独开关；触发距离可调（60–200pt，默认 90pt）。拉不出来的可以把距离调小，容易误触就调大。",
                "修「关掉 YouTube 后首页、排行榜还留着 YouTube 的歌和列表」：首页的 YouTube 货架、排行榜的 YouTube 区块现在跟随音源开关，关掉就整块不显示；最近播放与收藏里的 YouTube 曲目也会一并隐藏。",
            ]),
            ChangelogEntry(version: "4.3.0", date: "2026-12-09", notes: [
                "分类页与歌单页加缓存（内存 + 磁盘，30 分钟）：打开秒出、退出再进不再重新加载，也不再重复费流量。过期的会在后台静默刷新，你看到的是旧内容先出来、随后自动更新。",
                "分类可以长按了：官方分类（华语 / 欧美 / 摇滚…）只能「删除」（平台的分类名改不了，所以不显示修改）；【古琴】【BPM】【年代】【中医】和自建分类可以「修改名称与关键词」或删除。",
                "分类里的歌单也能长按「从分类里移除」——只从分类里移掉，歌单本身不受影响。",
            ]),
            ChangelogEntry(version: "4.2.1", date: "2026-12-09", notes: [
                "设置 → 音量键切歌 下面新增「双击间隔」：可以分别设定最短和最长间隔（默认 150–600ms，最短不低于 80ms，最长不超过 900ms）。只有两次按下的间隔落在这个区间内才算双击：太快是手滑误触，太慢是两次独立的音量调节，都不会切歌，也不会顶掉调音量。",
                "修「音乐源拖不动」：不再依赖 iOS 16 的 editActions（部分机型不出手势），改成这一段常驻编辑态 + onMove，iOS 15/16 都能按住行直接拖，行右侧也有系统把手。",
                "修「资料库轻滑就打开设置」：判定改为看列表被拉出顶部多少（也就是「资料库」这三个字下移的距离），必须超过 130pt 才算；横向卡片、短内容、往上滚一律不触发，歌单列表的正常滚动不再被打断。",
                "修「Hi·FLAC 有时播出一段 13 秒的『酷我音乐已为您开启免费听歌权限』」：这其实是音源对无权限曲目返回的试听提示音。现在播放中一旦发现「目标是整首歌、实际流不到 25 秒」，立刻停止并提示换源，不会再当歌放下去。",
            ]),
            ChangelogEntry(version: "4.2.0", date: "2026-12-09", notes: [
                "分类浏览新增【年代】：点进去按 60 后、70 后、80 后、90 后经典老歌与怀旧老歌分节列出歌单。",
                "分类浏览新增【中医】：中医养生音乐、五音疗法、五腧穴歌、方剂学方歌、中药歌、中药名（红花 / 百合 / 野菊 / 佩兰 / 胖大海 / 薄荷 / 忍冬 / 丁香 / 王不留行 那一类）分节展示。",
                "分类网格末尾新增「+」：可以自建分类，填名称和一组关键词（每行一个），点进去按关键词分组出歌单；长按自建分类可删除。",
                "【年代】【中医】没有走平台官方分类——网易云根本没有这些分类，走的是歌单关键词搜索，所以每个关键词单独一节。",
            ]),
            ChangelogEntry(version: "4.1.0", date: "2026-12-09", notes: [
                "修「资料库轻微滑动就打开设置」这个累积了几版的 bug：原判断用的是绝对滚动偏移（contentOffset <= -90），而列表因为状态栏/搜索栏本来就有顶部 inset，静止时偏移就是负数，于是一碰就触发。现在改成用拖动手势的位移判断：必须从列表顶部向下拉超过 110pt，横向分量不能超过纵向的 60%，其它方向的滑动一律不触发。",
                "Mac：播放页打开浮层时按鼠标位置分流——鼠标在左侧三分之一上滑打开「播放清单」，在中间或右侧上滑打开「音乐源」，两者不再互相抢。",
                "Mac：浮层尺寸改为随窗口自适应（大窗口更大，窄窗口自动收），不再是固定的 560×600；车机与平板同样受益。",
                "Mac：设置页去掉了「滚到底/上滑退出」的手势，只保留左上角返回，避免误触退出。",
                "Mac：删除页面里的「右滑返回登记」机制（它在 Catalyst 15 上会崩），右滑返回改为直接走导航栈。",
                "关闭 YouTube 音源后联动：正在播的 YouTube 曲目立即停止并清空队列；此后任何入口点到的 YouTube 曲目都不再播放，其他音源不受影响。",
                "列表滑动更顺：播放进度（每 0.5 秒更新）从全局播放器对象里拆出来，只有播放页观察它，列表行不再每 0.5 秒整片重算。",
            ]),
            ChangelogEntry(version: "4.0.0", date: "2026-12-09", notes: [
                "全新 App 图标：两个相连的十六分音符（♬），浅蓝 → 青 → 淡紫 → 杏 → 鹅黄的斜向渐变，保留原来的红色渐变底，形状取自标准字形、等比放大不重绘。",
                "图标只改了前景符号与配色，底色、圆角、留白比例都没动；桌面小尺寸下仍能看清两个符头和双符杠。",
                "设置页去掉了第一栏的「返回资料库」：这一栏没必要，左上角返回就够了。",
                "「音乐源」和「登录与验证」合并成一张列表：每个音源一行，右边同时放着「登录 / 已验证」按钮和启用开关，不用再进第二个页面找登录入口。",
                "音源排序改成直接长按拖动：像系统里调顺序那样按住一行上下拖即可，不用先点「编辑」，右上角的编辑按钮已去掉。",
            ]),
            ChangelogEntry(version: "3.2.3", date: "2026-12-06", notes: [
                "「音乐源」从版本号彩蛋页移到设置首页：可拖动排序（同一首歌多个音源都能播时，排在前面的先用），每行右侧可直接关掉不用的音源；登录与验证收进它下面的子页面「登录与验证」。",
                "资料库打开设置的手势改成「从屏幕右边缘向左滑」，只在资料库这一页、且必须从右边缘起手才生效。原来那条「列表顶部下拉」已撤掉——它正是「在设置页里下滑又开出一个设置页」的原因：检测器会绑到设置页自己的列表上。",
                "修「设置界面上滑会再次打开设置页」：随上面那条一起消失，设置页里任何滑动都不再触发打开设置。",
                "专辑里付费曲目不再整张显示「没有音源」：付费只影响当前平台取流，不再等于「不可播放」；App 会继续按歌名 + 艺人去 Hi·FLAC 等源找同一首。",
            ]),
            ChangelogEntry(version: "3.2.2", date: "2026-11-24", notes: [
                "资料库页新增下拉手势：在列表顶部继续下拉一段距离即打开设置，触发时有一次轻震动反馈。只在最顶部下拉才生效，歌单和列表的正常下滑不会误触。",
                "设置页顶部新增「返回资料库」，一键回到资料库。",
                "修「播放页点艺人名没反应」：以前跳板只藏在「现在就听」，从搜索/资料库打开播放页时关掉后不经过它，艺人页其实打开了但看不见。现在无论从哪个栏目打开播放页，点艺人名都会自动切回「现在就听」并进入艺人页。",
                "修「排行榜的 YouTube 榜单刷新不出来」：以前第一次没代理失败一次后，App 就永久标记「试过了」不再重试，网络恢复也刷不出。现在失败只做 5 分钟短冷却，过后自动重试；下拉刷新仍可立即重试。",
                "修列表滑动卡顿：封面内存缓存的键写死成固定值，和实际加载尺寸对不上，导致缓存从不命中、快速滑动时每行重新解码。现在键按实际尺寸匹配，滑动明显顺畅。",
                "搜索结果排序：搜到的人和艺人页对得上时，按艺人页刷新出的正确曲目顺序排列，而不是搜索接口的模糊排序。",
                "修「音源验证登录后再点就提示已保存并直接退出，过期后反而没法重新验证」：验证型平台（歌曲宝人机验证）进入页面先清旧 Cookie、验证通过后不再自动关闭，只给成功提示，随时能在同一页重新验证；普通登录平台仍保持登录成功自动收起。",
            ]),
            ChangelogEntry(version: "3.2.1", date: "2026-11-24", notes: [
                "备份现在包含所有音源的网页登录 Cookie（YouTube、网易云、QQ、酷我、歌曲宝等）。以前备份只存收藏和歌单，卸载重装后登录态全丢、要逐个重新登录；现在导出一次备份，重装后导入，资料和登录一起恢复。",
                "恢复登录态时只覆盖备份里有的平台，不会清掉当前已经登录的其他账号。",
                "提醒：备份文件含登录凭据，请只存在自己能访问的位置（如自己的 iCloud Drive），不要发给别人或放公共网盘。",
            ]),
            ChangelogEntry(version: "3.2.0", date: "2026-11-20", notes: [
                "修「列表里点正在播放的歌会从头重播」：现在只回到播放页，暂停状态直接续播。",
                "进度条与缓冲条稳定性：seek 后位置立即乐观更新、短动画过渡，不再闪动回跳；缓冲位置只增不减，不再倒退重新缓冲。",
                "歌曲宝「网页验证通过但 App 放不了」：改用已验证的浏览器会话通道取流，cf_clearance 这类 HttpOnly Cookie 终于能生效。",
            ]),
            ChangelogEntry(version: "2.0.12", date: "2026-11-16", notes: [
                "修复 YouTube 不能播放：PO Token（Proof of Origin）正式接入播放链路。YouTube 2024 年起对 player 接口强制要求 PO Token，没有就返回 LOGIN_REQUIRED / format=0。此前 PO Token 铸造只在高级诊断里验证过，没接进播放流程。现在起播前自动铸 Token（BotGuard 挑战 → integrityToken → PO Token），缓存约 20 分钟，过期或收到 LOGIN_REQUIRED 自动重铸。",
            ]),
            ChangelogEntry(version: "2.0.11", date: "2026-11-16", notes: [
                "Mac 触控板手势（快滑才触发，慢滚翻列表不受影响）：播放页左右滑切歌；上下滑调节系统音量；播放页下滑关闭播放页。",
                "切栏目手势可选「两指（避开横向滚动）」或「三指」：排行榜、喜欢艺人等横向滚动区域自动避开，不再冲突。三指模式需在 系统设置 → 辅助功能 → 触控板 开启「三指拖移」。",
                "键盘快捷键支持自定义：设置 → 自定义快捷键，点「修改」后按下想要的组合键即可绑定。默认：空格播放/暂停，⌘←/⌘→ 切歌，⌘↑/⌘↓ 音量，Esc 关播放页。打字时自动让路，媒体键（F7/F8/F9）始终有效。",
            ]),
            ChangelogEntry(version: "2.0.10", date: "2026-11-16", notes: [
                "Mac 版「点播放条闪退」已在真机验证修复。根因经系统崩溃报告确认：PlayerView.body 里的 Swift 断言（SwiftUI 渲染层），2.0.9 去掉全屏模糊 + 改 overlay 后消失——在这台 2011 MacBook Pro（Intel HD 3000、无 Metal）上实测：真实封面、播放、控制按钮全部正常。",
                "工程兼容 Xcode 14.3 / Swift 5.8：并发闭包不再捕获局部 var（先取快照）、guard let self 提前绑定。以后可以直接在这台 Mac 上出包，不再依赖云端。",
            ]),
            ChangelogEntry(version: "2.0.9", date: "2026-11-16", notes: [
                "修「点播放条立刻闪退、调不出播放器」：Mac 上不再用 fullScreenCover 弹播放页，改成同屏覆盖（overlay）。fullScreenCover 在 Catalyst 上要走一套 presented view controller + 转场，是这一步最大的嫌疑，直接绕开；收起方式不变（下滑 / 点箭头）。",
                "播放页全屏模糊封面在 Mac 上换回渐变底色。60pt 的整屏 blur 对老显卡（尤其 2011 这类走 Metal 兼容层的机器）负担很重，渲染层一崩就表现为「界面刚要出来就退」。iOS 保留原来的模糊效果。",
                "App 现在会自己读系统的崩溃报告：启动时去 ~/Library/Logs/DiagnosticReports 找最近的 Melo-*.ips，把终止原因和崩溃线程前 20 帧（符号名）抄进运行日志。设置 → 高级诊断 里也有「崩溃报告」按钮，闪退后点一下再复制发来，就能看到精确到函数的崩溃栈，不用手动翻目录。",
            ]),
            ChangelogEntry(version: "2.0.8", date: "2026-11-16", notes: [
                "Mac 起播闪退：把起播路径里所有可能抛 ObjC 异常的调用都包进了异常护栏（AVURLAsset / AVPlayerItem / replaceCurrentItem / player.play / 系统媒体信息 / 封面）。以前这些异常一旦抛出就是「Terminating app due to uncaught exception」，进程当场没了，连报错都看不到；现在会接住，把异常名、原因、16 行调用栈写进运行日志，然后降级继续。",
                "Mac 上不再传私有 header 键（`AVURLAssetHTTPHeaderFieldsKey`）。这是个未公开接口：iOS 侧认，macOS 侧的 AVFoundation 有版本会抛 unrecognized option，而且这个异常可能发生在 AVFoundation 自己的线程上，护栏也接不住 —— 属于「必崩」的一类。Mac 改成裸 URL 建 asset，代价是少数要看 User-Agent 的源可能 403（表现为播放失败，可换源），但 App 不会退出。iOS 仍保留原实现。",
                "启动日志多记一行兼容开关状态（媒体中心 / 自动打开播放页）：配合崩溃自愈，一眼能看出上一版是不是已经降级过、以及还崩在哪。",
            ]),
            ChangelogEntry(version: "2.0.7", date: "2026-11-16", notes: [
                "Mac 起播闪退：找到了一个能直接杀进程的写法。2.0.6 给菜单栏补播放状态时用了 `MPNowPlayingInfoCenter.playbackState`，这个属性是 macOS 的，Catalyst 运行时不一定实现了它的 setter——直接调用就是「无法识别的消息」，Swift 的 `try?` 拦不住，进程当场退出，表现正是「歌一开始放就没了」。现在调用前先问运行时有没有这个方法，没有就跳过；播放进度仍由 `playbackRate` 提供，菜单栏照常显示。",
                "所有 MediaPlayer 的写操作都收进了一个平台文件（Sources/Platform/Mac/NowPlayingBridge.swift），每次写都留痕迹：日志里能区分是「写元数据」崩、「写播放状态」崩，还是根本没走到。数值也做了有限性检查，NaN / 无穷大不会再被塞进系统媒体信息。",
                "加了崩溃自愈：启动时记一个「会话进行中」标记，正常退出才清掉。下次启动如果标记还在，说明上次是闪退，App 会自动关掉「正在播放」集成和「起播后自动打开播放页」——先保证能用，再靠日志定位。不会悄悄改掉你的设置：高级诊断里能看到上次异常退出的时间，两个开关随时可以打回去。",
                "高级诊断新增「Mac 兼容」分组：「菜单栏正在播放」和「起播后自动打开播放页」可以单独关。以后遇到类似问题不用等新版，你自己就能把它隔离开来。",
                "新增音量键双击切歌：音量+ 双击下一首，音量- 双击上一首。iOS 没有硬件按键接口，只能盯音量变化（0.45 秒内同方向两次算双击），所以有两个前提：正在播放时才生效、音量已经顶格或到底时按了没反应。音量会被悄悄拨回原处，听感上只是闪一下。设置 → 播放 里可关。",
                "工程上把 Mac 专用代码独立到 Sources/Platform/Mac/，iOS 与 Mac 仍是同一套源码、一次提交；出包分成 ios / mac 两个目录，不再混在一起。",
            ]),
            ChangelogEntry(version: "2.0.6", date: "2026-11-16", notes: [
                "Mac 起播闪退再查一层：本地缓存命中这条路径原来是「点一下 → 同步跑完整个起播」，中间会改 recent / isLoading 这些 @Published，等于在 SwiftUI 更新视图的过程中改状态，Catalyst 上会直接崩。网络路径因为多了一次 async 跳转恰好躲过去，所以只有「第二次播同一首」更容易触发。现在统一延后一拍再起播。",
                "新增运行日志：每次播放记下「解析 → 建 item → play → 写 Now Playing」走到哪一步，崩溃（ObjC 异常或信号）会把异常名、原因、调用栈写进 Application Support/Melo/trace.log。设置 → 高级诊断 里能看到路径、最近几十行，并一键复制。如果还闪退，把这段发我就够定位了——不用你去翻系统 .ipa 报告。",
                "修 Mac 上「现在就听 / 搜索 / 排行榜 / 资料库」这几个标签的文字看不见（只有点击后才显示）：只设 tintColor 在 Catalyst 不生效，标签用的是系统默认文字色，碰上同色底就整排隐形。现在把三种布局的正常态/选中态文字与图标颜色都显式写死，底色也改成不透明。",
                "Mac 支持系统「正在播放」：菜单栏 / 控制中心会显示歌名与歌手，可上一首 / 播放暂停 / 下一首（媒体键 F7/F8/F9 直接可用）。播放状态也同步给系统，不会出现「明明在放却显示暂停」。",
                "播放页里可以直接用键盘：空格 播放/暂停、← → 上一首/下一首（⌘← / ⌘→ 同样有效，避免被输入法吞掉）。只在播放页生效，不会抢搜索框的空格。",
            ]),
            ChangelogEntry(version: "2.0.5", date: "2026-11-16", notes: [
                "修 Mac 版「一按播放就闪退」：起播代码里还有一处没做平台判断的 AVAudioSession 调用（`setActive(true)`），Catalyst 上没有这个会话，走到那一行就是硬崩。会话配置、打断通知、路由变化这三处早就加了 `#if !targetEnvironment(macCatalyst)`，唯独起播这一处漏了。",
                "修「艺人库里明明有，却加不进去」：手打名字过去只做**严格同名**比对，而库里常是带别名的官方名（输入「邓紫棋」，网易云登记的是「G.E.M.邓紫棋」），于是被判「库里没有」。现在分两档——先严格匹配，再接受「互相包含」且合规的结果，并且**存库里的官方名**，之后艺人页按官方名解析不会失效。",
                "同一处还有个更隐蔽的问题：网络超时也被当成「没有这个艺人」。现在区分「查到了但没有」和「请求失败」——网络不通时先按你输入的名字加进去，并提示联网后会再校验。",
                "排行榜里的 YouTube 榜单抓失败时不再整块消失，会显示「YouTube 榜单 · 暂时不可用」和具体原因。国内网络没开代理时 youtubei 基本必挂，这很常见，不说明的话看着像功能没做。",
            ]),
            ChangelogEntry(version: "2.0.4", date: "2026-11-16", notes: [
                "修 Mac 版「检查更新」下错包：以前更新源只认 `.ipa` 附件，Mac 上点「下载」拿到的是 iOS 的 IPA，双击装不上。现在按平台挑——Mac Catalyst 取 `Melo-Mac-vX.zip`，iOS 取 `Melo-vX.Bn.ipa`；两者都缺就退回打开发布页，不再给错的文件。",
                "下载后的文件名用链接里的真实名字（`Melo-Mac-v2.0.4.zip` / `Melo-v2.0.4.Bn.ipa`），分享面板里一眼能看出下到的是哪个包，不会再出现「Melo-update.ipa」这种看不出平台的临时名。",
                "安卓端本版无功能改动，仅版本号对齐 2.0.4（两端共用同一个 Release 作为更新源，必须同时发版，否则一端会提示有更新却下不到对应安装包）。",
            ]),
            ChangelogEntry(version: "2.0.3", date: "2026-11-15", notes: [
                "艺人名继续收紧：「周杰伦电台」「孙-」这类不再出现。名字结尾是「电台 / 广播 / 频道 / 微博 / 评书 / 粉丝团 / 后援会」等频道词的判为派生账号（只在结尾命中才算，不会误杀「电台司令」这种合法乐队名）；两端符号抹干净后不足两个字的判为截断残渣。艺人白名单缓存升级到 v2，旧版误判成「是艺人」的记录全部作废重查。",
                "新增「喜欢艺人」的添加方式（以前只能长按移除，根本没有入口）：首页喜欢艺人行尾多了 ＋ 卡片，可以手打艺人名，也可以直接从推荐宫格里点——两者都会先过网易云艺人库校验，查不到会明确告诉你「艺人库里没有这位艺人」，不会点了没反应。",
                "艺人详情页加了「喜欢」按钮：点一下加进喜欢艺人，已喜欢显示「已喜欢」，再点取消。从搜索结果误点到派生账号时加不进去，避免脏名被永久塞进首页。",
                "存量喜欢艺人启动时统一清洗（拆合唱、去截断残渣、挡派生账号、去重）并写回，旧版存下的脏名不会复活。",
                "检查更新仍是 App 内下载：下载完弹系统分享面板，交给 TrollStore / 「文件」安装。iOS 不允许未签名 IPA 静默安装，这一步没法再省。Mac 版同步更新到 2.0.3。",
            ]),
            ChangelogEntry(version: "2.0.2", date: "2026-11-15", notes: [
                "艺人改用「白名单」：只有网易云艺人库里**精确存在**的艺人才会出现在艺人区。像「周杰伦微博台」「宋雨琦（雨琦）」这类名字里带真艺人、其实是派生账号的，一律不显示——搜不到就搜不到，不给假艺人。已存下的这类脏名会在后台校验后自动移除。",
                "「严格匹配」开关删掉了，恒定开启：歌名 + 艺人 + 专辑 + 时长（±5 秒）全对上才允许跨源兜底，避免配到同名但不是这首的歌。",
                "设置：存储分组里关于「缓存会一直保留」的说明文字已删除；「版本」与「检查更新」合并成一行——左边版本号点 7 次仍进彩蛋页，只有右边红字「检查更新」才检查更新。",
                "设置：作者挪到「关于」下面；新增免责声明；「数据来源」和「高级诊断」从关于区移进彩蛋页（点版本号进的那一页），关于区不再被技术项挤满。",
                "检查更新支持 App 内下载：不再跳浏览器，直接在应用内下载 IPA，下载完弹系统分享面板交给 TrollStore 安装（iOS 不允许未签名 IPA 静默安装，这是系统限制）。",
            ]),
            ChangelogEntry(version: "2.0.1", date: "2026-11-15", notes: [
                "艺人乱名彻底修掉：源里带的是已转义文本（界面直接显示「孙楠\\u0026那英」），现在统一还原成「&」；合唱串「孙楠&那英」按主艺人拆开，宫格里不再出现把两个人当一个的情况；旧版已经存下的脏名会在启动时自动清洗并写回，不会复活。",
                "艺人页不再张冠李戴：以前名字对不上就退回取搜索结果第一条，于是「单田芳评书」打开是「一拉帮」。现在只认同名或高度接近的结果，对不上就只展示搜到的歌，不打开别人的页面。",
                "修好「数据来源」页的登录：点登录没反应、网页调不起来，根因是 iOS 15 上前一个弹窗未收起就弹第二个会被丢弃；现在点登录直接打开平台官方登录页，「粘贴 Cookie」收进同一个页面里当备用入口。",
                "登录入口统一到【数据来源】：网易云、QQ 音乐标「登录」（不登录基本只有 128k），酷我、酷狗标「登录（可选）」（不登录也有 320k，登录可解无损与 VIP 曲目），歌曲宝标「去验证」。设置里的「账号」页已撤掉——它和数据来源管的是同一份 Cookie，两个入口只会让人误以为有两种账号。",
            ]),
            ChangelogEntry(version: "2.0.0", date: "2026-11-15", notes: [
                "新增【个人账号】（多账号）：设置 → 账号 → 添加网易云账号，网页登录后自动记住昵称。可以存多个账号随时切换，Cookie 只存在本机 App 沙盒、不上传任何服务器——别人用你设备时登录他自己的账号即可，互不影响。激活中的账号会提升网易云的音质档位与歌单可见范围。",
                "新增【检查更新】：设置 → 关于 → 检查更新，发现新版本会显示更新说明并可直达下载（TrollStore 覆盖安装即可）。",
                "艺人模块乱名清理：翻唱者带出的整串名字（「xxx 原唱 周杰伦」）、DJ 版、网络歌手、群星、纯数字等不再进入搜索艺人区，之前攒下的乱名会自动清掉。",
                "首页固定框架直出（上一版 1.17.8）：四个分区 + 默认真实内容 + 长按移除；周杰伦《太阳之子》按强制规则走歌曲宝，兼当歌曲宝健康探针。",
                "新增 Mac 版（Catalyst）：同一套代码编译成 macOS App（Intel 与 Apple Silicon 通用），首次打开右键→打开。",
            ]),
            ChangelogEntry(version: "1.17.8", date: "2026-11-14", notes: [
                "首页固定框架直出：【收藏歌单+专辑】【最近播放】【收藏歌曲】【喜欢艺人】（新增）四个分区不再等网络刷新，首次启动就显示完整框架，并默认带三首真实歌曲（太阳之子 / 青花 / 黄昏）和四位喜欢艺人（周杰伦 / 周传雄 / 林俊杰 / 张学友）——种子就是普通收藏，长按即可移除。",
                "长按移除：首页「我的收藏」卡片长按即可取消收藏；喜欢艺人长按头像即可移除；最近播放卡片长按可单条移除。",
                "「清空最近播放」从设置页挪到「现在就听 → 最近播放」标题右侧，红字【清空】，点了弹确认框。",
                "设置页精简：去掉「音质」项，「外观」排到第一位并删除下面的说明文字。",
                "滑动卡顿修复：封面图按显示尺寸解码（ImageIO 缩略图 + 立即预解码）。以前封面原图动辄 2000px+，滑到哪里就在主线程解哪张原图，一解几十毫秒，这就是带封面列表滑动发卡的根因。",
            ]),
            ChangelogEntry(version: "1.17.7", date: "2026-11-14", notes: [
                "搜索结果大改：第一行【艺人】、第二【专辑】、第三【歌曲】。歌曲区里先排原唱者的版本，其次才排其他艺人的翻唱 / 合唱版本。",
                "周杰伦的歌统一优先走【歌曲宝】：国内源对这批歌基本只给 VIP 死链或 KTV / 翻唱，歌曲宝按「歌名 + 艺人」实搜比对，对上就是原唱。不硬锁死——歌曲宝被风控或没有时自动回退。",
                "歌曲宝的人机验证放进 Melo 界面里处理：被 Cloudflare 风控时，播放页出现「完成验证 · 点此在 App 内完成」，点开内嵌 WebView 过验证即可恢复。",
                "修好「备注写网易云、实际走歌曲宝」：列表角标显示真正出声的那条音源。",
                "修好「原唱标签误标」：现在带上上下文艺人校验，标题干净但其实是别人翻唱的版本不再错打【原唱】。",
                "修好「搜索出现两个艺人、其中一个不正常」：只保留与查询词真正能对应的艺人。",
                "修好「歌曲里点艺人名没反应」：点艺人名会先关播放浮层再进艺人页；搜索结果里歌曲行的艺人名也已可点。",
            ]),
            ChangelogEntry(version: "1.17.6", date: "2026-11-13", notes: [
                "修好「专辑打开是空的、点重试偶尔出来、返回再进又空」：网易云对没有 Cookie 的匿名请求会概率性返回 code=-462（限流、曲目为空）。现在自动带上稳定的匿名设备标识（不是登录，会员 Cookie 仍优先），专辑详情也会缓存并自动重试一次。",
                "修好「从艺人页点歌放错版本、但搜索页搜同一首是对的」：艺人页歌曲列表去掉了两路「把艺人名当关键词去搜」的结果（会混进同名翻唱 / 串烧，且没有可信平台 id，播放时只能按歌名猜版本），只保留带精确 id 的权威来源。",
            ]),
            ChangelogEntry(version: "1.17.5", date: "2026-11-13", notes: [
                "搜索页「艺人」栏目的圆圈里改成显示真实艺人头像（异步取，取不到才退回首字色块），和安卓端口径一致。布局仍是圆形横排、名字在下、独立放在「分类浏览」上面。",
                "点进艺人后的详情页保持最新版设计不变：圆形大头像、专辑 / 歌曲统计、专辑横排、歌曲列表都没动。",
            ]),
            ChangelogEntry(version: "1.17.4", date: "2026-11-13", notes: [
                "周杰伦这类 VIP 曲目改成「歌曲宝优先」：网易云 / QQ 上的 VIP 歌，国内源要么给不出可播链接、要么给个 KTV / 串烧 / 翻唱。歌曲宝是按歌名 + 艺人在酷我曲库里实搜再比对的，对上就是原唱，所以这类歌先问它，不行再回国内源。",
                "加了繁简归一（只用于比对）：YouTube Music 返回的是「周傑倫」，本地是「周杰伦」，不做转换严格匹配会把同一首歌判成两个人、整批被挡掉。",
                "「播放源」面板里的可播放版本默认只露 4 条：这些是「同名不同版本」的次要信息，铺满一屏会把下面的音源列表顶出屏幕——真正要点的「换音源」反而看不见。标题右侧显示总条数，多出来的点「显示全部」展开。",
                "YouTube 取流说明：安卓端修掉了一个真 bug——搜索接口换了返回结构、解析恒为空，已改用 YouTube Music 搜索接口；取流身份收敛为 IOS（其余身份一律要求人机校验）。iOS 端本来就是这套结构，本次只做对齐。",
            ]),
            ChangelogEntry(version: "1.17.3", date: "2026-11-13", notes: [
                "播放页进度条支持「点一下就跳」：以前只有在进度条上「按住拖」才生效，单击完全没反应。根因是播放页外层挂了「下滑关闭」的手势，普通 .gesture 会被它先吃掉事件。现在给进度条更高优先级，点哪儿就跳到哪儿并继续播，拖动照旧实时预览；纵向 30pt 内都算点到，不用瞄准那根 4pt 的细线。",
                "缓存按钮回到播放页：就在收藏右边，19pt 小图标——没缓存是空心箭头、缓存中转圈、已缓存变实心并转成强调色。只保留这一个入口，播放源面板里那条「存到本机 / 下载」去掉了（重复）。",
                "缓存反馈只在必要时出现：「正在缓存…」「缓存失败…」在歌名下面显示一行，3.5 秒后自动消失；成功不写文字，图标变红就够了。",
            ]),
            ChangelogEntry(version: "1.17.2", date: "2026-11-13", notes: [
                "缓存/下载入口从播放页挪到「播放源」面板最上面一行：播放页恢复干净（标题旁只剩收藏，底部只剩历史 / 音源 / 收起）。面板里会写清楚状态——已缓存到本地 / 正在下载到本机… / 失败原因，未缓存时右侧显示「下载」。",
                "修正「原唱」标误判：标题里自己写着「原唱 某某」的其实是别人的翻录版（搜「晴天」第一条「晴天 (原唱 周杰伦) / RyaVocal」会被错误打上原唱标）。现在这类标题，以及 piano / ver. / 弦乐版 / 翻自 / 改编 等标记一律不打原唱标。",
                "下载大文件不再被超时打断：缓存下载单独设置超时（连接 15 秒、读写 60 秒，不设总时长），并校验「实际字节数 == 服务器给的长度」，没下完不算缓存成功。",
            ]),
            ChangelogEntry(version: "1.17.1", date: "2026-11-13", notes: [
                "播放页加了看得见的「缓存」按钮：标题右侧一个带文字的胶囊（缓存 / 缓存中 / 已缓存），底部那一排也加了一个下载图标（历史 / 缓存 / 音源 / 收起）。原来只有一个跟收藏挤在一起的小图标，很难发现。",
                "点缓存会有反馈：正在下时标题下面显示「正在缓存…」，下完变「已缓存到本地」；失败、或自动缓存已在设置里关闭，也会明确写出来，不再点了没反应。当前这首还没解析出直链时，点缓存会先解析一条再下，不用先播一遍。",
                "修复「各平台明明都有这首歌，却提示没有源」：严格匹配的时长容差从 ±5 秒放宽到 ±25 秒。根因是酷我登记的时长系统性偏短（《稻香》网易云 223 秒、酷我 203 秒），唯一能播的那条被判成「不同版本」直接扔掉。真正的 Live / 加长版通常差 40 秒以上，仍然挡得住。",
                "艺人页「歌曲」不再截断 50 首：改用「艺人全部歌曲」接口（每页 100 首、并发翻页），有多少列多少。",
                "靠兜底播出来的歌现在也会自动缓存：以前只有「曲目自带平台 id 换直链」那条路才落盘，严格匹配通过、按歌名找到的歌一首都没存下来。",
                "兜底命中的音源现在会正确显示在「播放源」里（以前快路径不记来源，面板上看不出到底用的哪个源）。",
                "兜底音源「歌曲宝」加固：三重搜索（移动 UA → 桌面 UA → 只按歌名）、候选从 3 条放宽到 6 条、带 Origin / Sec-Fetch 取流；标题里带片段 / 伴奏 / 翻唱 / DJ 的一律不取；一旦站点要求「人机验证」立即收手，不反复重试免得被限得更久。",
            ]),
            ChangelogEntry(version: "1.17.0", date: "2026-11-13", notes: [
                "艺人页改版：专辑、简介不再空白。专辑改成按网易云艺人 id 直取本人全部专辑 —— 原来用「专辑关键词搜索」，搜「周杰伦」回来的是 Jay / 周杰伦♚ 这类同名野生账号和单曲拼的假专辑，真正的《范特西》《七里香》一张都没有。",
                "艺人页歌曲改成三路合并：本人专辑里的曲目 + 热门榜里本人主唱 + 多源搜索兜底；本人主唱排前面，和别人的合唱 / 助阵放后面，Live、对唱合辑、原声带里的一律剔掉。",
                "「简介」从页面最底部挪到头像正下方，折叠 4 行，点展开看完整生平；头像是下面新增统计「艺人 · N 张专辑 · N 首歌」。",
                "专辑和歌曲都支持「显示全部 / 收起」；去掉了「播放全部」和「代表作」两块。",
                "艺人名匹配改成按分隔符拆 token 后整段相等：查「周杰」不会再点进「周杰伦」的页面；单字「李」仍能搜到李健 / 李荣浩。",
                "搜索结果里的艺人区只列与查询词真正相关的艺人，翻唱者、合唱另一方的名字不再混进来；搜过的艺人都记进艺人库，上限从 12 提到 60。",
                "严格匹配默认开启：歌名 + 艺人 + 时长（±5 秒）全对上才跨源兜底。以前默认关着，等于这个功能一直没生效。",
                "专辑曲目不再被「只能用自带 id」一刀切挡住兜底：可以按歌名回落，但强制严格匹配，所以「专辑里放不了、外面搜同一首却能放」的问题解决了。",
                "所有歌曲列表默认显示音源角标（酷狗 / 酷我 / 网易云 / Hi·FLAC …），标题里没有翻唱 / DJ / Live / 伴奏标记的曲目加实心「原唱」标。",
                "酷我取流加了广告过滤：匿名时会员歌会返回「免费听歌」短音频（~170KB），现在按文件大小识别并丢弃，换其它源。",
                "新增兜底音源「歌曲宝」：所有内置源都拿不到直链时，走它的网页取流（搜索 → 详情页取 play_id → 换直链），实测回到的是酷我 CDN 的真歌（128k、约 3.5MB）。默认开启，可在数据来源里关掉。",
                "酷我歌单链接可以导入了（nplserver 接口，匿名可用）；播放页点艺名直接进艺人页。",
                "分类浏览新增【古琴】【BPM】两格，走歌单关键词搜索；「按风格浏览」正式改名为「分类浏览」。"
            ]),
            ChangelogEntry(version: "1.16.12", date: "2026-11-12", notes: [
                L("Playback failures now show a single-line notice instead of a tall card, so the play and list buttons stay in place."),
                L("Removed the Retry and Switch Source prompts and the divider from the failure notice."),
                L("Playable versions moved into the Playback Source sheet, listed above Quality.")
            ]),
            ChangelogEntry(version: "1.16.11", date: "2026-11-12", notes: [
                L("Search now shows Hi·FLAC results first, with a source badge on every song."),
                L("A new Artists section with circular cards appears both on the search page and in search results, like Apple Music."),
                L("Artists you search for are saved automatically."),
                L("Tapping an artist opens a page with representative works, albums, top songs and a biography."),
                L("Album track lists are now complete: songs without a playable version stay in the list, greyed out, and are never replaced by a cover or live take.")
            ]),
            ChangelogEntry(version: "1.16.10", date: "2026-11-12", notes: [
                L("Hi·FLAC now checks title, artist and duration before accepting a match, so covers, live takes and DJ edits are no longer played as the original."),
                L("Hi·FLAC searches by song title only: adding the artist made the site return no results at all."),
                L("A stream found by name search is no longer written to the local audio cache."),
                L("Cached audio now records its source and quality. Turning a source off, switching sources or changing quality invalidates that file instead of replaying it."),
                L("Wrong cached files left by older versions are removed automatically on upgrade."),
                L("Playback errors now name the sources you turned off.")
            ]),
            ChangelogEntry(version: "1.16.9", date: "2026-11-12", notes: [
                L("Picking a source in the player now really switches the source: the previous stream is no longer reused from cache."),
                L("Turning a source off in Data Sources now takes effect immediately; picking a disabled source reports it instead of silently playing the old one."),
                L("Backup restore now works, and a backup exported on Android can be restored on iPhone (and the other way round)."),
                L("Importing a playlist now runs in the background with a progress bar, and long playlists load much faster."),
                L("Hi·FLAC is now tried first when resolving a song; other sources are used only when it has no match.")
            ]),
            ChangelogEntry(version: "1.16.7", date: "2026-11-12", notes: [
                L("Hi·FLAC added as a built-in source: it can serve 320 kbps and real FLAC lossless."),
                L("The source sheet no longer pushes its last rows off the screen."),
                L("Local files can now be played through an online source instead of the file on the device."),
                L("QQ Music sign-in opens the mobile login page instead of the desktop home page.")
            ]),
            ChangelogEntry(version: "1.16.4", date: "2026-11-11", notes: [
                L("Cached audio now lives in Local Music: every cached song can be browsed and deleted there."),
                L("Cached files are named title – artist_4min29s_ so the duration is readable at a glance."),
                L("Cache survives app restarts and is only removed when you clear it; when the limit is hit, the songs you have not played for the longest time go first."),
                L("The decorative quote icon at the bottom-left of the player is now Play History."),
                L("Settings gained strict matching: title, artist and duration (±5 s) must all agree, otherwise the song reports no source and offers to switch sources."),
                L("Data Sources can be toggled, signed in with a Cookie, or extended with your own resolve endpoint."),
                L("Connection diagnostics moved to About → Advanced Diagnostics.")
            ]),
            ChangelogEntry(version: "1.16.3", date: "2026-11-10", notes: [
                L("Fixed YouTube playback: the blocked ANDROID_VR client identity was replaced with IOS and ANDROID."),
                L("Playback now sends the User-Agent matching the identity that resolved the stream, so audio CDN links no longer return 403."),
                L("The app remembers which YouTube identity works and switches automatically if it stops working.")
            ]),
            ChangelogEntry(version: "1.16.2", date: "2026-11-10", notes: [
                L("Kuwo Music added as a third playback source; a failed link now falls back across Kugou, NetEase and Kuwo."),
                L("NetEase gained a second direct-link API, so fewer songs fall through to a name search."),
                L("Chart lists are cached on disk for 6 hours. Reopening Charts no longer refetches them."),
                L("Kugou chart covers now load (the {size} cover template is resolved)."),
                L("Settings → About lists every data source and what it provides."),
                L("Tap the version number seven times to open this page.")
            ]),
            ChangelogEntry(version: "1.16.1", date: "2026-11-10", notes: [
                L("Kugou charts load in about a second (switched to mobilecdn)."),
                L("Search returns playlists and albums without waiting for YouTube."),
                L("Playback keeps the previous song only when it should.")
            ]),
            ChangelogEntry(version: "1.16.0", date: "2026-11-09", notes: [
                L("Domestic-first search: results in under a second, YouTube folded behind a button."),
                L("Startup no longer waits for an extra probe; three tracks are prefetched ahead."),
                L("Genres in the search empty state play domestic links directly.")
            ]),
            ChangelogEntry(version: "1.14.0", date: "2026-11-09", notes: [
                L("Favorites no longer collapse into a single card."),
                L("Library has a Local Music section; duplicate favorites and history were removed."),
                L("Backup and restore to Files, including iCloud Drive.")
            ])
        ]
    }
}

struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(Changelog.entries) { entry in
                    Section {
                        ForEach(entry.notes, id: \.self) { note in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 5))
                                    .foregroundColor(Theme.accent)
                                    .padding(.top, 6)
                                Text(note)
                                    .font(.system(size: 13))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } header: {
                        HStack {
                            Text("v" + entry.version)
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text(entry.date)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.secondaryLabel)
                        }
                    }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(L("What's New"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

/// 设置 → 关于 → 数据来源：把每个音源负责什么说清楚
struct DataSourcesView: View {
    private struct Row: Identifiable {
        let id = UUID()
        let name: String
        let role: String
        let detail: String
    }

    private var rows: [Row] {
        [
            Row(name: L("Kugou Music"), role: L("Charts · search · direct links"),
                detail: L("Highest hit rate. Chart lists come from mobilecdn.")),
            Row(name: L("NetEase Cloud Music"), role: L("Search · playlists · albums · lyrics"),
                detail: L("Two direct-link APIs. VIP tracks usually fail and fall back.")),
            Row(name: L("Kuwo Music"), role: L("Search · direct links"),
                detail: L("Third source, used when Kugou or NetEase has no playable link. No playlist API.")),
            Row(name: L("QQ Music"), role: L("Playlist import only"),
                detail: L("Streaming needs a logged-in key, so these tracks are matched by name.")),
            Row(name: L("YouTube Music"), role: L("Metadata · catalog"),
                detail: L("Only used when reachable; the app never blocks on it.")),
            Row(name: L("Local Files"), role: L("On-device playback"),
                detail: L("Imported audio in Local Music."))
        ]
    }

    var body: some View {
        List {
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.name)
                            .font(.system(size: 15, weight: .semibold))
                        Text(row.role)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.accent)
                        Text(row.detail)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 3)
                }
            } header: {
                Text(L("Data Sources"))
            } footer: {
                Text(L("Playback always prefers a direct domestic link. YouTube is never on the critical path."))
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("Data Sources"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
