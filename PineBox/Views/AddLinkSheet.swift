import SwiftUI
import UIKit

/// 粘贴链接弹层：解析 → 预览确认 → 入队下载。
struct AddLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var downloads = DownloadManager.shared

    @State private var linkText = ""
    @State private var isParsing = false
    @State private var parsed: ParsedVideo?
    @State private var errorMessage: String?
    @State private var queued = false

    @AppStorage("customAPIEnabled") private var customAPIEnabled = false
    @AppStorage("customAPITemplate") private var customAPITemplate = ""

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    inputField

                    if isParsing {
                        parsingView
                    } else if let parsed {
                        previewCard(parsed)
                    } else if let errorMessage {
                        errorCard(errorMessage)
                    } else {
                        hintCard
                    }

                    if queued {
                        queuedBanner
                    }

                    Spacer(minLength: 8)
                }
                .padding(20)
            }
        }
        .onAppear {
            // 自动带入剪贴板内容
            if linkText.isEmpty, let text = UIPasteboard.general.string {
                linkText = text
            }
        }
    }

    // MARK: - 区块

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "link.badge.plus")
                    .foregroundStyle(Theme.accent)
                Text("添加视频")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Text("粘贴抖音「分享-复制链接」的内容，支持整段文案直接粘贴")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var inputField: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $linkText)
                .font(.footnote)
                .frame(height: 88)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(Theme.textPrimary)
                .overlay(alignment: .topLeading) {
                    if linkText.isEmpty {
                        Text("https://v.douyin.com/xxxxx/")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary.opacity(0.6))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 12) {
                Button {
                    linkText = UIPasteboard.general.string ?? ""
                } label: {
                    Label("重新读取剪贴板", systemImage: "doc.on.clipboard")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer()

                Button {
                    Task { await parse() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                        Text("解析")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        canParse ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.surfaceElevated),
                        in: Capsule()
                    )
                    .foregroundStyle(canParse ? .black : Theme.textSecondary)
                }
                .disabled(!canParse)
            }
        }
    }

    private var canParse: Bool {
        !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var parsingView: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(Theme.accent)
            Text("正在解析链接…")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private func previewCard(_ info: ParsedVideo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("解析成功", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)

            HStack(alignment: .top, spacing: 12) {
                RemoteCover(url: info.coverURL)
                    .frame(width: 86, height: 118)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 8) {
                    Text(info.title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(3)
                        .lineSpacing(2)
                    if !info.author.isEmpty {
                        Label(info.author, systemImage: "person.crop.circle")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let ms = info.durationMs, ms > 0 {
                        Label(String(format: "时长 %d:%02d", ms / 60000, (ms / 1000) % 60), systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text("无水印 · MP4 · 保存到本机")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            Button {
                enqueue(info)
            } label: {
                Label("保存到松果盒", systemImage: "arrow.down.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.accentGradient, in: Capsule())
                    .foregroundStyle(.black)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.danger)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private var hintCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("怎么拿链接", systemImage: "questionmark.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            steps
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            stepRow(1, text: "在抖音里打开想保存的视频")
            stepRow(2, text: "点右下角「分享」，选「复制链接」")
            stepRow(3, text: "回到松果盒，直接粘贴进来")
        }
    }

    private func stepRow(_ n: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .frame(width: 20, height: 20)
                .background(Theme.accentSoft, in: Circle())
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var queuedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill")
                .foregroundStyle(Theme.accent)
            Text("已加入下载队列，可以关闭窗口继续刷")
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 动作

    private func parse() async {
        isParsing = true
        errorMessage = nil
        parsed = nil
        queued = false
        do {
            let api = customAPIEnabled ? customAPITemplate : nil
            let result = try await DouyinParser.parse(from: linkText, customAPI: api)
            parsed = result
        } catch {
            errorMessage = error.localizedDescription
        }
        isParsing = false
    }

    private func enqueue(_ info: ParsedVideo) {
        DownloadManager.shared.enqueue(info)
        queued = true
        parsed = nil
        linkText = ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// 远程封面预览（解析成功后展示，URL 带签名仅短期有效）
struct RemoteCover: View {
    let url: URL?

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Theme.surfaceElevated)
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundStyle(Theme.textSecondary.opacity(0.6))
                    }
            }
        }
        .task(id: url) {
            guard let url else { return }
            var request = URLRequest(url: url)
            request.setValue(DouyinParser.mobileUA, forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let img = UIImage(data: data) {
                image = img
            }
        }
    }
}
