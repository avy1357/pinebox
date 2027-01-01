import SwiftUI

/// 设置页：使用教程、存储管理、自定义解析 API、免责声明。
struct SettingsScreen: View {
    @StateObject private var library = LibraryStore.shared

    @State private var diskUsageText = ""
    @State private var showClearConfirm = false
    @State private var clearDone = false

    @AppStorage("customAPIEnabled") private var customAPIEnabled = false
    @AppStorage("customAPITemplate") private var customAPITemplate = ""

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Form {
                tutorialSection
                storageSection
                customAPISection
                disclaimerSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
        .onAppear { refreshUsage() }
        .confirmationDialog(
            "清空整个视频库？所有已保存的视频与封面都会从本机删除。",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("全部删除", role: .destructive) { clearAll() }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 使用教程

    private var tutorialSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                tutorialRow(icon: "hand.tap", title: "第一步", text: "在抖音里看到想留的视频，点右下角「分享」")
                tutorialRow(icon: "doc.on.doc", title: "第二步", text: "在分享面板里选「复制链接」")
                tutorialRow(icon: "tray.and.arrow.down", title: "第三步", text: "回到松果盒，点底部按钮粘贴，解析后保存")
                tutorialRow(icon: "play.rectangle", title: "之后", text: "视频已无水印存进本机，随时离线回放")
            }
            .padding(.vertical, 4)
        } header: {
            Text("使用教程")
        }
    }

    private func tutorialRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .frame(width: 28, height: 28)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - 存储管理

    private var storageSection: some View {
        Section {
            HStack {
                Label("当前占用", systemImage: "internaldrive")
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(diskUsageText)
                    .foregroundStyle(Theme.textSecondary)
                    .font(.footnote)
            }
            Button {
                showClearConfirm = true
            } label: {
                Label("清空视频库", systemImage: "trash")
                    .foregroundStyle(Theme.danger)
            }
            if clearDone {
                Label("已清空", systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.accent)
            }
        } header: {
            Text("存储")
        } footer: {
            Text("视频仅保存在本机 App 内，不会上传到任何服务器。卸载 App 会同时删除全部视频。")
        }
    }

    // MARK: - 自定义解析 API

    private var customAPISection: some View {
        Section {
            Toggle("启用自定义解析 API", isOn: $customAPIEnabled)
            if customAPIEnabled {
                TextField("https://your-api.example.com/parse?url={url}", text: $customAPITemplate)
                    .font(.system(.footnote, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                VStack(alignment: .leading, spacing: 4) {
                    Text("内置解析失效时可启用。API 返回 JSON，App 会自动在响应中寻找视频直链与标题字段。")
                    Text("模板中用 {url} 表示分享链接占位符，例如：https://api.example.com/douyin?url={url}")
                }
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
            }
        } header: {
            Text("解析备用通道")
        }
    }

    // MARK: - 免责声明

    private var disclaimerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("本工具仅供个人离线观看与学习使用")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                } icon: {
                    Image(systemName: "hand.raised")
                        .foregroundStyle(Theme.accent)
                }
                Text("请尊重创作者：不要二次传播、搬运或商用保存的内容；发布内容请先取得作者授权。本 App 不上传任何数据，所有视频仅存在于你的手机里。")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        Section {
            HStack {
                Text("版本")
                Spacer()
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack {
                Text("已保存作品")
                Spacer()
                Text("\(library.videos.count) 条")
                    .foregroundStyle(Theme.textSecondary)
            }
        } header: {
            Text("关于")
        }
    }

    // MARK: - 动作

    private func refreshUsage() {
        let bytes = library.diskUsage()
        if bytes >= 1_048_576_000 {
            diskUsageText = String(format: "%.2f GB", Double(bytes) / 1_073_741_824)
        } else {
            diskUsageText = String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
    }

    private func clearAll() {
        for video in library.videos {
            library.delete(video.id)
        }
        library.cleanOrphanCovers()
        refreshUsage()
        clearDone = true
    }
}
