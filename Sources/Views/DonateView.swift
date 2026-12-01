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

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                heroHeader
                channelSwitcher
                qrCard
                actionButtons
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("赞赏作者")
        .navigationBarTitleDisplayMode(.inline)
        .toast($toastMessage)
    }

    // MARK: 顶部寄语

    private var heroHeader: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(channel.accent.opacity(0.14))
                    .frame(width: 58, height: 58)
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(channel.accent)
            }
            .animation(.easeInOut(duration: 0.25), value: channel)

            Text("“蟹蟹✧٩(´ω`*)و✧有空就更”")
                .font(.headline)
                .multilineTextAlignment(.center)

            Text("Astra 完全免费且开源，如果觉得好用，欢迎请作者喝杯咖啡。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
        .padding(.top, 4)
    }

    // MARK: 渠道切换

    private var channelSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(Channel.allCases) { item in
                let selected = channel == item
                Button {
                    Haptics.tap()
                    withAnimation(.snappyCompat) { channel = item }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .font(.subheadline.weight(.semibold))
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(
                        selected ? AnyShapeStyle(item.accent) : AnyShapeStyle(Color.clear),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    // MARK: 美化二维码卡片

    private var qrCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 6) {
                Circle()
                    .fill(channel.accent)
                    .frame(width: 8, height: 8)
                Text(channel.badgeText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(channel.accent.opacity(0.11), in: Capsule())

            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: channel.accent.opacity(0.14), radius: 16, y: 6)

                if let uiImage = UIImage(named: channel.assetName) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(10)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 268)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(channel.accent.opacity(0.22), lineWidth: 1)
            )
            .id(channel)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))

            Text(channel.scanHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(
                    LinearGradient(
                        colors: [channel.accent.opacity(0.09), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .animation(.snappyCompat, value: channel)
    }

    // MARK: 操作按钮

    private var actionButtons: some View {
        VStack(spacing: 12) {
            if channel == .alipay {
                Button {
                    openChannelApp()
                } label: {
                    Label("打开支付宝赞赏", systemImage: "arrow.up.forward.app.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(.white)
                        .background(channel.accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    saveQRToPhotos()
                } label: {
                    Label("保存收款码到相册", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(.primary)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    saveQRToPhotos()
                } label: {
                    Label("保存赞赏码到相册", systemImage: "square.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(.white)
                        .background(channel.accent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    openChannelApp()
                } label: {
                    Label("打开微信扫一扫", systemImage: "arrow.up.forward.app")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(.primary)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footnote: some View {
        Text("仅一台手机时：微信可先点击「保存赞赏码到相册」，再打开微信「扫一扫」从右上角相册选取；支付宝可直接点击上方按钮跳转。赞赏纯属自愿，非常感谢你的支持。")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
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
