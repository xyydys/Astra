import SwiftUI

// MARK: - 数据

/// 一张实机截图（图片在 Assets.xcassets 里，头像、昵称、文件名和聊天内容都已遮挡）
struct PromoShot: Hashable {
    /// 切换条上的名字
    let title: String
    let asset: String
    /// 读屏用的描述
    let detail: String

    /// 截图的宽高比（1186 × 2576）
    static let aspect: CGFloat = 1186.0 / 2576.0
}

/// 一个插件的介绍
struct PromoPlugin: Identifiable {
    let id: String
    let name: String
    /// 卡片上的一句话简介
    let tagline: String
    let shots: [PromoShot]
    /// 列表卡片上露出的两张截图：前面一张、后面一张
    let coverFront: String
    let coverBack: String
    /// 宣传视频（Telegram 帖子；网页端放不了大文件，点了直接跳过去看）
    let video: URL?
}

enum PromoCatalog {
    static let plugins: [PromoPlugin] = [
        PromoPlugin(
            id: "wechat-liquid-glass",
            name: "微信液态玻璃",
            tagline: "低系统插件，高精度全动效模仿",
            shots: [
                PromoShot(title: "聊天", asset: "PromoWeChatGlass-chat", detail: "聊天页截图：标题栏、气泡和输入栏都是玻璃"),
                PromoShot(title: "首页", asset: "PromoWeChatGlass-home", detail: "首页截图：聊天分组、悬浮底栏和独立的搜索按钮"),
                PromoShot(title: "样式", asset: "PromoWeChatGlass-styles", detail: "插件设置里的样式页截图：每个部件一张预览卡片"),
            ],
            coverFront: "PromoWeChatGlass-chat",
            coverBack: "PromoWeChatGlass-styles",
            video: URL(string: "https://t.me/xyyds735286/27")
        ),
    ]
}

private enum PromoPalette {
    static let blue = Color(red: 0.051, green: 0.247, blue: 0.769)
    static let teal = Color(red: 0.090, green: 0.667, blue: 0.663)
    static let tealEdge = Color(red: 0.788, green: 1.000, blue: 0.941)
    static let sky = Color(red: 0.365, green: 0.722, blue: 0.984)
    static let navy = Color(red: 0.024, green: 0.125, blue: 0.431)
    static let bezel = Color(red: 0.039, green: 0.051, blue: 0.094)
    static let ground = Color(red: 0.043, green: 0.047, blue: 0.059)
    static let panel = Color(red: 0.110, green: 0.118, blue: 0.137)
}

// MARK: - 列表页

/// 「更多插件」：每个作品一张大卡片，点进去看截图和视频
struct PromoListView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("Astra 免费、不放广告。觉得好用，可以看看作者做的其他插件。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)

                ForEach(PromoCatalog.plugins) { plugin in
                    NavigationLink(destination: PromoDetailView(plugin: plugin)) {
                        PromoCard(plugin: plugin)
                    }
                    .buttonStyle(PromoPressStyle())
                }

                Text("下一个作品做好后，会放在这里。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("更多插件")
    }
}

/// 插件卡片：壁纸色的底上斜放两张截图，底部是名字、简介和「查看」
struct PromoCard: View {
    let plugin: PromoPlugin

    /// 按 358 × 452 的设计稿排，其他宽度等比缩放
    private static let design = CGSize(width: 358, height: 452)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        return Color.clear
            .aspectRatio(Self.design.width / Self.design.height, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    artwork(scale: geometry.size.width / Self.design.width)
                }
            }
            .overlay(alignment: .bottom) { footer }
            .clipShape(shape)
            .contentShape(shape)
            .shadow(color: PromoPalette.navy.opacity(0.22), radius: 17, y: 12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(plugin.name)，\(plugin.tagline)")
            .accessibilityHint("查看详情")
            .accessibilityAddTraits(.isButton)
    }

    private func artwork(scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            PromoPetals()
            phone(plugin.coverBack, width: 180, corner: 28, scale: scale)
                .rotationEffect(.degrees(7))
                .offset(x: 206 * scale, y: 62 * scale)
            phone(plugin.coverFront, width: 204, corner: 32, scale: scale)
                .rotationEffect(.degrees(-5))
                .offset(x: 34 * scale, y: 30 * scale)
        }
    }

    private func phone(_ asset: String, width: CGFloat, corner: CGFloat, scale: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner * scale, style: .continuous)
        return Image(asset)
            .resizable()
            .frame(width: width * scale, height: width * scale / PromoShot.aspect)
            .clipShape(shape)
            .overlay(shape.strokeBorder(PromoPalette.bezel, lineWidth: 4 * scale))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(plugin.name)
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                Text(plugin.tagline)
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.82))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text("查看")
                .font(.subheadline.weight(.bold))
                .foregroundColor(PromoPalette.navy)
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(Color.white, in: Capsule())
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(PromoPalette.navy)
    }
}

/// 卡片底图：蓝底上两片花瓣，颜色取自截图里的壁纸
private struct PromoPetals: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(PromoPalette.blue))
            context.scaleBy(x: size.width / 358, y: size.height / 452)

            var edge = Path()
            edge.move(to: CGPoint(x: -10, y: 96))
            edge.addCurve(to: CGPoint(x: 288, y: 372), control1: CGPoint(x: 150, y: 104), control2: CGPoint(x: 262, y: 216))
            var left = edge
            left.addLine(to: CGPoint(x: 300, y: 470))
            left.addLine(to: CGPoint(x: -10, y: 470))
            left.closeSubpath()
            context.fill(left, with: .color(PromoPalette.teal))
            context.stroke(edge, with: .color(PromoPalette.tealEdge), lineWidth: 1.5)

            var right = Path()
            right.move(to: CGPoint(x: 368, y: 210))
            right.addCurve(to: CGPoint(x: 296, y: 470), control1: CGPoint(x: 314, y: 250), control2: CGPoint(x: 284, y: 340))
            right.addLine(to: CGPoint(x: 368, y: 470))
            right.closeSubpath()
            context.fill(right, with: .color(PromoPalette.sky))
        }
    }
}

/// 按下时轻微缩小的卡片按钮
struct PromoPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - 详情页

/// 插件详情：深色展台上放一张大截图，底下切换页面，右上角看视频。点截图可以全屏放大
struct PromoDetailView: View {
    let plugin: PromoPlugin

    @State private var page = 0
    @State private var viewer: ViewerTarget?
    @Namespace private var switcherSpace
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct ViewerTarget: Identifiable {
        let index: Int
        var id: Int { index }
    }

    var body: some View {
        VStack(spacing: 14) {
            stage
            switcher
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PromoPalette.ground.ignoresSafeArea())
        .navigationTitle(plugin.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(plugin.name)
                    .font(.headline)
                    .foregroundColor(.white)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if let video = plugin.video { videoButton(video) }
            }
        }
        .promoDarkNavigationBar()
        .tabBarHiddenCompat()
        .fullScreenCover(item: $viewer) { target in
            PromoGalleryViewer(shots: plugin.shots, start: target.index)
        }
    }

    private func videoButton(_ url: URL) -> some View {
        Button {
            Haptics.tap()
            openURL(url)
        } label: {
            HStack(spacing: 5) {
                AstraIcon("play.fill", pointSize: 13)
                Text("看视频")
            }
            .font(.subheadline.weight(.bold))
            .foregroundColor(.black)
        }
        .glassProminentButtonStyle()
        .tint(.white)
        .accessibilityLabel("看宣传视频")
        .accessibilityHint("在 Telegram 里打开")
    }

    private var stage: some View {
        Button {
            viewer = ViewerTarget(index: page)
        } label: {
            ZStack {
                ForEach(Array(plugin.shots.enumerated()), id: \.offset) { index, shot in
                    Image(shot.asset)
                        .resizable()
                        .aspectRatio(PromoShot.aspect, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .opacity(index == page ? 1 : 0)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PromoPalette.panel, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        }
        .buttonStyle(PromoPressStyle())
        .accessibilityLabel(plugin.shots[page].detail)
        .accessibilityHint("全屏查看，可以放大")
    }

    private var switcher: some View {
        HStack(spacing: 0) {
            ForEach(Array(plugin.shots.enumerated()), id: \.offset) { index, shot in
                let selected = index == page
                Button {
                    Haptics.tap()
                    withAnimation(reduceMotion ? nil : .snappyCompat) { page = index }
                } label: {
                    Text(shot.title)
                        .font(.callout.weight(.bold))
                        .foregroundColor(selected ? PromoPalette.ground : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.white)
                                    .matchedGeometryEffect(id: "promo.page", in: switcherSpace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(PromoPalette.panel, in: Capsule())
    }
}

private extension View {
    /// 深色页面上的导航栏：标题和状态栏用浅色字（iOS 15 没有这个接口，标题颜色在页面里单独设了）
    @ViewBuilder
    func promoDarkNavigationBar() -> some View {
        if #available(iOS 16, *) {
            toolbarColorScheme(.dark, for: .navigationBar)
        } else {
            self
        }
    }
}

// MARK: - 全屏看图

/// 全屏看截图：左右划切换，双指 / 双击放大，放大后可以拖动；往下划或点 × 关闭
struct PromoGalleryViewer: View {
    let shots: [PromoShot]
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss

    init(shots: [PromoShot], start: Int) {
        self.shots = shots
        _index = State(initialValue: start)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(shots.enumerated()), id: \.offset) { item, shot in
                    PromoZoomableImage(shot: shot) { dismiss() }
                        .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            HStack {
                Text("\(index + 1) / \(shots.count)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.15), in: Capsule())
                Spacer()
                Button {
                    dismiss()
                } label: {
                    AstraIcon("xmark", pointSize: 17)
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.15), in: Circle())
                }
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .statusBar(hidden: true)
    }
}

private struct PromoZoomableImage: View {
    let shot: PromoShot
    let onDismiss: () -> Void

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    private var zoomed: Bool { scale > 1.01 }

    var body: some View {
        GeometryReader { geometry in
            let fit = fitSize(in: geometry.size)
            Image(shot.asset)
                .resizable()
                .accessibilityLabel(shot.detail)
                .frame(width: fit.width, height: fit.height)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        if zoomed {
                            reset()
                        } else {
                            scale = 2.5
                            baseScale = 2.5
                        }
                    }
                }
                .simultaneousGesture(magnify)
                // 放大后拖动看细节（这时不翻页）；没放大时往下划关闭
                .gesture(pan, including: zoomed ? GestureMask.all : GestureMask.none)
                .simultaneousGesture(dismissDrag, including: zoomed ? GestureMask.none : GestureMask.all)
        }
    }

    /// 截图按原比例放进屏幕，上下留出按钮的位置
    private func fitSize(in size: CGSize) -> CGSize {
        let aspect = PromoShot.aspect
        var width = max(size.width - 32, 1)
        var height = width / aspect
        let maxHeight = max(size.height - 120, 1)
        if height > maxHeight {
            height = maxHeight
            width = height * aspect
        }
        return CGSize(width: width, height: height)
    }

    private var magnify: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(baseScale * value, 1), 4)
            }
            .onEnded { _ in
                if scale <= 1.01 {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { reset() }
                } else {
                    baseScale = scale
                }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: baseOffset.width + value.translation.width, height: baseOffset.height + value.translation.height)
            }
            .onEnded { _ in
                baseOffset = offset
            }
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                if value.translation.height > 120, abs(value.translation.width) < value.translation.height {
                    onDismiss()
                }
            }
    }

    private func reset() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
    }
}
