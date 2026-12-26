import AVKit
import SwiftUI

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = .white
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct Transport: View {
    @Environment(Session.self) var app
    let model: Playback
    let film: Film
    @Binding var cinema: Bool
    @Binding var full: Bool
    @State private var visible = true
    @State private var hideAt = Date.distantFuture
    @State private var observer: (AVPlayer, Any)?
    @State private var buffered = 0.0
    @State private var pending: UUID?
    @State private var feedback = ""
    @State private var feedbackID = 0
    @GestureState private var preview: Double? = nil
    private var paused: Bool { model.paused || model.finished }
    @State private var time = 0.0
    @State private var duration = 0.0
    @State private var speed: Float = 1
    @State private var muted = false
    @State private var audio: AVMediaSelectionGroup?
    @State private var subtitles: AVMediaSelectionGroup?
    @State private var nearEnd = false
    private var player: AVPlayer { model.player }
    private var controls: Bool { visible || paused || preview != nil || model.busy || !model.error.isEmpty }
    private func show(_ delay: TimeInterval = 4) {
        visible = true
        hideAt = Date().addingTimeInterval(delay)
    }
    private func toggle() {
        guard player.currentItem != nil, !model.busy else { return }
        if player.timeControlStatus == .paused {
            model.resume(at: speed)
        } else {
            player.pause()
        }
        show()
    }
    private func seek(_ position: Double) {
        guard !model.busy, duration > 0, position.isFinite else { return }
        let target = min(duration, max(0, position))
        let id = UUID()
        pending = id
        time = target
        model.prepareSeek()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { _ in
            Task { @MainActor in
                guard pending == id else { return }
                pending = nil
                update()
            }
        }
        show()
    }
    private func jump(_ delta: Double) {
        guard duration > 0, preview == nil, !model.busy else { return }
        let origin = pending == nil ? player.currentTime().seconds : time
        guard origin.isFinite else { return }
        seek(origin + delta)
        feedback = delta < 0 ? "−10 秒" : "+10 秒"
        feedbackID += 1
    }
    private func update() {
        guard let item = player.currentItem, item.status == .readyToPlay, pending == nil else { return }
        let position = player.currentTime().seconds
        guard position.isFinite else { return }
        let length = item.duration.seconds
        let ending = length.isFinite && length > 0 && position >= length - min(length * 0.05, 15)
        if nearEnd != ending { nearEnd = ending }
        guard preview == nil, controls else { return }
        let total = length.isFinite ? max(0, length) : 0
        if duration != total { duration = total }
        time = max(0, position)
        let end = item.loadedTimeRanges.lazy.map { $0.timeRangeValue }.first {
            $0.start.seconds <= position && position <= $0.end.seconds
        }?.end.seconds ?? 0
        if end.isFinite && buffered != end { buffered = end }
    }
    private var timeline: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let current = preview ?? time
            let progress = CGFloat(min(1, max(0, current / max(duration, 1))))
            let played = width * progress
            let fill = width * CGFloat(min(1, max(0, buffered / max(duration, 1))))
            let height: CGFloat = preview == nil ? 4 : 7
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.24)).frame(height: height)
                Capsule().fill(.white.opacity(0.46)).frame(width: fill, height: height)
                Capsule().fill(app.palette.gradient).frame(width: played, height: height)
                Circle().fill(.white).frame(width: 12, height: 12).shadow(radius: 3)
                    .scaleEffect(preview == nil ? 1 : 1.35)
                    .offset(x: min(width - 12, max(0, played - 6)))
                if preview != nil {
                    Text(playbackClock(current)).font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .frame(width: 92, height: 34).background(.black.opacity(0.56), in: Capsule())
                        .glassPanel(17, interactive: false)
                        .offset(x: min(width - 92, max(0, played - 46)), y: -32)
                }
            }
            .frame(width: width, height: geo.size.height).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($preview) { value, target, _ in
                    target = playbackTarget(Double(value.location.x / width), duration: duration)
                }.onEnded { value in
                    seek(playbackTarget(Double(value.location.x / width), duration: duration))
                })
        }.frame(height: 30)
            .accessibilityElement(children: .ignore).accessibilityLabel("播放进度")
            .accessibilityValue(playbackClock(preview ?? time) + " / " + playbackClock(duration))
            .accessibilityAdjustableAction { jump($0 == .increment ? 10 : -10) }
    }
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                forTap(-10)
                forTap(10)
            }
            if controls {
                VStack(spacing: 0) {
                    top
                    Spacer(minLength: 0)
                    if !model.busy { bottom }
                }
                if !model.busy && !model.buffering && preview == nil && model.error.isEmpty {
                    HStack(spacing: 30) {
                        Button {
                            jump(-10)
                        } label: {
                            Image(systemName: "gobackward.10").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("后退 10 秒").keyboardShortcut(.leftArrow, modifiers: [])
                        Button(action: toggle) {
                            Image(systemName: model.finished ? "arrow.counterclockwise" : paused ? "play.fill" : "pause.fill")
                                .frame(width: 52, height: 52).glassPanel(tint: app.palette.accent.opacity(0.16))
                        }.accessibilityLabel(model.finished ? "重播" : paused ? "播放" : "暂停")
                            .keyboardShortcut(.space, modifiers: [])
                        if nearEnd, let next = model.next {
                            Button { model.select(next) } label: {
                                Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                            }.accessibilityLabel("下一集")
                        } else {
                            Button { jump(10) } label: {
                                Image(systemName: "goforward.10").frame(width: 44, height: 44)
                            }.accessibilityLabel("快进 10 秒").keyboardShortcut(.rightArrow, modifiers: [])
                        }
                    }.font(.title2).shadow(radius: 4)
                }
            }
            if !feedback.isEmpty && preview == nil {
                Text(feedback).font(.caption.bold().monospacedDigit()).padding(.horizontal, 14).frame(height: 30)
                    .background(.black.opacity(0.62), in: Capsule()).allowsHitTesting(false)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, full ? 60 : 14)
            }
            if !controls && nearEnd, let next = model.next {
                Button("下一集") { model.select(next) }.padding(10).glassPanel(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.bottom, 10).padding(.trailing, 12)
            }
        }
        .foregroundStyle(.white).buttonStyle(.plain)
        .task(id: model.active?.url) {
            show(2)
            audio = nil
            subtitles = nil
            duration = 0
            time = 0
            nearEnd = false
            pending = nil
            feedback = ""
            buffered = 0
            update()
        }
        .task(id: model.busy) {
            guard !model.busy, let item = player.currentItem else { return }
            show(2)
            update()
            let a = try? await item.asset.loadMediaSelectionGroup(for: .audible)
            let s = try? await item.asset.loadMediaSelectionGroup(for: .legible)
            guard !Task.isCancelled, item === player.currentItem else { return }
            audio = a
            subtitles = s
        }
        .onChange(of: ObjectIdentifier(player), initial: true) { _, _ in
            if let observer { observer.0.removeTimeObserver(observer.1) }
            let owner = player
            let token = owner.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.4, preferredTimescale: 600), queue: .main
            ) { _ in MainActor.assumeIsolated { update() } }
            observer = (owner, token)
        }
        .onDisappear {
            if let observer { observer.0.removeTimeObserver(observer.1) }
            observer = nil
        }
        .onChange(of: paused) { _, _ in show(2); update() }
        .onChange(of: visible) { _, shown in if shown { update() } }
        .task(id: hideAt) {
            guard hideAt != .distantFuture else { return }
            do { try await Task.sleep(for: .seconds(max(0, hideAt.timeIntervalSinceNow))) } catch { return }
            if !paused { visible = false }
        }
        .task(id: feedbackID) {
            guard !feedback.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            feedback = ""
        }
    }
    func forTap(_ seconds: Double) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { jump(seconds) }
            .onTapGesture { if visible { visible = false } else { show() } }
    }
    var top: some View {
        HStack(spacing: 8) {
            Button {
                if full { full = false } else if cinema { cinema = false } else { app.playing = nil }
            } label: {
                Image(systemName: "chevron.left").frame(width: 45, height: 45).glassPanel()
            }.accessibilityLabel("返回")
            if full {
                let episode = model.routes.episodes.count > 1 ? model.active?.label : nil
                Text([film.name, episode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.bold()).lineLimit(1)
            }
            Spacer()
            if !full {
                Button {
                    cinema.toggle()
                } label: {
                    Image(systemName: cinema ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                        .frame(width: 45, height: 45).glassPanel()
                }.accessibilityLabel(cinema ? "退出影院模式" : "影院模式")
            }
            AirPlayButton().frame(width: 45, height: 45).glassPanel()
        }.padding(.horizontal, 12).padding(.top, 10).background(
            LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom))
    }
    var bottom: some View {
        VStack(spacing: 0) {
            if duration > 0 && !model.busy {
                timeline
            }
            HStack(spacing: 0) {
                Text(duration > 0 ? playbackClock(preview ?? time) + " / " + playbackClock(duration) : "").font(.caption.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if (audio?.options.count ?? 0) > 1 || subtitles?.options.isEmpty == false {
                    Menu {
                        if let audio, audio.options.count > 1 { tracks("音轨", audio) }
                        if let subtitles { tracks("字幕", subtitles) }
                    } label: {
                        Image(systemName: "captions.bubble").frame(width: 40, height: 44)
                    }.accessibilityLabel("音轨与字幕")
                }
                Button {
                    muted.toggle()
                    player.isMuted = muted
                    show()
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 40, height: 44)
                }
                .accessibilityLabel(muted ? "取消静音" : "静音").keyboardShortcut("m", modifiers: [])
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
                        Button {
                            speed = rate
                            player.defaultRate = rate
                            if player.rate > 0 { player.rate = rate }
                            show()
                        } label: {
                            let text = String(format: "%g×", rate)
                            if rate == speed { Label(text, systemImage: "checkmark") } else { Text(text) }
                        }
                    }
                } label: {
                    Text(String(format: "%g×", speed)).font(.footnote.bold()).frame(width: 44, height: 44)
                        .foregroundStyle(speed == 1 ? .white : app.palette.light)
                }.accessibilityLabel("播放速度").accessibilityValue(String(format: "%g 倍", speed))
                Button {
                    full.toggle()
                    show()
                } label: {
                    Image(
                        systemName: full ? "arrow.down.right.and.arrow.up.left" : "viewfinder"
                    ).frame(width: 44, height: 44)
                }
                .contextMenu { if !full { Button(cinema ? "退出影院模式" : "影院模式") { cinema.toggle() } } }
                .keyboardShortcut("f", modifiers: []).accessibilityLabel(full ? "退出全屏" : "全屏")
            }
        }.padding(.horizontal, 12).background(
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
    }
    func tracks(_ title: String, _ group: AVMediaSelectionGroup) -> some View {
        Section(title) {
            if group.allowsEmptySelection {
                Button("关闭") {
                    player.currentItem?.select(nil, in: group)
                    show()
                }
            }
            ForEach(group.options.indices, id: \.self) { index in
                let option = group.options[index]
                Button {
                    player.currentItem?.select(option, in: group)
                    show()
                } label: {
                    if player.currentItem?.currentMediaSelection.selectedMediaOption(in: group) == option {
                        Label(option.displayName, systemImage: "checkmark")
                    } else { Text(option.displayName) }
                }
            }
        }
    }
}
