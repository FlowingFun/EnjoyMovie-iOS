import AVKit
import CryptoKit
import SwiftUI

struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.showsPlaybackControls = false
        view.player = player
        view.allowsPictureInPicturePlayback = true
        view.canStartPictureInPictureAutomaticallyFromInline = true
        return view
    }
    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {}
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

@MainActor @Observable final class Playback {
    let player = AVPlayer()
    var routes = Routes()
    var episode = 0
    var active: Stream?
    var busy = true
    var error = ""
    var info: Object = [:]
    private var tried = Set<URL>()
    private var attempt: Task<Void, Never>?
    private var run = UUID()
    private var target = 0.0
    private var started = false
    private var finished = false
    private var searching = true
    private var film: Film?
    private weak var session: Session?
    var choices: [Stream] { routes.groups[episode] ?? [] }
    var next: Int? {
        guard film?.series == true else { return nil }
        return routes.episodes.first { $0 > episode }
    }
    var visibleLines: [Stream] {
        var shown = Array(choices.prefix(3))
        if let active, !shown.contains(where: { $0.id == active.id }), !shown.isEmpty {
            shown[shown.count - 1] = active
        }
        return shown
    }
    var seconds: Double {
        let t = player.currentTime().seconds
        return t.isFinite && t > 0 ? t : target
    }
    func load(_ item: Film, app: Session, retry: Bool) async {
        guard let api = app.api else { return }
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
        episode = Int(pos.number("ep"))
        target = pos.number("time")
        let preferred = app.profile.value(item, "line") as? String ?? ""
        var params = ["q": String(item.name.prefix(60)), "year": item.year]
        if retry {
            params["refresh"] = "1"
        } else {
            routes.add(
                app.cachedRoutes(item), film: item, now: Date().timeIntervalSince1970,
                preferred: preferred, aliases: app.catalog.aliases)
            if !choices.isEmpty {
                searching = false
                choose()
                return
            }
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
            if !Task.isCancelled && active == nil { self.error = "暂时无法获取线路" }
        }
        guard run == owner, !Task.isCancelled else { return }
        searching = false
        if active == nil {
            if choices.isEmpty, let first = routes.episodes.first {
                episode = first
                target = 0
            }
            choose()
        }
    }
    func choose() {
        if let stream = choices.first(where: { !tried.contains($0.url) }) {
            start(stream)
        } else if !searching {
            busy = false
            if error.isEmpty { error = "暂无可播放线路" }
        }
    }
    func select(_ index: Int, line: Stream? = nil) {
        guard let film, let session else { return }
        let at = index == episode ? seconds : 0
        save()
        clear()
        tried = []
        episode = index
        target = at
        if let line {
            session.change(film, "line", line.preference)
            start(line)
        } else {
            choose()
        }
    }
    private func start(_ stream: Stream) {
        guard let film, let app = session, let api = app.api else { return }
        clear()
        active = stream
        tried.insert(stream.url)
        busy = true
        error = ""
        attempt = Task { [weak self] in
            do {
                try await verifyPlaylist(stream)
                try Task.checkCancellation()
                guard let self else { return }
                let audio = AVAudioSession.sharedInstance()
                try? audio.setCategory(.playback, mode: .moviePlayback)
                try? audio.setActive(true)
                let item = AVPlayerItem(url: stream.url)
                player.replaceCurrentItem(with: item)
                let subtitles = AVPlayerMediaSelectionCriteria(
                    preferredLanguages: ["zh-Hans", "zh-Hant", "zh"], preferredMediaCharacteristics: nil)
                player.setMediaSelectionCriteria(subtitles, forMediaCharacteristic: .legible)
                var waiting = 0
                var lastSave = Date()
                var prepared = false
                while !Task.isCancelled {
                    if item.status == .failed { throw URLError(.cannotDecodeContentData) }
                    if item.status == .readyToPlay && !prepared {
                        prepared = true
                        if target > 0 && (!item.duration.seconds.isFinite || target < item.duration.seconds - 10) {
                            _ = await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                            try Task.checkCancellation()
                        }
                        player.play()
                    }
                    if player.timeControlStatus == .playing {
                        waiting = 0
                        busy = false
                        if !started {
                            started = true
                            app.change(film, "recent", film.card)
                            let size = item.presentationSize
                            if size.width > 0 && size.height > 0 {
                                report(
                                    stream, api: api, event: "play", width: Int(size.width), height: Int(size.height))
                            }
                        }
                        if Date().timeIntervalSince(lastSave) > 10 {
                            save()
                            lastSave = Date()
                        }
                    } else if !finished && (!prepared || player.timeControlStatus == .waitingToPlayAtSpecifiedRate) {
                        waiting += 1
                        if waiting > 32 { throw URLError(.timedOut) }
                    } else {
                        waiting = 0
                        busy = false
                    }
                    try await Task.sleep(for: .milliseconds(500))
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
        target = seconds
        clear()
        choose()
    }
    func ended() {
        guard let session, let film else { return }
        finished = true
        if let next, session.prefs.flag("autoplay") { select(next) } else { session.change(film, "pos", NSNull()) }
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
    private func clear() {
        attempt?.cancel()
        attempt = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        active = nil
        started = false
        finished = false
    }
    func stop() {
        run = UUID()
        save()
        clear()
    }
}

struct Watch: View {
    @Environment(Session.self) var app
    @Environment(\.scenePhase) var phase
    let film: Film
    @State private var model = Playback()
    @State private var retry = 0
    @State private var expanded = false
    @State private var cinema = false
    @GestureState private var offset: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ZStack {
                    PlayerSurface(player: model.player)
                    if model.busy || !model.error.isEmpty {
                        Artwork(film: film, wide: true, large: true).overlay(.black.opacity(0.45))
                        if model.busy { ProgressView().controlSize(.large) }
                    }
                    if !model.error.isEmpty {
                        VStack {
                            Text(model.error)
                            Button("重新查找线路") { retry += 1 }
                        }
                    }
                }.frame(height: cinema ? geo.size.height : min(geo.size.width * 9 / 16, geo.size.height * 0.62))
                    .overlay {
                        if model.error.isEmpty { Transport(model: model, film: film, cinema: $cinema) }
                    }
                    .overlay(alignment: .topLeading) {
                        if !model.error.isEmpty {
                            Button {
                                app.playing = nil
                            } label: {
                                Image(systemName: "chevron.left").frame(width: 48, height: 48)
                            }
                        }
                    }
                if !cinema {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 17) {
                            HStack {
                                Text(film.name).font(.title2.bold())
                                Spacer()
                                if let next = model.next { Button("下一集") { model.select(next) } }
                                Button {
                                    app.favorite(film)
                                } label: {
                                    Image(systemName: app.profile.saved(film) ? "heart.fill" : "heart").font(.title2)
                                }.accessibilityLabel("收藏")
                            }
                            Text([film.year, film.kind, model.info.text("genre")].joined(separator: " · "))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack {
                                    ForEach(Array(model.visibleLines.enumerated()), id: \.element.id) { i, stream in
                                        Button("线路" + ["一", "二", "三"][i]) {
                                            model.select(model.episode, line: stream)
                                        }
                                        .padding(11).glassPanel(10).foregroundStyle(
                                            stream.id == model.active?.id ? app.palette.light : .white)
                                    }
                                }
                            }
                            if !model.info.text("description").isEmpty {
                                Text(model.info.text("description")).lineLimit(expanded ? nil : 2).lineSpacing(6)
                                Button(expanded ? "收起详情" : "展开详情") { expanded.toggle() }
                            }
                            if model.routes.episodes.count > 1 || film.series {
                                Episodes(model: model, series: film.series)
                            }
                        }.font(.subheadline).padding(20)
                        Rail(title: "更多推荐", items: app.catalog.suggested([film], kind: film.kind))
                    }
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.base.ignoresSafeArea())
        .statusBarHidden(cinema)
        .offset(x: offset)
        .overlay(alignment: .leading) {
            if !cinema {
                Color.clear.frame(width: 18).contentShape(Rectangle()).gesture(
                    DragGesture(minimumDistance: 15).updating($offset) { value, state, _ in
                        if value.translation.width > abs(value.translation.height) { state = value.translation.width }
                    }.onEnded { value in
                        if value.translation.width > 70 && value.translation.width > abs(value.translation.height) {
                            app.playing = nil
                        }
                    })
            }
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
        .onDisappear { model.stop() }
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
        let first = expanded ? 0 : max(0, index - 7)
        let visible = Array(items.dropFirst(first).prefix(expanded ? items.count : 8))
        Text(series ? "选集" : editions.isEmpty ? "播放内容" : "选期").font(.headline)
        if editions.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(editions, id: \.self) { edition in
                        Button(edition) {
                            cut = edition
                            expanded = false
                        }.padding(8)
                            .foregroundStyle(edition == selected ? app.palette.light : .white)
                            .overlay(alignment: .bottom) {
                                if edition == selected { app.palette.accent.frame(height: 1) }
                            }
                    }
                }
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: editions.isEmpty ? 64 : 105))]) {
            ForEach(visible, id: \.self) { ep in
                let title = routes.issues[ep]?.name ?? routes.groups[ep]?.first?.label ?? String(ep + 1)
                Button(title.isEmpty ? String(ep + 1) : title) { model.select(ep) }
                    .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, minHeight: 44).glassPanel(8)
                    .foregroundStyle(ep == model.episode ? app.palette.light : .white)
            }
        }
        if items.count > 8 {
            Button(expanded ? "收起" : "展开全部（\(items.count)）") { expanded.toggle() }.frame(maxWidth: .infinity)
        }
    }
}
