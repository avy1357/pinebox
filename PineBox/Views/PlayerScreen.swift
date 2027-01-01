import SwiftUI
import AVKit

/// 播放页：全功能播放器 + 作品信息。
struct PlayerScreen: View {
    let videoId: UUID
    @StateObject var library = LibraryStore.shared

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false

    /// 实时从库里取当前作品（收藏状态变化时 UI 跟随刷新）
    private var video: SavedVideo? {
        library.videos.first { $0.id == videoId }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if let video, library.existsVideo(video.fileName) {
                PlayerContainerView(url: library.videoURL(for: video.fileName))
                    .ignoresSafeArea(edges: .bottom)
            } else {
                missingView
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background.opacity(0.8), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let video {
                    Menu {
                        Button {
                            library.toggleFavorite(video.id)
                        } label: {
                            Label(
                                video.isFavorite ? "取消收藏" : "收藏",
                                systemImage: video.isFavorite ? "heart.slash" : "heart"
                            )
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
            }
        }
        .confirmationDialog(
            "删除这条视频？文件将从本机移除。",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                library.delete(videoId)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var missingView: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 56))
                .foregroundStyle(Theme.textSecondary)
            Text("视频文件不存在")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text("文件可能已被清理，请重新下载")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

/// AVPlayerViewController 桥接：自带进度条、倍速、静音等完整控制。
struct PlayerContainerView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}
