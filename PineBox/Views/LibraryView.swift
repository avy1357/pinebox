import SwiftUI
import UIKit

/// 视频库主页：粘贴下载入口 + 网格卡片 + 收藏筛选。
struct LibraryView: View {
    @StateObject private var library = LibraryStore.shared
    @StateObject private var downloads = DownloadManager.shared

    @State private var showAddSheet = false
    @State private var favoriteOnly = false
    @State private var searchText = ""
    /// 剪贴板是否有内容（静默探测，不弹系统粘贴确认框）
    @State private var clipboardHasContent = false

    private var displayed: [SavedVideo] {
        var list = library.videos
        if favoriteOnly { list = list.filter(\.isFavorite) }
        if !searchText.isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.title.lowercased().contains(q) || $0.author.lowercased().contains(q)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                if library.videos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            downloadSection
                            filterSection
                            videoGrid
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("松果盒")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsScreen()
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { addButton }
            .sheet(isPresented: $showAddSheet) {
                AddLinkSheet()
                    .presentationDetents([.medium, .large])
            }
            .onChange(of: showAddSheet) { shown in
                // 关闭弹层后重新探测剪贴板，刷新底部按钮样式
                if !shown { probeClipboard() }
            }
            .onAppear { probeClipboard() }
        }
        .preferredColorScheme(.dark)
    }

    /// 静默探测剪贴板（hasStrings 不会触发 iOS 系统粘贴确认弹窗）
    private func probeClipboard() {
        clipboardHasContent = UIPasteboard.general.hasStrings
    }

    // MARK: - 主内容

    private var downloadSection: some View {
        Group {
            if !downloads.queue.isEmpty {
                VStack(spacing: 8) {
                    ForEach(downloads.queue) { task in
                        DownloadTaskRow(task: task)
                    }
                    if downloads.activeCount == 0 {
                        Button("清除已完成的记录") {
                            downloads.clearFinished()
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            }
        }
    }

    private var filterSection: some View {
        HStack(spacing: 12) {
            filterButton("全部", icon: "square.grid.2x2", active: !favoriteOnly) {
                favoriteOnly = false
            }
            filterButton("收藏", icon: "heart", active: favoriteOnly) {
                favoriteOnly = true
            }
            Spacer()
            Text("\(displayed.count) 个作品")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func filterButton(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                active ? Theme.accentSoft : Theme.surface,
                in: Capsule()
            )
            .foregroundStyle(active ? Theme.accent : Theme.textSecondary)
        }
    }

    private var videoGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160), spacing: 12)],
            spacing: 12
        ) {
            ForEach(displayed) { video in
                NavigationLink {
                    PlayerScreen(videoId: video.id)
                } label: {
                    VideoCard(video: video)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 空状态

    private var emptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Theme.accentSoft)
                    .frame(width: 120, height: 120)
                Image(systemName: "film.stack")
                    .font(.system(size: 52))
                    .foregroundStyle(Theme.accent)
            }
            Text("树洞还是空的")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("去抖音刷到喜欢的视频时，\n点「分享」→「复制链接」，\n回到这里贴进盒子，它就永远是你的了。")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
            Button {
                showAddSheet = true
            } label: {
                Label("粘贴第一条链接", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Theme.accent, in: Capsule())
                    .foregroundStyle(.black)
            }
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    // MARK: - 底部主按钮

    private var addButton: some View {
        Button {
            showAddSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                Text(clipboardHasContent ? "剪贴板有内容，点击保存" : "粘贴链接保存视频")
                    .font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                clipboardHasContent
                    ? AnyShapeStyle(Theme.accentGradient)
                    : AnyShapeStyle(Theme.surfaceElevated),
                in: Capsule()
            )
            .foregroundStyle(clipboardHasContent ? .black : Theme.textPrimary)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }
}

/// 单条下载任务行
struct DownloadTaskRow: View {
    let task: DownloadTaskItem

    var body: some View {
        HStack(spacing: 10) {
            switch task.state {
            case .downloading:
                ProgressView(value: task.progress)
                    .tint(Theme.accent)
            default:
                EmptyView()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                statusText
                    .font(.caption2)
            }

            statusIcon
                .font(.system(size: 18))
        }
        .padding(.vertical, 2)
    }

    private var statusText: Text {
        switch task.state {
        case .pending:
            return Text("排队中").foregroundStyle(Theme.textSecondary)
        case .downloading:
            return Text("\(Int(task.progress * 100))%").foregroundStyle(Theme.textSecondary)
        case .finished:
            return Text("已保存").foregroundStyle(Theme.accent)
        case .failed(let message):
            return Text(message).foregroundStyle(Theme.danger)
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch task.state {
        case .pending:
            Image(systemName: "clock").foregroundStyle(Theme.textSecondary)
        case .downloading:
            Image(systemName: "arrow.down.circle").foregroundStyle(Theme.accent)
        case .finished:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
        }
    }
}
