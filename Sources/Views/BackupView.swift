import SwiftUI
import UniformTypeIdentifiers

/// 备份与恢复：导出全部片源 / 书源 / 音源 / 书架 / 收藏 / 历史 / 设置，或只导出添加的资源（轻量配置），或从备份文件导入
struct BackupView: View {
    @EnvironmentObject private var ruleStore: RuleStore
    @State private var backups: [URL] = []
    @State private var working: String?
    @State private var pending: PendingRestore?
    @State private var showImporter = false
    @State private var message: String?

    struct PendingRestore: Identifiable {
        let id = UUID()
        let name: String
        let archive: AppBackup.Archive
        let summary: AppBackup.Summary
    }

    var body: some View {
        List {
            Section {
                Button {
                    export()
                } label: {
                    AstraLabel("导出备份", systemImage: "square.and.arrow.up.on.square")
                }
                Button {
                    export(light: true)
                } label: {
                    AstraLabel("导出轻量配置", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    AstraLabel("从文件导入", systemImage: "square.and.arrow.down.on.square")
                }
            } footer: {
                Text("备份包含片源（Kazumi 规则和采集站）、书源、洛雪音源、书架、收藏、观看 / 阅读历史、音乐收藏与播放历史和各项设置；不含图片缓存、离线章节和禁漫密码。导出的文件在「文件 → 我的 iPhone → \(AppBackup.displayName) → 备份」里，也可以长按分享到别处。\n\n轻量配置只包含你添加的资源：片源、网盘扩展、猫影视插件、书源、音源和订阅地址；不含登录信息、收藏、历史、书架和设置，订阅地址里的账号密码也会去掉。")
            }

            Section {
                ForEach(backups, id: \.self) { url in
                    HStack(spacing: 12) {
                        Button {
                            load(url)
                        } label: {
                            HStack(spacing: 12) {
                                AstraIcon("doc.zipper", pointSize: 20)
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(url.deletingPathExtension().lastPathComponent)
                                        .lineLimit(1)
                                    Text(detail(url))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        ShareLinkCompat(url: url) {
                            AstraIcon("square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                    }
                    .contextMenu {
                        ShareLinkCompat(url: url) {
                            AstraLabel("分享", systemImage: "square.and.arrow.up")
                        }
                        Button("恢复这个备份", icon: "arrow.counterclockwise") { load(url) }
                        Button("删除", icon: "trash", role: .destructive) { delete(url) }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { delete(backups[index]) }
                }
                if backups.isEmpty {
                    Text("还没有备份")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("本机备份")
            } footer: {
                Text("点一下备份可以恢复。换包名或换设备时：在旧 App 导出，把文件存到「文件」或 iCloud，再在新 App 里「从文件导入」。")
            }
        }
        .navigationTitle("备份与恢复")
        .disabled(working != nil)
        .overlay {
            if let working {
                ProgressView(working)
                    .padding(24)
                    .glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .sheet(isPresented: $showImporter) {
            DocumentPicker { url in load(url) }
                .ignoresSafeArea()
        }
        .alert("恢复备份", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { item in
            Button("取消", role: .cancel) {}
            Button("恢复") { restore(item) }
        } message: { item in
            Text("\(item.name)\n\n\(item.summary.text.isEmpty ? "备份是空的" : item.summary.text)\n\n\(item.archive.restoreNote)")
        }
        .alert("备份", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: {
            Text(message ?? "")
        }
        .task { refresh() }
    }

    private func refresh() {
        backups = AppBackup.localBackups()
    }

    private func detail(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } ?? ""
        let date = AppBackup.modified(url).formatted(date: .abbreviated, time: .shortened)
        return [date, size].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func export(light: Bool = false) {
        working = "正在导出…"
        Task {
            do {
                let url = try await AppBackup.export(light: light)
                refresh()
                let (_, summary) = try await AppBackup.read(url)
                message = "已导出「\(url.deletingPathExtension().lastPathComponent)」\n\n\(summary.text)"
            } catch {
                message = "导出失败：\(error.localizedDescription)"
            }
            working = nil
        }
    }

    private func load(_ url: URL) {
        working = "正在读取备份…"
        Task {
            do {
                let (archive, summary) = try await AppBackup.read(url)
                pending = PendingRestore(name: url.deletingPathExtension().lastPathComponent, archive: archive, summary: summary)
            } catch {
                message = "读取失败：\(error.localizedDescription)"
            }
            working = nil
        }
    }

    private func restore(_ item: PendingRestore) {
        working = "正在恢复…"
        Task {
            do {
                _ = try? await AppBackup.export(prefix: "恢复前自动备份")
                try await AppBackup.restore(item.archive, rules: ruleStore)
                refresh()
                message = "已恢复：\(item.summary.text)" + (item.archive.isLight ? "" : "\n\n之前登录过禁漫的话需要重新登录一次。")
            } catch {
                message = "恢复失败：\(error.localizedDescription)"
            }
            working = nil
        }
    }

    private func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        refresh()
    }
}
