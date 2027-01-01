import SwiftUI
import UIKit

/// 视频卡片：竖版封面 + 标题 + 作者 + 时长角标 + 收藏标记。
struct VideoCard: View {
    let video: SavedVideo

    @State private var coverImage: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            coverView
                .aspectRatio(0.72, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) {
                    if let duration = video.duration {
                        Text(timeString(duration))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if video.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                            .padding(7)
                            .background(.black.opacity(0.45), in: Circle())
                            .padding(6)
                    }
                }

            Text(video.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

            Text(authorLine)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(10)
        .background(Theme.cardGradient, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .task(id: video.id) {
            loadCover()
        }
    }

    private var authorLine: String {
        var parts: [String] = []
        if !video.author.isEmpty { parts.append(video.author) }
        if let size = video.sizeBytes, size > 0 {
            parts.append(String(format: "%.1f MB", Double(size) / 1_048_576))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var coverView: some View {
        if let coverImage {
            Image(uiImage: coverImage)
                .resizable()
                .scaledToFill()
        } else {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Theme.surfaceElevated, Theme.surface],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay {
                    Image(systemName: video.isImageNote ? "photo.stack" : "play.rectangle")
                        .font(.system(size: 28))
                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                }
        }
    }

    private func loadCover() {
        guard let name = video.coverFileName else {
            // 无封面时尝试现场生成
            let library = LibraryStore.shared
            if library.existsVideo(video.fileName) {
                let thumbName = library.newThumbFileName()
                let ok = ThumbnailMaker.generateCover(
                    for: library.videoURL(for: video.fileName),
                    to: library.thumbURL(for: thumbName)
                )
                if ok {
                    coverImage = UIImage(contentsOfFile: library.thumbURL(for: thumbName).path)
                }
            }
            return
        }
        let url = LibraryStore.shared.thumbURL(for: name)
        if let image = UIImage(contentsOfFile: url.path) {
            coverImage = image
        }
    }

    private func timeString(_ seconds: Double) -> String {
        let s = Int(seconds)
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
