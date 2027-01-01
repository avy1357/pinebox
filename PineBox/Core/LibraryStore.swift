import Foundation

/// 本地视频库：负责持久化元数据与文件管理。
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var videos: [SavedVideo] = []

    private let fileManager = FileManager.default
    private let libraryFile: URL
    private let thumbsDir: URL
    /// 视频文件存放目录（下载器需要）
    let videosDirectory: URL

    private init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        videosDirectory = docs.appendingPathComponent("Videos", isDirectory: true)
        thumbsDir = docs.appendingPathComponent("Thumbnails", isDirectory: true)
        libraryFile = docs.appendingPathComponent("library.json")
        try? fileManager.createDirectory(at: videosDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
        load()
    }

    /// 视频文件路径
    func videoURL(for fileName: String) -> URL {
        videosDirectory.appendingPathComponent(fileName)
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: libraryFile),
              let list = try? JSONDecoder().decode([SavedVideo].self, from: data) else { return }
        videos = list
    }

    private func save() {
        if let data = try? JSONEncoder().encode(videos) {
            try? data.write(to: libraryFile, options: .atomic)
        }
    }

    // MARK: - 增删改查

    func add(_ video: SavedVideo) {
        videos.insert(video, at: 0)
        save()
    }

    func toggleFavorite(_ id: UUID) {
        guard let idx = videos.firstIndex(where: { $0.id == id }) else { return }
        videos[idx].isFavorite.toggle()
        save()
    }

    func delete(_ id: UUID) {
        guard let idx = videos.firstIndex(where: { $0.id == id }) else { return }
        let video = videos.remove(at: idx)
        // 删除视频与封面文件
        let fileURL = videosDirectory.appendingPathComponent(video.fileName)
        try? fileManager.removeItem(at: fileURL)
        if let cover = video.coverFileName {
            try? fileManager.removeItem(at: thumbsDir.appendingPathComponent(cover))
        }
        save()
    }

    // MARK: - 路径与统计

    func thumbURL(for fileName: String) -> URL {
        thumbsDir.appendingPathComponent(fileName)
    }

    func existsVideo(_ fileName: String) -> Bool {
        fileManager.fileExists(atPath: videoURL(for: fileName).path)
    }

    /// 视频与封面合计占用（字节）
    func diskUsage() -> Int64 {
        var total: Int64 = 0
        for url in [videosDirectory, thumbsDir] {
            if let files = try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
                for f in files {
                    total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
            }
        }
        return total
    }

    /// 清除孤立的封面缓存（无对应库记录的文件）
    func cleanOrphanCovers() {
        let known = Set(videos.compactMap(\.coverFileName))
        if let files = try? fileManager.contentsOfDirectory(at: thumbsDir, includingPropertiesForKeys: nil) {
            for f in files where !known.contains(f.lastPathComponent) {
                try? fileManager.removeItem(at: f)
            }
        }
    }

    func newVideoFileName() -> String {
        UUID().uuidString + ".mp4"
    }

    func newThumbFileName() -> String {
        UUID().uuidString + ".jpg"
    }
}
