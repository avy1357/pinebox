import Foundation
import AVFoundation

/// 下载任务的可观察状态。
struct DownloadTaskItem: Identifiable {
    let id: UUID
    var title: String
    var author: String
    var state: State = .pending
    var progress: Double = 0

        enum State: Equatable {
        case pending, downloading, finished, failed(String)
    }
}

/// 下载管理器：串行队列下载视频，完成后写入本地库并生成封面。
///
/// 线程约定：`queue` / `pending` / `isDraining` 等可变状态只在主线程读写；
/// URLSession 回调线程只负责磁盘 IO，然后派发回主线程更新状态。
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var queue: [DownloadTaskItem] = []
    /// 进行中的任务数（驱动主页顶部进度区域）
    @Published private(set) var activeCount: Int = 0

    private let library = LibraryStore.shared
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()
    /// taskIdentifier -> 任务上下文
    private var taskMap: [Int: (itemID: UUID, info: ParsedVideo)] = [:]
    /// taskIdentifier -> 目标文件名
    private var destMap: [Int: String] = [:]
    /// 待处理的作品队列
    private var pendingParsed: [ParsedVideo] = []
    private var isDraining = false

    /// 入队一个解析好的作品
    func enqueue(_ parsed: ParsedVideo) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let item = DownloadTaskItem(id: UUID(), title: parsed.title, author: parsed.author)
            self.queue.append(item)
            self.pendingParsed.append(parsed)
            self.refreshActiveCount()
            self.drainNext()
        }
    }

    /// 清理已完成/失败的任务条目
    func clearFinished() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.queue.removeAll { task in
                if case .failed(_) = task.state { return false }
                return task.state == .finished
            }
            self.refreshActiveCount()
        }
    }

    // MARK: - 队列调度（主线程）

    private func drainNext() {
        guard !isDraining, !pendingParsed.isEmpty else { return }
        isDraining = true
        let parsed = pendingParsed.removeFirst()

        // 匹配对应的 UI 条目（按标题匹配入队时创建的任务）
        guard let idx = queue.firstIndex(where: { $0.title == parsed.title && $0.state == .pending }) else {
            isDraining = false
            return
        }
        let itemID = queue[idx].id
        queue[idx].state = .downloading

        let fileName = library.newVideoFileName()
        let request = URLRequest(url: parsed.playURL)
        let task = session.downloadTask(with: request)
        taskMap[task.taskIdentifier] = (itemID, parsed)
        destMap[task.taskIdentifier] = fileName
        task.resume()
    }

    private func refreshActiveCount() {
        activeCount = queue.filter { task in
            switch task.state {
            case .pending, .downloading: return true
            default: return false
            }
        }.count
    }

    /// 后台线程：把临时文件移动到目标位置，生成封面与元数据
    private func finalizeDownload(identifier: Int, tempURL: URL, itemID: UUID, parsed: ParsedVideo, fileName: String) {
        let dest = library.videoURL(for: fileName)
        do {
            try FileManager.default.createDirectory(at: library.videosDirectory, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: tempURL, to: dest)

            let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value

            let thumbName = library.newThumbFileName()
            let coverSaved = ThumbnailMaker.generateCover(for: dest, to: library.thumbURL(for: thumbName))
            let duration = ThumbnailMaker.durationSeconds(for: dest)

            let saved = SavedVideo(
                id: UUID(),
                awemeId: parsed.awemeId,
                title: parsed.title,
                author: parsed.author,
                duration: duration,
                fileName: fileName,
                coverFileName: coverSaved ? thumbName : nil,
                addedAt: Date(),
                isFavorite: false,
                sizeBytes: size,
                kind: "video"
            )
            DispatchQueue.main.async { [weak self] in
                self?.library.add(saved)
                self?.markFinished(itemID: itemID)
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.markFailed(itemID: itemID, message: "文件保存失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 状态更新（主线程）

    private func markFinished(itemID: UUID) {
        if let idx = queue.firstIndex(where: { $0.id == itemID }) {
            queue[idx].state = .finished
            queue[idx].progress = 1
        }
        finishTaskCleanup()
    }

    private func markFailed(itemID: UUID, message: String) {
        if let idx = queue.firstIndex(where: { $0.id == itemID }) {
            queue[idx].state = .failed(message)
        }
        finishTaskCleanup()
    }

    private func finishTaskCleanup() {
        refreshActiveCount()
        isDraining = false
        drainNext()
    }
}

extension DownloadManager: URLSessionDownloadDelegate {

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let entry = taskMap[downloadTask.taskIdentifier] else { return }
        let progress = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        DispatchQueue.main.async { [weak self] in
            if let idx = self?.queue.firstIndex(where: { $0.id == entry.itemID }) {
                self?.queue[idx].progress = min(progress, 0.99)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let entry = taskMap[downloadTask.taskIdentifier],
              let fileName = destMap[downloadTask.taskIdentifier] else { return }
        finalizeDownload(
            identifier: downloadTask.taskIdentifier,
            tempURL: location,
            itemID: entry.itemID,
            parsed: entry.info,
            fileName: fileName
        )
        taskMap.removeValue(forKey: downloadTask.taskIdentifier)
        destMap.removeValue(forKey: downloadTask.taskIdentifier)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        guard let entry = taskMap[task.taskIdentifier] else { return }
        taskMap.removeValue(forKey: task.taskIdentifier)
        destMap.removeValue(forKey: task.taskIdentifier)
        DispatchQueue.main.async { [weak self] in
            self?.markFailed(itemID: entry.itemID, message: "下载失败：\(error.localizedDescription)")
        }
    }
}
