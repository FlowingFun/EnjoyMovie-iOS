import AVKit
import CryptoKit
import Network
import SwiftUI

// Use the player's own scene. Other app windows must not rotate with it.
@MainActor final class PlaybackWindow {
    weak var controller: AVPlayerViewController?
    var scene: UIWindowScene? { controller?.viewIfLoaded?.window?.windowScene }
}

struct PlayerSurface: UIViewControllerRepresentable {
    let fill: Bool
    let player: AVPlayer
    let window: PlaybackWindow
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        window.controller = view
        view.showsPlaybackControls = false
        view.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        view.player = player
        view.allowsPictureInPicturePlayback = true
        view.canStartPictureInPictureAutomaticallyFromInline = true
        return view
    }
    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
        let gravity: AVLayerVideoGravity = fill ? .resizeAspectFill : .resizeAspect
        if view.videoGravity != gravity { view.videoGravity = gravity }
        if view.player !== player { view.player = player }
    }
}

private func verifyPlaylist(_ stream: Stream) async throws {
    if !stream.sampled { return }
    let (bytes, _) = try await Service.session.data(from: stream.url)
    let lengths = String(decoding: bytes, as: UTF8.self).split(separator: "\n").compactMap { line -> Int? in
        guard line.hasPrefix("#EXTINF:"), let end = line.firstIndex(of: ","),
            let number = Double(line[..<end].dropFirst(8)), number > 0, number < 1e6
        else { return nil }
        return Int((number * 1000).rounded())
    }
    let digest = SHA256.hash(data: Data(String(describing: lengths).utf8)).prefix(8).map { String(format: "%02x", $0) }
        .joined()
    guard !lengths.isEmpty, digest == stream.health.text("timeline") else { throw URLError(.cannotDecodeContentData) }
}

// One paused, silent queue shared by the visible spotlight and details. Never
// activate the audio session, log a play or search remote providers here.
@MainActor final class PlaybackPrimer {
    private let monitor = NWPathMonitor()
    struct Preview {
        let title: TitleKey
        let rows: [Object]
        let date: Date
        let stream: Stream
        let player: AVQueuePlayer
    }
    private var preview: Preview?
    private var homeBudget = 2
    private var generation = 0
    init() {
        monitor.pathUpdateHandler = { _ in }
        monitor.start(queue: DispatchQueue(label: "playback.path"))
    }
    deinit { monitor.cancel() }
    var allowed: Bool {
        let path = monitor.currentPath
        return path.status == .satisfied && !path.isExpensive && !path.isConstrained
            && !ProcessInfo.processInfo.isLowPowerModeEnabled && UIApplication.shared.applicationState == .active
    }
    func discard(unless title: TitleKey? = nil) {
        generation += 1
        if let title, preview?.title == title { return }
        preview?.player.removeAllItems()
        preview = nil
    }
    func prepare(_ film: Film, session: Session, home: Bool = false) async {
        if home && homeBudget == 0 { return }
        let ticket = generation
        func valid() -> Bool {
            guard !Task.isCancelled, ticket == generation, allowed, session.playing == nil else { return false }
            return home ? session.tab == 0 && session.details == nil && !session.settings : session.details?.id == film.id
        }
        do { try await Task.sleep(for: .milliseconds(home ? 220 : 100)) } catch { return }
        guard valid(), let api = session.api else { return }
        if let preview, preview.title == film.id, Date().timeIntervalSince(preview.date) < 60 { return }
        let query = ["q": String(film.name.prefix(60)), "year": film.year]
        guard let rows = try? await api.list("library", query: query), !Task.isCancelled,
            session.api?.token == api.token, valid()
        else { return }
        let now = Date().timeIntervalSince1970
        var routes = Routes()
        routes.add(rows, film: film, now: now, preferred: session.profile.value(film, "line") as? String ?? "",
            aliases: session.catalog.aliases)
        let index = Int(session.profile.position(film).number("ep"))
        guard let stream = routes.candidate(index, excluding: [], now: now), stream.score(now) >= 0 else { return }
        do { try await verifyPlaylist(stream) } catch { return }
        guard valid(), session.api?.token == api.token else { return }
        if home { homeBudget = max(0, homeBudget - 1) }
        let entry = AVPlayerItem(url: stream.url)
        entry.preferredForwardBufferDuration = 1
        let queue = AVQueuePlayer(items: [entry])
        queue.actionAtItemEnd = .pause
        queue.isMuted = true
        queue.allowsExternalPlayback = false
        preview = Preview(title: film.id, rows: rows, date: Date(), stream: stream, player: queue)
    }
    func reset() {
        homeBudget = 2
        discard()
    }
    func take(_ film: Film) -> Preview? {
        generation += 1
        guard let preview, preview.title == film.id, Date().timeIntervalSince(preview.date) < 60 else {
            discard()
            return nil
        }
        self.preview = nil
        return preview
    }
}

@MainActor @Observable final class Playback {
    private(set) var player = AVQueuePlayer()
    @ObservationIgnored private var preview: PlaybackPrimer.Preview?
    @ObservationIgnored private var visibleEpisodes = Set<Int>()
    @ObservationIgnored private var staged = [Int: (stream: Stream, asset: AVURLAsset, date: Date)]()
    @ObservationIgnored private var warming = [Int: Task<Void, Never>]()
    @ObservationIgnored private var checked = Set<URL>()
    @ObservationIgnored private var queued: (stream: Stream, item: AVPlayerItem)?
    @ObservationIgnored private var priming: Task<Void, Never>?
    init() {
        // Keep the current item until ended() has checked the autoplay preference.
        player.actionAtItemEnd = .pause
    }
    var routes = Routes()
    var episode = 0
    private(set) var videoItem: AVPlayerItem?
    var active: Stream?
    var busy = true
    private(set) var buffering = false
    private(set) var paused = false
    var error = ""
    var info: Object = [:]
    private var tried = Set<URL>()
    private var attempt: Task<Void, Never>?
    private var run = UUID()
    private var target = 0.0
    private var recovering = false
    private var started = false
    private(set) var finished = false
    // 0 disables the timer, -1 stops at the end of the current item.
    private(set) var sleepMode = 0
    @ObservationIgnored private var sleepTimer: Task<Void, Never>?
    func setSleep(_ mode: Int) {
        sleepTimer?.cancel()
        sleepTimer = nil
        sleepMode = mode
        guard mode > 0 else { return }
        sleepTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(mode * 60)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.pause()
            self.sleepMode = 0
        }
    }
    private var searching = true
    private var film: Film?
    private weak var session: Session?
    var choices: [Stream] { routes.groups[episode] ?? [] }
    var next: Int? {
        guard film?.series == true else { return nil }
        return routes.episodes.first { $0 > episode }
    }
    private var watchdog: Task<Void, Never>?
    private var prepared = false
    private var candidate: Stream? {
        routes.candidate(episode, excluding: tried, now: Date().timeIntervalSince1970)
    }
    var seconds: Double {
        let t = player.currentTime().seconds
        return t.isFinite && t > 0 ? t : target
    }
    func load(_ item: Film, app: Session, retry: Bool) async {
        guard let api = app.api else { return }
        let resume = retry && film?.id == item.id
        let previousEpisode = episode
        let previousTime = seconds
        stop()
        let owner = UUID()
        run = owner
        session = app
        film = item
        info = app.catalog.lookup(item).data
        routes = Routes()
        tried = []
        searching = true
        error = ""
        busy = true
        let pos = app.profile.position(item)
        episode = resume ? previousEpisode : Int(pos.number("ep"))
        recovering = resume
        target = resume ? previousTime : pos.number("time")
        let preferred = app.profile.value(item, "line") as? String ?? ""
        var params = ["q": String(item.name.prefix(60)), "year": item.year]
        if retry {
            params["refresh"] = "1"
        } else {
            let warm = app.primer.take(item)
            preview = warm
            routes.add(
                (warm?.rows ?? []) + app.cachedRoutes(item), film: item, now: Date().timeIntervalSince1970,
                preferred: preferred, aliases: app.catalog.aliases)
            // Start from memory without waiting for slower providers. Keep merging
            // the remaining options for this title until the search completes.
            if candidate != nil { choose() }
        }
        do {
            try await api.search(params) { batch in
                guard self.run == owner, !Task.isCancelled else { return }
                let rows = batch.items("routes")
                self.routes.add(
                    rows, film: item, now: Date().timeIntervalSince1970, preferred: preferred,
                    aliases: app.catalog.aliases)
                if self.active == nil && self.choices.contains(where: { $0.score(Date().timeIntervalSince1970) >= 0 }) {
                    self.choose()
                }
            }
        } catch Failure.expired { app.handle(Failure.expired, api) } catch {
            if Task.isCancelled || run != owner { return }
        }
        guard run == owner, !Task.isCancelled else { return }
        searching = false
        if active == nil {
            if !resume, choices.isEmpty, tried.isEmpty, let first = routes.episodes.first {
                episode = first
                target = 0
            }
            choose()
        }
    }
    func choose() {
        if let stream = candidate {
            start(stream)
        } else if !searching {
            busy = false
            error = "影片暂时无法播放"
        } else {
            busy = true
        }
    }
    func select(_ index: Int) {
        guard film != nil, session != nil else { return }
        if index == episode && !finished && active != nil { return }
        if sleepMode == -1 && index != episode { setSleep(0) }
        let at = index == episode && !finished ? seconds : 0
        save()
        tried = []
        recovering = at > 0
        episode = index
        target = at
        if candidate == nil { clear() }
        choose()
    }
    func prepareSeek() {
        if finished {
            finished = false
            monitor()
        }
    }
    func pause() {
        player.pause()
        // Acknowledge the tap immediately. KVO also handles system controls.
        guard player.currentItem != nil, !paused else { return }
        paused = true
        buffering = false
        save()
    }
    func resume(at speed: Float) {
        if finished {
            prepareSeek()
            player.seek(to: .zero, completionHandler: { _ in })
        }
        paused = false
        player.playImmediately(atRate: speed)
    }

    // Independent from the loading task, so a stalled playlist check or initial
    // seek is covered too. Only the current attempt may advance the queue.
    private func monitor() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var wait = PlaybackWait()
            var lastSave = Date()
            var waitingSince: Date?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, active != nil, !finished else { return }
                let waiting =
                    UIApplication.shared.applicationState == .active
                    && (!prepared || player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                if waiting {
                    if waitingSince == nil { waitingSince = Date() }
                } else {
                    waitingSince = nil
                }
                let delayed = started && waiting && Date().timeIntervalSince(waitingSince ?? Date()) >= 0.45
                if buffering != delayed { buffering = delayed }
                if started, player.timeControlStatus == .playing, session?.primer.allowed == true,
                    let item = player.currentItem, item.isPlaybackLikelyToKeepUp,
                    item.loadedTimeRanges.contains(where: {
                        let range = $0.timeRangeValue
                        let position = self.seconds
                        return range.start.seconds <= position && range.end.seconds >= position + 3
                    }) {
                    if film?.series == true && priming == nil { prepareNext(item) }
                    prepareVisible()
                }
                if delayed || session?.primer.allowed != true { cancelVisible() }
                if queued != nil && (session?.primer.allowed != true || delayed) {
                    if let queued { player.remove(queued.item) }
                    queued = nil
                    priming = nil
                }
                if player.timeControlStatus == .playing && Date().timeIntervalSince(lastSave) >= 10 {
                    save()
                    lastSave = Date()
                }
                if wait.expired(waiting: waiting, alternative: waiting && candidate != nil) {
                    failed()
                    return
                }
            }
        }
    }
    // Other choices need only a verified AVURLAsset. Cap concurrent requests
    // and retained assets independently of season length.
    func visibility(_ index: Int, visible: Bool) {
        if visible { visibleEpisodes.insert(index) } else { visibleEpisodes.remove(index) }
    }
    private func cancelVisible() {
        for task in warming.values { task.cancel() }
        warming.removeAll()
        for slot in staged.values { slot.asset.cancelLoading() }
        staged.removeAll()
    }
    private func prepareVisible() {
        guard !visibleEpisodes.isEmpty || !staged.isEmpty else { return }
        let now = Date()
        let order = preparationOrder(visibleEpisodes, current: episode, queued: next)
        for (index, slot) in staged where !order.contains(index) || now.timeIntervalSince(slot.date) > 300 {
            slot.asset.cancelLoading()
            staged[index] = nil
            warming[index]?.cancel()
            warming[index] = nil
        }
        for index in order where staged[index] == nil && warming[index] == nil {
            guard warming.count < 2, checked.count < 24 else { break }
            guard let stream = routes.candidate(index, excluding: [], now: now.timeIntervalSince1970),
                stream.score(now.timeIntervalSince1970) >= 0, checked.insert(stream.url).inserted else { continue }
            warming[index] = Task { [weak self] in
                defer { if !Task.isCancelled { self?.warming[index] = nil } }
                do {
                    try await verifyPlaylist(stream)
                    guard !Task.isCancelled, self?.session?.primer.allowed == true,
                        self?.visibleEpisodes.contains(index) == true else { return }
                    let asset = AVURLAsset(url: stream.url)
                    self?.staged[index] = (stream, asset, Date())
                    let playable = try await asset.load(.isPlayable)
                    if !playable && !Task.isCancelled { self?.staged[index] = nil }
                } catch {
                    if !Task.isCancelled { self?.staged[index] = nil }
                }
            }
        }
    }
    // Queue only the next eligible episode, after the current stream has buffered.
    // AVQueuePlayer can keep its decoder and output route when advancing.
    private func prepareNext(_ current: AVPlayerItem) {
        guard priming == nil, queued == nil, session?.primer.allowed == true,
            let next, let stream = routes.candidate(next, excluding: [], now: Date().timeIntervalSince1970),
            stream.score(Date().timeIntervalSince1970) >= 0 else { return }
        priming = Task { [weak self] in
            do { try await verifyPlaylist(stream) } catch { return }
            guard !Task.isCancelled, let self, player.currentItem === current, session?.primer.allowed == true,
                self.next == next, !buffering, !finished, player.timeControlStatus == .playing else { return }
            let item = AVPlayerItem(url: stream.url)
            item.preferredForwardBufferDuration = 2
            guard player.canInsert(item, after: current) else { return }
            queued = (stream, item)
            player.insert(item, after: current)
        }
    }
    private func start(_ stream: Stream) {
        guard let film, let app = session, let api = app.api else { return }
        let now = Date().timeIntervalSince1970
        let ahead = queued.flatMap { candidate -> AVPlayerItem? in
            guard target == 0, candidate.stream.matchesPrepared(stream, now: now),
                candidate.item.status != .failed, player.items().dropFirst().first === candidate.item
            else { return nil }
            return candidate.item
        }
        let ready = preview.flatMap { slot -> AVQueuePlayer? in
            guard slot.stream.matchesPrepared(stream, now: now), let item = slot.player.currentItem,
                item.status != .failed else { return nil }
            return slot.player
        }
        let asset = staged.removeValue(forKey: episode).flatMap { slot -> AVURLAsset? in
            guard slot.stream.matchesPrepared(stream, now: now), Date().timeIntervalSince(slot.date) < 300
            else { return nil }
            return slot.asset
        }
        warming.removeValue(forKey: episode)?.cancel()
        preview = nil
        clear(advance: ahead != nil)
        if let ready {
            ready.defaultRate = player.defaultRate
            ready.isMuted = player.isMuted
            ready.volume = player.volume
            player = ready
            player.allowsExternalPlayback = true
        }
        let preparedItem = ahead ?? ready?.currentItem
        active = stream
        tried.insert(stream.url)
        busy = true
        error = ""
        monitor()
        attempt = Task { [weak self] in
            do {
                if preparedItem == nil && asset == nil { try await verifyPlaylist(stream) }
                try Task.checkCancellation()
                guard let self else { return }
                let audio = AVAudioSession.sharedInstance()
                try? audio.setCategory(.playback, mode: .moviePlayback)
                try? audio.setActive(true)
                let item = preparedItem ?? AVPlayerItem(asset: asset ?? AVURLAsset(url: stream.url))
                item.preferredForwardBufferDuration = 2
                if preparedItem == nil { player.insert(item, after: nil) }
                videoItem = item
                let subtitles = AVPlayerMediaSelectionCriteria(
                    preferredLanguages: ["zh-Hans", "zh-Hant", "zh"], preferredMediaCharacteristics: nil)
                player.setMediaSelectionCriteria(subtitles, forMediaCharacteristic: .legible)
                // Coalesce notifications, not playback time. The watchdog still covers
                // an unresponsive playlist or seek independently of these events.
                let (events, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
                let status = item.observe(\.status, options: [.initial, .new]) { _, _ in _ = signal.yield(()) }
                let state = player.observe(\.timeControlStatus, options: [.new]) { _, _ in _ = signal.yield(()) }
                defer {
                    status.invalidate()
                    state.invalidate()
                    signal.finish()
                }
                for await _ in events {
                    guard !Task.isCancelled, player.currentItem === item else { return }
                    if item.status == .failed { throw URLError(.cannotDecodeContentData) }
                    if item.status == .readyToPlay && !prepared {
                        let offset = playbackOffset(target, duration: item.duration.seconds, recovering: recovering)
                        if offset > 0 {
                            let time = CMTime(seconds: offset, preferredTimescale: 600)
                            if recovering {
                                _ = await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                            } else {
                                _ = await player.seek(to: time)
                            }
                            try Task.checkCancellation()
                        }
                        prepared = true
                        if offset == 0 && !item.isPlaybackBufferEmpty && !item.loadedTimeRanges.isEmpty {
                            player.playImmediately(atRate: player.defaultRate)
                        } else {
                            player.play()
                        }
                    }
                    guard prepared else { continue }
                    let isPaused = player.timeControlStatus == .paused
                    if paused != isPaused {
                        paused = isPaused
                        if paused { save() }
                    }
                    if player.timeControlStatus == .playing {
                        if busy { busy = false }
                        if buffering { buffering = false }
                        if !started {
                            started = true
                            item.preferredForwardBufferDuration = 0
                            app.change(film, "recent", film.card)
                            let size = item.presentationSize
                            if size.width > 0 && size.height > 0 {
                                report(
                                    stream, api: api, event: "play", width: Int(size.width), height: Int(size.height))
                            }
                        }
                    } else if isPaused {
                        busy = false
                        buffering = false
                    }
                }
            } catch {
                if !Task.isCancelled { self?.failed() }
            }
        }
    }
    private func report(_ stream: Stream, api: Service, event: String, width: Int = 0, height: Int = 0) {
        let id = stream.health.text("id")
        if !id.isEmpty {
            Task {
                _ = try? await api.object("report", body: ["id": id, "event": event, "width": width, "height": height])
            }
        }
    }
    func failed() {
        guard let active, let api = session?.api else { return }
        report(active, api: api, event: "fail")
        if prepared { target = seconds }
        recovering = true
        save()
        clear()
        choose()
    }
    func ended() {
        guard let session, let film else { return }
        finished = true
        buffering = false
        let stopHere = sleepMode == -1
        if stopHere { setSleep(0) }
        if !stopHere, let next, session.prefs.flag("autoplay") { select(next) } else { session.change(film, "pos", NSNull()) }
    }
    func save() {
        guard started, !finished, let film, let session, session.api != nil, let item = player.currentItem else {
            return
        }
        let time = item.currentTime().seconds
        guard time.isFinite, time >= 1, time < 1e6 else { return }
        var value = ["time": Int(time), "ep": episode]
        let duration = item.duration.seconds
        if duration.isFinite && duration > time && duration < 1e6 { value["duration"] = Int(duration) }
        session.change(film, "pos", value)
    }
    private func clear(advance: Bool = false) {
        priming?.cancel()
        priming = nil
        queued = nil
        watchdog?.cancel()
        watchdog = nil
        prepared = false
        paused = false
        buffering = false
        attempt?.cancel()
        attempt = nil
        player.pause()
        if advance { player.advanceToNextItem() } else { player.removeAllItems() }
        videoItem = nil
        active = nil
        started = false
        finished = false
    }
    func stop() {
        setSleep(0)
        run = UUID()
        cancelVisible()
        checked.removeAll()
        preview = nil
        save()
        clear()
    }
}

private struct BufferingMark: View {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var spinning = false

    var body: some View {
        BrandMark().frame(width: 26, height: 24).padding(.leading, 2)
            .frame(width: 62, height: 62).glassPanel(32, interactive: false)
            .overlay {
                if !reduce {
                    Circle().trim(from: 0, to: 0.32)
                        .stroke(app.palette.gradient, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .padding(3).rotationEffect(.degrees(spinning ? 360 : 0))
                        .onAppear {
                            spinning = false
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spinning = true }
                        }
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("加载中")
    }
}

private extension AVPlayerItemVideoOutput {
    func bars(at time: CMTime) -> PictureBounds? {
        guard hasNewPixelBuffer(forItemTime: time),
              let buffer = copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil),
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let w = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let h = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        guard w >= 96, h >= 96 else { return nil }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        return PictureBounds.measure { x, y in
            Int(pixels[((2*y+1)*h/192)*stride + (2*x+1)*w/192])
        }
    }
}

private struct PictureScan: Equatable {
    let item: AVPlayerItem?
    let enabled: Bool
}

struct Watch: View {
    @Environment(Session.self) var app
    @Environment(\.scenePhase) var phase
    let film: Film
    @State private var model = Playback()
    @State private var retry = 0
    @State private var expanded = false
    @State private var mode = PictureMode.auto
    @State private var bounds = PictureBounds()
    @State private var sourceRatio = 0.0
    private var pictureKey: String {
        "picture." + SHA256.hash(data: Data((app.user.text("id") + "|" + film.name + "|" + film.year).utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    private var fill: Bool { mode == .cover }
    private var scan: PictureScan {
        PictureScan(item: model.videoItem, enabled: full && mode != .original && phase == .active)
    }
    @MainActor private func sample(_ request: PictureScan) async {
        guard !Task.isCancelled else { return }
        bounds = PictureBounds()
        sourceRatio = 0
        guard request.enabled, let item = request.item else { return }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        item.add(output)
        defer { item.remove(output) }
        var tracker = PictureTracker()
        var samples = 0
        while !Task.isCancelled && model.player.currentItem === item {
            let size = item.presentationSize
            if size.height > 0 {
                let ratio = Double(size.width / size.height)
                if sourceRatio != ratio {
                    sourceRatio = ratio
                    bounds = PictureBounds()
                    tracker = PictureTracker()
                    samples = 0
                }
            }
            do { try await Task.sleep(for: .milliseconds(samples < 6 ? 450 : 1500)) }
            catch { return }
            guard !Task.isCancelled, request == scan else { return }
            if model.player.timeControlStatus != .playing { continue }
            tracker.observe(output.bars(at: item.currentTime()))
            samples += 1
            if bounds != tracker.bounds {
                withAnimation(.easeInOut(duration: 0.25)) { bounds = tracker.bounds }
                samples = 0
            }
        }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cinema = false
    @State private var visible = true
    @State private var related = [Film]()
    @GestureState private var offset: CGFloat = 0
    @Binding var full: Bool
    @State private var window = PlaybackWindow()
    @State private var restorePortrait = false
    @State private var rotatingToLandscape: Bool?

    private func switchMode(_ enabled: Bool) {
        guard full != enabled, rotatingToLandscape == nil else { return }
        let scene = window.scene
        if enabled {
            restorePortrait = UIDevice.current.userInterfaceIdiom == .phone &&
                scene?.interfaceOrientation.isPortrait == true
        }
        let rotate = restorePortrait && scene?.interfaceOrientation.isLandscape == !enabled
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = rotate || reduceMotion
        if !transaction.disablesAnimations { transaction.animation = .easeOut(duration: 0.2) }
        withTransaction(transaction) {
            visible = true
            if rotate { rotatingToLandscape = enabled }
            // On exit keep the video full size until the portrait layout arrives.
            if enabled || !rotate { full = enabled }
        }
        if !enabled { restorePortrait = false }
        if rotate {
            scene?.requestGeometryUpdate(.iOS(interfaceOrientations: enabled ? .landscape : .portrait)) { _ in
                Task { @MainActor in finishRotation(enabled) }
            }
        }
    }

    private func finishRotation(_ target: Bool) {
        guard rotatingToLandscape == target else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            full = target
            rotatingToLandscape = nil
            visible = true
        }
    }

    private var identity: some View {
        let saved = app.profile.saved(film)
        return HStack(spacing: 12) {
            Artwork(film: film).frame(width: 58, height: 87).clipShape(RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 6) {
                Text(film.name).font(.system(size: 24, weight: .semibold, design: .serif)).frame(minHeight: 28)
                    .lineLimit(2)
                FilmMetadata(facts: [film.year, film.kind, model.info.text("duration")],
                             genre: model.info.text("genre"))
                    .foregroundStyle(.white.opacity(0.66)).font(.system(size: 12)).frame(minHeight: 19)
            }
            Spacer(minLength: 0)
            Button {
                app.favorite(film)
            } label: {
                Image(systemName: saved ? "heart.fill" : "heart").font(.system(size: 19))
                    .foregroundStyle(saved ? app.palette.accent : .white)
                    .frame(width: 46, height: 46).glassPanel().contentShape(Rectangle())
            }.accessibilityLabel(saved ? "取消收藏" : "收藏")
        }
    }
    private var synopsis: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.info.text("description")).lineLimit(expanded ? nil : 2).lineSpacing(7).font(.system(size: 14))
                .frame(minHeight: 50).foregroundStyle(.white.opacity(0.79))
            if expanded {
                FilmCredits(info: model.info).padding(.vertical, 10)
            }
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(expanded ? "收起详情" : "展开详情")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10))
                }
                .compactAction(app.palette.light)
            }
        }.padding(.top, 13)
    }
    private var info: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    if !model.info.text("description").isEmpty { synopsis }
                    if !model.routes.episodes.isEmpty {
                        Episodes(model: model, series: film.series)
                    } else if !model.error.isEmpty {
                        Text("暂无可用播放内容").font(.subheadline)
                            .foregroundStyle(.secondary).padding(.top, 20)
                    }
                }.padding(20).padding(.bottom, 10)
                Rail(title: "更多推荐", items: related)
            }.padding(.bottom, 100)
        }
    }
    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let edges = full ? geo.safeAreaInsets : EdgeInsets()
            let reserve: CGFloat = !full && model.error.isEmpty ? 44 : 0
            let inline = min(geo.size.width * 9 / 16, geo.size.height * 0.62)
            // Leave room for the compact synopsis action above the floating phone dock.
            let cinemaLimit = !landscape && geo.size.width < 791 && !model.info.text("description").isEmpty
                ? max(inline + reserve, geo.size.height - 306) : geo.size.height
            let cinemaHeight = min(geo.size.height * 0.674, cinemaLimit) - reserve
            let height = full ? geo.size.height : cinema ? cinemaHeight : inline
            VStack(spacing: 0) {
                ZStack {
                    let ratio = (geo.size.width + edges.leading + edges.trailing) / max(1, height + edges.top + edges.bottom)
                    let zoom = bounds.zoom(source: sourceRatio, screen: Double(ratio), cover: fill)
                    PlayerSurface(fill: full && fill && sourceRatio == 0, player: model.player, window: window)
                        .scaleEffect(full && mode != .original ? CGFloat(zoom) : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                    if model.busy || !model.error.isEmpty {
                        Artwork(film: film, wide: true, large: true)
                            .overlay(LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0.64)],
                                startPoint: .top, endPoint: .bottom))
                    }
                    if model.error.isEmpty && (model.busy || (model.buffering && !visible)) {
                        BufferingMark().allowsHitTesting(false)
                    }
                    if !model.error.isEmpty {
                        VStack(spacing: 12) {
                            Text(model.error).font(.subheadline).multilineTextAlignment(.center)
                            Button {
                                retry += 1
                            } label: {
                                Label("重新播放", systemImage: "arrow.clockwise").font(.system(size: 14, weight: .medium))
                                    .padding(.horizontal, 18).frame(height: 44).glassPanel()
                            }
                        }.padding(.horizontal, 46)
                    }
                }
                // Only the video extends below the sensor and home indicator.
                // Showing controls must not resize or move the player layer.
                .frame(width: geo.size.width + edges.leading + edges.trailing,
                       height: max(1, height + edges.top + edges.bottom))
                .clipped()
                .padding(EdgeInsets(top: -edges.top, leading: -edges.leading,
                                    bottom: -edges.bottom, trailing: -edges.trailing))
                .padding(.bottom, reserve)
                .overlay {
                    if model.error.isEmpty {
                        Transport(model: model, film: film, mode: $mode, cinema: $cinema,
                            full: Binding(get: { full }, set: switchMode),
                            visible: $visible, landscape: landscape, edges: edges)
                            .opacity(rotatingToLandscape == nil ? 1 : 0)
                            .allowsHitTesting(rotatingToLandscape == nil)
                            .accessibilityHidden(rotatingToLandscape != nil)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if !model.error.isEmpty {
                        Button {
                            if full { switchMode(false) } else if cinema { cinema = false } else { app.playing = nil }
                        } label: {
                            Image(systemName: "chevron.left").frame(width: 48, height: 48).contentShape(Rectangle())
                        }.accessibilityLabel("返回")
                    }
                }
                if !full { info }
            }.frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .onChange(of: landscape) { _, wide in
                finishRotation(wide)
            }
        }
        .background {
            if full { Color.black.ignoresSafeArea() } else { CinemaLight() }
        }
        .onAppear {
            mode = PictureMode(rawValue: UserDefaults.standard.string(forKey: pictureKey) ?? "") ?? .auto
        }
        .onChange(of: mode) { _, new in
            UserDefaults.standard.set(new.rawValue, forKey: pictureKey)
        }
        .task(id: scan) { await sample(scan) }
        .task(id: rotatingToLandscape) {
            guard let target = rotatingToLandscape else { return }
            // A system orientation restriction must never leave controls hidden.
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            finishRotation(target)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: cinema)
        .statusBarHidden(full)
        .persistentSystemOverlays(full ? .hidden : .automatic)
        .offset(x: offset)
        .overlay(alignment: .leading) {
            if !full {
                Color.clear.frame(width: 18).contentShape(Rectangle()).gesture(
                    DragGesture(minimumDistance: 15).updating($offset) { value, state, _ in
                        if value.translation.width > abs(value.translation.height) { state = value.translation.width }
                    }.onEnded { value in
                        if value.translation.width > 70 && value.translation.width > abs(value.translation.height) {
                            app.playing = nil
                        }
                    })
                    .padding(.top, 60)
            }
        }
        .task(id: app.catalog.revision) {
            let source = app.catalog
            let item = film
            let rows = await Task.detached(priority: .utility) { source.related(item) }.value
            guard !Task.isCancelled else { return }
            related = rows
        }
        .task(id: retry) { await model.load(film, app: app, retry: retry > 0) }
        .task {
            if let details = try? await app.api?.object("details", query: ["name": film.name, "year": film.year]) {
                model.info.merge(details) { _, new in new }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            if let item = note.object as? AVPlayerItem, item === model.player.currentItem { model.ended() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { note in
            if let item = note.object as? AVPlayerItem, item === model.player.currentItem { model.failed() }
        }
        .onChange(of: phase) { _, new in if new != .active { model.save() } }
        .onDisappear {
            if restorePortrait { window.scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
            model.stop()
        }
    }
}

struct Episodes: View {
    @Environment(Session.self) var app
    let model: Playback
    let series: Bool
    @State private var expanded = false
    @State private var cut = ""
    var body: some View {
        let routes = model.routes
        let editions = routes.editions
        let selected = cut.isEmpty ? routes.issues[model.episode]?.edition ?? editions.first ?? "" : cut
        let items = routes.episodes.filter { routes.issues[$0]?.edition ?? "" == selected }
        let index = items.firstIndex(of: model.episode) ?? 0
        let first = expanded || index < 8 ? 0 : min(index - 3, max(0, items.count - 8))
        let visible = Array(items.dropFirst(first).prefix(expanded ? items.count : 8))
        HStack(spacing: 9) {
            Text(series ? "选集" : editions.isEmpty ? "播放内容" : "选期").font(.system(size: 17, weight: .bold))
            if routes.episodes.count > 1, let label = model.active?.label ?? routes.groups[model.episode]?.first?.label {
                Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
            if let next = model.next {
                Button { model.select(next) } label: {
                    Label("下一集", systemImage: "forward.end.fill")
                        .compactAction(app.palette.light)
                }
            }
        }.frame(minHeight: 44).padding(.top, 8).padding(.bottom, 6)
        if editions.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(editions, id: \.self) { edition in
                        Button {
                            cut = edition
                            expanded = false
                        } label: {
                            Text(edition).padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                        }
                            .foregroundStyle(edition == selected ? app.palette.light : .white)
                            .overlay(alignment: .bottom) {
                                if edition == selected { app.palette.accent.frame(height: 1) }
                            }
                    }
                }
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: editions.isEmpty ? 72 : 105), spacing: 7)], spacing: 7) {
            ForEach(visible, id: \.self) { ep in
                let activeLabel = ep == model.episode ? model.active?.label : nil
                let title = routes.issues[ep]?.name ?? activeLabel ?? routes.groups[ep]?.first?.label ?? ""
                let fallback = series ? "第\(ep + 1)集" : items.count == 1 ? "正片" : String(ep + 1)
                Button { model.select(ep) } label: {
                    Text(title.isEmpty ? fallback : title)
                        .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, minHeight: 44)
                        .chip(ep == model.episode ? app.palette.light : nil).contentShape(Rectangle())
                }
                    .accessibilityAddTraits(ep == model.episode ? .isSelected : [])
                    .modifier(EpisodeVisibility(model: model, index: ep))
            }
        }
        if items.count > 8 {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    let unit = series ? "集" : editions.isEmpty ? "项" : "期"
                    Text(expanded ? "收起" : "展开全部（共 \(items.count) \(unit)）")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }.compactAction(app.palette.light)
            }.frame(maxWidth: .infinity).padding(.top, 6)
        }
    }
}

private struct EpisodeVisibility: ViewModifier {
    let model: Playback
    let index: Int
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollVisibilityChange(threshold: 0.35) { model.visibility(index, visible: $0) }
                .onDisappear { model.visibility(index, visible: false) }
        } else {
            content.onAppear { model.visibility(index, visible: true) }
                .onDisappear { model.visibility(index, visible: false) }
        }
    }
}
