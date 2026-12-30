import AVFoundation

// 一个串行下载位。AVFoundation 回调、网络提交和切页都在主队列更新状态。
final class RangePlayback: NSObject, AVAssetResourceLoaderDelegate {
    static let block = 128 * 1024
    static let goal = 3 * block
    private let session = URLSession(configuration: .ephemeral)
    private let port: UInt16
    private let clips: [FeedVideo]
    private let sizes: [Int]
    private var cache = [Int: [Int: Data]]()
    private var requests = [AVAssetResourceLoadingRequest]()
    private var task: URLSessionDataTask?
    private var transfer = 0
    private var fetchingNext = false
    private var generation = 0
    private var current = 0
    private var allowed = false
    private var cacheOnly = false
    private var preloadFailed = false
    private var warmPrefix = 0
    private var delivered = IndexSet()
    private(set) var preload = false
    private(set) var slow = false
    private(set) var responseCount = 0
    private(set) var received = 0
    private(set) var lastRange = "等待首段请求"
    private(set) var failure: String?
    private(set) var buffer: Double = 0
    private(set) var cancellations = 0
    var hitBytes: Int { delivered.count }
    var nextBytes: Int { cache[current + 1]?.values.reduce(0) { $0 + $1.count } ?? 0 }
    var phase: String {
        if !preload { return "按需读取" }
        if preloadFailed { return "预取失败，保留当前播放" }
        if current + 1 == clips.count { return "已到最后一条" }
        if nextBytes == min(Self.goal, sizes[current + 1]) { return "下一条已就绪" }
        return allowed ? "预取下一条" : "保障当前播放"
    }

    // 预渲染复用下一条的完整块，读到缺口时挂起，不能抢占当前播放的 HTTP 通道。
    private init(previewOf source: RangePlayback) {
        port = source.port
        clips = source.clips
        sizes = source.sizes
        current = source.current
        cache[current + 1] = source.cache[current + 1]
        cacheOnly = true
    }

    func makePreview() -> (loader: RangePlayback, item: AVPlayerItem)? {
        guard allowed, current + 1 < clips.count,
              nextBytes == min(Self.goal, sizes[current + 1]) else { return nil }
        let preview = RangePlayback(previewOf: self)
        let item = preview.select(current + 1, preload: true, slow: slow, cold: false)
        return (preview, item)
    }

    func activatePreview(after previous: RangePlayback) {
        cancellations = previous.cancellations
        cacheOnly = false
        schedule()
    }

    init(port: UInt16, clips: [FeedVideo]) throws {
        self.port = port
        self.clips = clips
        sizes = try clips.map {
            guard let size = try $0.url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
                throw URLError(.zeroByteResource)
            }
            return size
        }
    }

    func select(_ index: Int, preload: Bool, slow: Bool, cold: Bool) -> AVPlayerItem {
        stopRequests()
        if cold { cancellations = 0 }
        // 只继承命中的下一条预载前缀，不保留离场页的播放器数据。
        let saved = !cold && index == current + 1 ? cache[index] : nil
        cache.removeAll()
        cache[index] = saved
        warmPrefix = saved?.values.reduce(0) { $0 + $1.count } ?? 0
        delivered.removeAll()
        self.preload = preload
        self.slow = slow
        current = index
        received = 0
        responseCount = 0
        buffer = 0
        allowed = false
        preloadFailed = false
        failure = nil
        lastRange = warmPrefix == 0 ? "等待首段请求" : "沿用预载前缀 \(warmPrefix / 1024) KiB"
        print("LAB select \(index) preload=\(preload) prefix=\(warmPrefix) generation=\(generation)")
        let url = URL(string: "feedlab://item/\(generation).mp4")!
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: .main)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 4
        return item
    }

    // 按实际可播放时长做滞回控制。实验素材只有 2.8 至 9 秒。
    func updateBuffer(_ seconds: Double, playing: Bool) {
        buffer = max(0, seconds)
        let complete = received + warmPrefix == sizes[current]
        let wasAllowed = allowed
        if !preload || preloadFailed || !playing || current + 1 == clips.count {
            allowed = false
        } else if complete || buffer >= 1.8 {
            allowed = true
        } else if buffer < 0.7 {
            allowed = false
        }
        if wasAllowed != allowed {
            print("LAB allowed=\(allowed) ahead=\(buffer) complete=\(complete)")
        }
        if !allowed && fetchingNext { cancelDownload() }
        schedule()
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard failure == nil, request.request.url?.lastPathComponent == "\(generation).mp4" else { return false }
        if let info = request.contentInformationRequest {
            info.contentType = "public.mpeg-4"
            info.contentLength = Int64(sizes[current])
            info.isByteRangeAccessSupported = true
        }
        requests.append(request)
        schedule()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel request: AVAssetResourceLoadingRequest) {
        requests.removeAll { $0 === request }
    }

    // 任意偏移都按块定位。返回播放器要求的子区间，不能把探测请求当成一次完整播放。
    private func serve(_ request: AVAssetResourceLoadingRequest) -> Int? {
        guard let read = request.dataRequest else { request.finishLoading(); return nil }
        let end = read.requestsAllDataToEndOfResource ? sizes[current] :
            min(sizes[current], Int(read.requestedOffset) + read.requestedLength)
        var cursor = Int(read.currentOffset)
        while cursor < end {
            let block = cursor / Self.block
            guard let data = cache[current]?[block] else { return block }
            let offset = cursor % Self.block
            let count = min(end - cursor, data.count - offset)
            read.respond(with: data.subdata(in: offset..<(offset + count)))
            if cursor < warmPrefix {
                delivered.insert(integersIn: cursor..<min(cursor + count, warmPrefix))
            }
            cursor += count
        }
        request.finishLoading()
        return nil
    }

    private func schedule() {
        guard failure == nil else { return }
        var missing: Int?
        for request in requests where !request.isCancelled && !request.isFinished {
            if let block = serve(request), missing == nil { missing = block }
        }
        requests.removeAll { $0.isCancelled || $0.isFinished }
        guard !cacheOnly, task == nil else { return }
        if allowed, nextBytes < min(Self.goal, sizes[current + 1]) {
            fetch(current + 1, block: nextBytes / Self.block)
        } else if let missing {
            fetch(current, block: missing)
        }
    }

    private func fetch(_ index: Int, block: Int) {
        let start = block * Self.block
        let end = min(start + Self.block, sizes[index]) - 1
        let range = "\(start)-\(end)"
        let url = URL(string: "http://127.0.0.1:\(port)/\(clips[index].id)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.setValue("bytes=" + range, forHTTPHeaderField: "Range")
        if slow { request.setValue("1", forHTTPHeaderField: "X-Demo-Slow") }
        transfer += 1
        let token = transfer
        fetchingNext = index != current
        let download = session.dataTask(with: request) { [weak self] bytes, response, error in
            DispatchQueue.main.async {
                guard let self, token == self.transfer else { return }
                self.task = nil
                self.fetchingNext = false
                guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                      http.value(forHTTPHeaderField: "Content-Range") == "bytes \(range)/\(self.sizes[index])",
                      let bytes, bytes.count == end - start + 1 else {
                    if index != self.current {
                        self.preloadFailed = true
                        self.allowed = false
                        self.schedule()
                        return
                    }
                    self.failure = error?.localizedDescription ?? "无效的分段响应"
                    for pending in self.requests where !pending.isCancelled && !pending.isFinished {
                        pending.finishLoading(with: error ?? URLError(.badServerResponse))
                    }
                    self.requests.removeAll()
                    return
                }
                self.cache[index, default: [:]][block] = bytes
                let purpose = index == self.current ? "当前" : "预载"
                if index == self.current {
                    self.received += bytes.count
                    self.responseCount += 1
                }
                self.lastRange = "\(purpose)  206  bytes \(range)"
                print("LAB \(self.lastRange) clip=\(index) hit=\(self.hitBytes)")
                self.schedule()
            }
        }
        task = download
        download.resume()
    }

    private func cancelDownload() {
        if task != nil {
            transfer += 1
            task?.cancel()
            task = nil
            cancellations += 1
        }
        fetchingNext = false
    }

    func stopRequests() {
        generation += 1
        cancelDownload()
        let pending = requests
        requests.removeAll()
        for request in pending where !request.isCancelled && !request.isFinished {
            request.finishLoading(with: URLError(.cancelled))
        }
    }

    func close() {
        stopRequests()
        session.invalidateAndCancel()
        cache.removeAll()
    }
}
