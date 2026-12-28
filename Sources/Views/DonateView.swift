import SwiftUI
import UIKit

/// 赞赏页面：美化展示微信赞赏码与支付宝收款码，支持保存到相册与快捷跳转支付 App
struct DonateView: View {
    enum Channel: String, CaseIterable, Identifiable {
        case wechat
        case alipay

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wechat: return "微信赞赏"
            case .alipay: return "支付宝"
            }
        }

        var badgeText: String {
            switch self {
            case .wechat: return "微信赞赏 · xyy"
            case .alipay: return "支付宝 · 尘 (**川)"
            }
        }

        var symbol: String {
            switch self {
            case .wechat: return "message.fill"
            case .alipay: return "qrcode"
            }
        }

        var assetName: String {
            switch self {
            case .wechat: return "DonateQR-WeChat"
            case .alipay: return "DonateQR-Alipay"
            }
        }

        var accent: Color {
            switch self {
            case .wechat: return Color(red: 0.03, green: 0.76, blue: 0.38)
            case .alipay: return Color(red: 0.09, green: 0.47, blue: 1.00)
            }
        }

        var uiAccent: UIColor {
            switch self {
            case .wechat: return UIColor(red: 0.03, green: 0.76, blue: 0.38, alpha: 1)
            case .alipay: return UIColor(red: 0.09, green: 0.47, blue: 1.00, alpha: 1)
            }
        }

        var scanHint: String {
            switch self {
            case .wechat: return "微信「扫一扫」识别 · 也可先保存到相册"
            case .alipay: return "支付宝「扫一扫」识别 · 或直接跳转支付宝"
            }
        }

        var directURL: URL? {
            switch self {
            case .wechat:
                return URL(string: "weixin://")
            case .alipay:
                return URL(string: "alipayqr://platformapi/startapp?saId=10000007&qrcode=https%3A%2F%2Fqr.alipay.com%2Ffkx11217sdhfqhw2qff2s37")
            }
        }
    }

    @State private var channel: Channel = .wechat
    @State private var toastMessage: String?
    @Namespace private var glassSpace

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                heroHeader
                channelSwitcher
                qrCard
                actionButtons
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 36)
        }
        .background(ambientBackground)
        .navigationTitle("赞赏作者")
        .navigationBarTitleDisplayMode(.inline)
        .toast($toastMessage)
    }

    // MARK: 背景：柔和的品牌色光晕，让液态玻璃有内容可以折射

    private var ambientBackground: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            Circle()
                .fill(channel.accent.opacity(0.28))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -120, y: -260)
            Circle()
                .fill(channel.accent.opacity(0.18))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: 140, y: 40)
            Circle()
                .fill(Color.orange.opacity(0.10))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: -100, y: 320)
        }
        .animation(.easeInOut(duration: 0.45), value: channel)
        .ignoresSafeArea()
    }

    // MARK: 顶部寄语

    private var heroHeader: some View {
        VStack(spacing: 12) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(channel.accent)
                .frame(width: 66, height: 66)
                .donateGlass(tint: channel.accent.opacity(0.18), in: Circle())
                .animation(.easeInOut(duration: 0.25), value: channel)

            VStack(spacing: 6) {
                Text("“蟹蟹✧٩(´ω`*)و✧有空就更”")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)

                Text("Astra 完全免费且开源。如果它陪你度过了不少时光，欢迎请作者喝杯咖啡。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
        .padding(.top, 6)
    }

    // MARK: 渠道切换：玻璃胶囊 + 跟随选中项流动的着色玻璃

    private var channelSwitcher: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Channel.allCases) { item in
                    let selected = channel == item
                    Button {
                        Haptics.tap()
                        withAnimation(.snappyCompat) { channel = item }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbol)
                            Text(item.title)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LinearGradient(colors: [item.accent.opacity(0.85), item.accent], startPoint: .top, endPoint: .bottom))
                                    .matchedGeometryEffect(id: "donate.channel", in: glassSpace)
                                    .shadow(color: item.accent.opacity(0.35), radius: 10, y: 4)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .donateGlass(interactive: true, in: Capsule())
        }
    }

    // MARK: 二维码玻璃卡片

    private var qrCard: some View {
        let cardShape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        return VStack(spacing: 18) {
            HStack(spacing: 7) {
                Circle()
                    .fill(channel.accent)
                    .frame(width: 8, height: 8)
                Text(channel.badgeText)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .donateGlass(tint: channel.accent.opacity(0.16), in: Capsule())

            // 二维码底板保持纯白，保证任何扫码器都能稳定识别
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.10), radius: 18, y: 8)
                if let uiImage = UIImage(named: channel.assetName) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(12)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 260)
            .id(channel)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))

            Label(channel.scanHint, systemImage: "qrcode.viewfinder")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .donateGlass(in: cardShape)
        .animation(.snappyCompat, value: channel)
    }

    // MARK: 操作按钮：主操作用强调色玻璃，次操作用透明玻璃

    private var actionButtons: some View {
        let primary: (title: String, icon: String, action: () -> Void) = channel == .alipay
            ? ("打开支付宝赞赏", "arrow.up.forward.app.fill", openChannelApp)
            : ("保存赞赏码到相册", "square.and.arrow.down.fill", saveQRToPhotos)
        let secondary: (title: String, icon: String, action: () -> Void) = channel == .alipay
            ? ("保存收款码到相册", "square.and.arrow.down", saveQRToPhotos)
            : ("打开微信扫一扫", "arrow.up.forward.app", openChannelApp)

        return GlassGroup(spacing: 12) {
            VStack(spacing: 12) {
                Button(action: primary.action) {
                    Label(primary.title, systemImage: primary.icon)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .glassProminentButtonStyle()
                .controlSize(.large)
                .tint(channel.accent)

                Button(action: secondary.action) {
                    Label(secondary.title, systemImage: secondary.icon)
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .glassButtonStyle()
                .controlSize(.large)
                .tint(.primary)
            }
        }
        .animation(.snappyCompat, value: channel)
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(channel.accent)
            Text("只有一台手机时：微信可先「保存赞赏码到相册」，再打开微信「扫一扫」从右上角相册选取；支付宝可直接点击上方按钮跳转。赞赏纯属自愿，非常感谢你的支持。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .donateGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: 动作

    private func openChannelApp() {
        Haptics.tap()
        let current = channel
        guard let url = current.directURL else { return }
        UIApplication.shared.open(url) { opened in
            guard !opened else { return }
            Task { @MainActor in
                toastMessage = current == .alipay ? "未安装支付宝，可先保存收款码到相册" : "未安装微信"
            }
        }
    }

    private func saveQRToPhotos() {
        guard let source = UIImage(named: channel.assetName) else { return }
        let card = Self.renderShareCard(qr: source, channel: channel)
        UIImageWriteToSavedPhotosAlbum(card, nil, nil, nil)
        Haptics.success()
        toastMessage = channel == .wechat
            ? "已保存到相册，打开微信扫一扫即可识别"
            : "已保存到相册，打开支付宝扫一扫即可识别"
    }

    /// 导出到相册的高清美化卡片图（二维码外围留足纯白静区，保证任意扫码器秒识别）
    private static func renderShareCard(qr: UIImage, channel: Channel) -> UIImage {
        let size = CGSize(width: 1080, height: 1320)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            // 柔和浅底色
            UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // 顶部品牌浅渐变光晕
            let colors = [channel.uiAccent.withAlphaComponent(0.14).cgColor, UIColor.clear.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: CGPoint(x: 540, y: 0), end: CGPoint(x: 540, y: 520), options: [])
            }

            // 白色主卡片
            let cardRect = CGRect(x: 84, y: 96, width: 912, height: 1128)
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 56)
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: UIColor.black.withAlphaComponent(0.08).cgColor)
            UIColor.white.setFill()
            cardPath.fill()
            cg.restoreGState()

            // 顶部胶囊徽章
            let badgeText = channel.badgeText as NSString
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .semibold),
                .foregroundColor: channel.uiAccent,
            ]
            let badgeSize = badgeText.size(withAttributes: badgeAttrs)
            let pillRect = CGRect(
                x: (size.width - badgeSize.width - 68) / 2,
                y: 160,
                width: badgeSize.width + 68,
                height: badgeSize.height + 28
            )
            channel.uiAccent.withAlphaComponent(0.12).setFill()
            UIBezierPath(roundedRect: pillRect, cornerRadius: pillRect.height / 2).fill()
            badgeText.draw(
                at: CGPoint(x: pillRect.minX + 34, y: pillRect.minY + 14),
                withAttributes: badgeAttrs
            )

            // 二维码主体（带充足纯白静区）
            let qrRect = CGRect(x: 150, y: 274, width: 780, height: 780)
            qr.draw(in: qrRect)

            // 底部寄语
            let quote = "“蟹蟹✧٩(´ω`*)و✧有空就更”" as NSString
            let quoteStyle = NSMutableParagraphStyle()
            quoteStyle.alignment = .center
            let quoteAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .medium),
                .foregroundColor: UIColor(white: 0.16, alpha: 1),
                .paragraphStyle: quoteStyle,
            ]
            quote.draw(in: CGRect(x: 120, y: 1084, width: 840, height: 48), withAttributes: quoteAttrs)

            let sub = "Astra · \(channel == .wechat ? "微信扫一扫赞赏" : "支付宝扫一扫赞赏")" as NSString
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .regular),
                .foregroundColor: UIColor(white: 0.50, alpha: 1),
                .paragraphStyle: quoteStyle,
            ]
            sub.draw(in: CGRect(x: 120, y: 1144, width: 840, height: 40), withAttributes: subAttrs)
        }
    }
}

// MARK: - 赞赏页玻璃

private extension View {
    /// iOS 26 用系统液态玻璃（可带品牌色着色）；旧系统退回毛玻璃材质加细描边
    @ViewBuilder
    func donateGlass<S: Shape>(tint: Color? = nil, interactive: Bool = false, in shape: S) -> some View {
        if #available(iOS 26, *) {
            let base: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
            glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            self
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint { shape.fill(tint) }
                    }
                }
                .overlay(shape.stroke(Color.white.opacity(0.18), lineWidth: 0.6))
        }
    }
}
