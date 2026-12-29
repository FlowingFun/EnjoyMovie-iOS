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
    @Binding var mode: PictureMode
    @Binding var cinema: Bool
    @Binding var full: Bool
    @Binding var visible: Bool
    let landscape: Bool
    let edges: EdgeInsets
    // The video extends under the sensor and home indicator. Extend only
    // noninteractive shading to its edges, keeping tap targets in the safe area.
    private var overhang: EdgeInsets {
        EdgeInsets(top: -edges.top, leading: -edges.leading,
                   bottom: -edges.bottom, trailing: -edges.trailing)
    }
    @AppStorage("skipSeconds") private var step = 10
    private var skip: Double { Double(step) }
    @State private var hideAt = Date.distantFuture
    @State private var observer: (AVPlayer, Any)?
    @State private var buffered = 0.0
    @State private var pending: UUID?
    @State private var locked = false
    @State private var dim = 0.0
    @State private var boostOwner: AVPlayer?
    @State private var slideOrigin: Double?
    @State private var slideTarget: Double?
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
    private var controls: Bool { !locked && (visible || (!full && paused) || preview != nil || model.busy || !model.error.isEmpty) }
    private func show(_ delay: TimeInterval = 4) {
        visible = true
        hideAt = Date().addingTimeInterval(delay)
    }
    private func toggle() {
        guard player.currentItem != nil, !model.busy else { return }
        if model.finished || player.timeControlStatus == .paused {
            model.resume(at: speed)
        } else {
            model.pause()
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
        // The default tolerance can snap a forward skip back to the previous
        // keyframe, even the start of the movie on sparse-keyframe sources.
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: tolerance, toleranceAfter: tolerance) { _ in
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
        feedback = (delta < 0 ? "−" : "+") + "\(Int(abs(delta))) 秒"
        feedbackID += 1
    }
    private func update() {
        guard let item = player.currentItem, item.status == .readyToPlay, pending == nil else { return }
        let position = player.currentTime().seconds
        guard position.isFinite else { return }
        let length = item.duration.seconds
        let ending = length.isFinite && length > 0 && position >= length - min(length * 0.05, 15)
        if nearEnd != ending { nearEnd = ending }
        guard preview == nil, controls || !full else { return }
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
            let height: CGFloat = preview == nil ? 3 : 5
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.24)).frame(height: height)
                Capsule().fill(.white.opacity(0.46)).frame(width: fill, height: height)
                Capsule().fill(app.palette.gradient).frame(width: played, height: height)
                Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 3)
                    .scaleEffect(preview == nil ? 1 : 1.35)
                    .offset(x: min(width - 10, max(0, played - 5)))
            }
            .frame(width: width, height: geo.size.height).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($preview) { value, target, _ in
                    target = playbackTarget(Double(value.location.x / width), duration: duration)
                }.onEnded { value in
                    seek(playbackTarget(Double(value.location.x / width), duration: duration))
                })
        }.frame(height: 44)
            .accessibilityElement(children: .ignore).accessibilityLabel("播放进度")
            .accessibilityValue(playbackClock(preview ?? time) + " / " + playbackClock(duration))
            .accessibilityAdjustableAction { jump($0 == .increment ? skip : -skip) }
    }
    var body: some View {
        VStack(spacing: 0) {
            picture.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !full && !locked { bottom }
        }
        .overlay(alignment: .bottom) {
            if full && controls {
                bottom.background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 92 + edges.bottom)
                        .padding(EdgeInsets(top: 0, leading: -edges.leading, bottom: -edges.bottom, trailing: -edges.trailing))
                        .allowsHitTesting(false)
                }
            }
        }
        // The video extends beyond the safe area. Keep both fingers in the
        // same gesture region even when one starts below the timeline.
        .padding(edges)
        .contentShape(Rectangle())
        // A finger can land on a visible button while the other touches the video.
        // Observe both at their common ancestor, including the timeline.
        .simultaneousGesture(MagnifyGesture(minimumScaleDelta: 0.04).onChanged { value in
            guard full, !locked else { return }
            if value.magnification > 1.12 { setMode(.cover) }
            if value.magnification < 0.88 { setMode(.original) }
        }, including: full && !locked ? .all : .subviews)
        .padding(overhang)
        .foregroundStyle(.white)
        .onChange(of: full) { _, _ in
            stopBoost()
            slideOrigin = nil
            slideTarget = nil
            locked = false
            dim = 0
            show()
        }
        .task(id: model.active?.url) {
            stopBoost()
            slideOrigin = nil
            slideTarget = nil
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
            muted = player.isMuted
            speed = player.defaultRate
            let owner = player
            let token = owner.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.4, preferredTimescale: 600), queue: .main
            ) { _ in MainActor.assumeIsolated { update() } }
            observer = (owner, token)
        }
        .onDisappear {
            stopBoost()
            if let observer { observer.0.removeTimeObserver(observer.1) }
            observer = nil
        }
        .onChange(of: preview != nil) { _, _ in show() }
        .onChange(of: paused) { _, _ in show(2); update() }
        .onChange(of: visible) { _, shown in if shown { update() } }
        .task(id: hideAt) {
            guard hideAt != .distantFuture else { return }
            do { try await Task.sleep(for: .seconds(max(0, hideAt.timeIntervalSinceNow))) } catch { return }
            if (locked || (!paused && !model.buffering)) && preview == nil { visible = false }
        }
        .task(id: feedbackID) {
            guard !feedback.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            feedback = ""
        }
    }
    private func stopBoost() {
        if let owner = boostOwner, owner.rate > 0 { owner.rate = owner.defaultRate }
        boostOwner = nil
    }
    private func hold(_ down: Bool) {
        if !down { stopBoost(); return }
        guard !model.busy, player.rate > 0, boostOwner == nil else { return }
        boostOwner = player
        player.rate = 2
    }
    private func slide(_ action: PlaybackPad.Motion) {
        switch action {
        case .seek(let fraction):
            guard duration > 0, !model.busy else { return }
            let origin = slideOrigin ?? (pending == nil ? model.seconds : time)
            if slideOrigin == nil { slideOrigin = origin }
            let target = min(duration, max(0, origin + fraction * min(duration, 180)))
            slideTarget = target
            feedback = ""
        case .commit(let accept):
            if accept, let slideTarget { seek(slideTarget) }
            slideOrigin = nil
            slideTarget = nil
            feedback = ""
        case .brightness(let delta):
            dim = min(0.85, max(0, dim - delta))
            feedback = "画面亮度 " + String(Int(((1 - dim) * 100).rounded())) + "%"
        case .volume(let delta):
            player.volume = Float(min(1, max(0, (player.isMuted ? 0 : Double(player.volume)) + delta)))
            player.isMuted = player.volume == 0
            muted = player.isMuted
            feedback = "音量 " + String(Int((player.volume * 100).rounded())) + "%"
        }
        feedbackID += 1
    }
    private func setMode(_ next: PictureMode) {
        guard full, next != mode else { return }
        mode = next
        feedback = next.rawValue
        feedbackID += 1
    }
    private var picture: some View {
        ZStack {
            if locked {
                Color.clear.contentShape(Rectangle()).onTapGesture { show(3) }
                if visible {
                    Button { locked = false; show() } label: {
                        Label("解锁", systemImage: "lock.fill").compactAction(app.palette.light, height: 40)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 20)
                }
            } else if full {
                PlaybackPad(tap: { if visible { visible = false } else { show() } },
                            doubleTap: { side in
                                if side == 0 { toggle() } else { jump(Double(side) * skip) }
                            }, hold: hold, slide: slide)
                    .padding(overhang)
            } else {
                HStack(spacing: 0) {
                    forTap(-skip)
                    forTap(skip)
                }
            }
            top.frame(maxHeight: .infinity, alignment: .top)
                .opacity(controls && preview == nil ? 1 : 0)
                .allowsHitTesting(controls && preview == nil).accessibilityHidden(!controls || preview != nil)
            if controls {
                // Give controls their complete layout bounds. A tap in the gap
                // between the pause bars must not reach the background pad.
                if !model.busy && preview == nil && slideTarget == nil && model.error.isEmpty {
                    HStack(spacing: full && landscape ? 58 : 24) {
                        Button {
                            jump(-skip)
                        } label: {
                            Image(systemName: "gobackward.\(step)").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .disabled(duration <= 0)
                        .accessibilityLabel("后退 \(step) 秒").keyboardShortcut(.leftArrow, modifiers: [])
                        Button(action: toggle) {
                            Image(systemName: model.finished ? "arrow.counterclockwise" : paused ? "play.fill" : "pause.fill")
                                .frame(width: 52, height: 52).glassPanel(tint: app.palette.accent.opacity(0.16))
                                .frame(width: 60, height: 60).contentShape(Rectangle())
                        }.accessibilityLabel(model.finished ? "重播" : paused ? "播放" : "暂停")
                            .keyboardShortcut(.space, modifiers: [])
                        if nearEnd, let next = model.next {
                            Button { model.select(next) } label: {
                                Image(systemName: "forward.end.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                            }.accessibilityLabel("下一集")
                        } else {
                            Button { jump(skip) } label: {
                                Image(systemName: "goforward.\(step)").frame(width: 44, height: 44).contentShape(Rectangle())
                            }.disabled(duration <= 0).accessibilityLabel("快进 \(step) 秒").keyboardShortcut(.rightArrow, modifiers: [])
                        }
                    }.zIndex(1).font(.title2).shadow(color: .black.opacity(0.7), radius: 4)
                }
            }
            if let target = preview ?? slideTarget {
                let offset = scrubOffset(from: slideOrigin ?? time, to: target)
                HStack(spacing: 10) {
                    Text(playbackClock(target, showHours: duration >= 3600))
                    if !offset.isEmpty {
                        Text(offset).foregroundStyle(app.palette.light).font(.subheadline.bold())
                    }
                }
                .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 18).frame(height: 44)
                .background(.black.opacity(0.76), in: Capsule())
                .overlay(Capsule().strokeBorder(app.palette.light.opacity(0.35)))
                .allowsHitTesting(false).accessibilityHidden(true)
            } else if boostOwner != nil {
                Text("快进  2×").font(.caption.bold()).padding(10).background(.black.opacity(0.65), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 62).allowsHitTesting(false)
            } else if !feedback.isEmpty && preview == nil {
                Text(feedback).font(.caption.bold().monospacedDigit()).padding(.horizontal, 14).frame(height: 30)
                    .background(.black.opacity(0.62), in: Capsule()).allowsHitTesting(false)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, full ? 60 : 14)
            }
            if slideTarget == nil && !controls && !locked && !paused && nearEnd, let next = model.next {
                Button { model.select(next) } label: { Text("下一集").padding(.horizontal, 12).frame(minHeight: 44).glassPanel(12).contentShape(Rectangle()) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.bottom, 10).padding(.trailing, 12)
            }
        }
        .background(Color.black.opacity(dim).padding(overhang).allowsHitTesting(false))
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
                Image(systemName: "chevron.left").frame(width: 45, height: 45).glassPanel().contentShape(Rectangle())
            }.accessibilityLabel("返回")
            if full {
                let episode = model.routes.episodes.count > 1 ? model.active?.label : nil
                Text([film.name, episode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline.bold()).lineLimit(1).truncationMode(.tail).layoutPriority(-1)
            }
            Spacer(minLength: 0)
            if !full {
                Button {
                    cinema.toggle()
                } label: {
                    Image(systemName: cinema ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                        .frame(width: 45, height: 45).glassPanel().contentShape(Rectangle())
                }.accessibilityLabel(cinema ? "退出影院模式" : "影院模式")
            }
            if model.buffering { ProgressView().tint(.white).accessibilityLabel("缓冲中").allowsHitTesting(false) }
            AirPlayButton().frame(width: 45, height: 45).glassPanel().contentShape(Rectangle())
            more
        }.padding(.horizontal, 12).padding(.top, 10).background(
            LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom)
                .padding(EdgeInsets(top: -edges.top, leading: -edges.leading, bottom: 0, trailing: -edges.trailing))
                .allowsHitTesting(false))
    }
    private func toggleMute() {
        muted.toggle()
        if !muted && player.volume == 0 { player.volume = 0.75 }
        player.isMuted = muted
        show()
    }
    private var more: some View {
        Menu {
            Menu("播放速度", systemImage: "speedometer") {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
                    Button {
                        speed = rate
                        player.defaultRate = rate
                        if player.rate > 0 { player.rate = rate }
                        show()
                    } label: {
                        choice(String(format: "%g×", rate), rate == speed)
                    }
                }
            }
            if full {
                Button { locked = true; show(3) } label: { Label("锁定屏幕", systemImage: "lock") }
                Menu("画面比例", systemImage: "aspectratio") {
                    ForEach(PictureMode.allCases, id: \.self) { option in
                        Button { setMode(option) } label: { choice(option.rawValue, mode == option) }
                    }
                }
            }
            if let audio, audio.options.count > 1 { tracks("音轨", audio) }
            if let subtitles, !subtitles.options.isEmpty { tracks("字幕", subtitles) }
            Menu("快进与后退", systemImage: "goforward") {
                ForEach([5, 10, 15, 30], id: \.self) { value in
                    Button { step = value; show() } label: { choice("\(value) 秒", step == value) }
                }
            }
            Menu("定时暂停", systemImage: model.sleepMode == 0 ? "moon" : "moon.fill") {
                ForEach([0, -1, 15, 30, 60], id: \.self) { mode in
                    Button { model.setSleep(mode); show() } label: {
                        let end = film.series ? "本集结束" : "本片结束"
                        choice(mode == 0 ? "关闭" : mode == -1 ? end : "\(mode) 分钟", mode == model.sleepMode)
                    }
                }
            }
            if muted && !(full && landscape) { Button("取消静音", action: toggleMute) }
        } label: {
            Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                .frame(width: 45, height: 45).glassPanel().contentShape(Rectangle())
        }.menuOrder(.fixed).accessibilityLabel("更多播放选项")
            .accessibilityValue(full ? mode.rawValue : "")
    }
    @ViewBuilder private func choice(_ title: String, _ selected: Bool) -> some View {
        if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
    private var bottom: some View {
        HStack(spacing: 0) {
            if duration > 0 && !model.busy {
                // Keep the thumb under the finger when scrubbing across an hour.
                Text(playbackClock(preview ?? time, showHours: duration >= 3600))
                    .foregroundStyle(preview == nil ? Color.white : app.palette.light)
                timeline.padding(.horizontal, 12)
                Text(playbackClock(duration)).foregroundStyle(.white.opacity(0.7)).padding(.trailing, 4)
            } else {
                Spacer(minLength: 0)
            }
            if full && landscape && model.routes.episodes.count > 1 {
                Menu {
                    ForEach(model.routes.episodes, id: \.self) { ep in
                        let name = model.routes.issues[ep]?.name ?? model.routes.groups[ep]?.first?.label ?? ""
                        Button { model.select(ep); show() } label: {
                            choice(name.isEmpty ? "第 \(ep + 1) 集" : name, ep == model.episode)
                        }
                    }
                } label: {
                    Text(film.series ? "选集" : "选期").font(.system(size: 14, weight: .medium))
                        .frame(minWidth: 48, minHeight: 44).contentShape(Rectangle())
                }
            }
            if full && landscape {
                Button(action: toggleMute) {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(muted ? "取消静音" : "静音").keyboardShortcut("m", modifiers: [])
            }
            if full {
                Button { full = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
                }.keyboardShortcut("f", modifiers: []).accessibilityLabel("退出全屏")
            } else {
                Button { full = true } label: {
                    Image(systemName: "viewfinder")
                        .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .contextMenu { Button(cinema ? "退出影院模式" : "影院模式") { cinema.toggle() } }
                .keyboardShortcut("f", modifiers: []).accessibilityLabel("全屏")
            }
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit()).lineLimit(1)
        .padding(.leading, 16).padding(.trailing, 6).frame(height: 44).background(full ? Color.clear : Color.black)
    }
    func tracks(_ title: String, _ group: AVMediaSelectionGroup) -> some View {
        Menu(title, systemImage: title == "字幕" ? "captions.bubble" : "waveform") {
            if group.allowsEmptySelection {
                Button {
                    player.currentItem?.select(nil, in: group)
                    show()
                } label: { choice("关闭", player.currentItem?.currentMediaSelection.selectedMediaOption(in: group) == nil) }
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

// The pad sits behind transport controls so a drag on the timeline never
// starts a second seek. A second finger cancels an uncommitted pan.
private struct PlaybackPad: UIViewRepresentable {
    enum Motion {
        case seek(Double), volume(Double), brightness(Double), commit(Bool)
    }
    let tap: () -> Void
    let doubleTap: (Int) -> Void
    let hold: (Bool) -> Void
    let slide: (Motion) -> Void

    func makeUIView(context: Context) -> Pad { Pad(self) }
    func updateUIView(_ view: Pad, context: Context) { view.actions = self }

    final class Pad: UIView {
        var actions: PlaybackPad
        private var horizontal = false
        private var left = false
        private var lastY: CGFloat = 0
        init(_ actions: PlaybackPad) {
            self.actions = actions
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            let single = UITapGestureRecognizer(target: self, action: #selector(one))
            let twice = UITapGestureRecognizer(target: self, action: #selector(two))
            twice.numberOfTapsRequired = 2
            single.require(toFail: twice)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressing))
            press.minimumPressDuration = 0.45
            let pan = UIPanGestureRecognizer(target: self, action: #selector(sliding))
            pan.maximumNumberOfTouches = 1
            for gesture in [single, twice, press, pan] as [UIGestureRecognizer] {
                addGestureRecognizer(gesture)
            }
        }
        required init?(coder: NSCoder) { nil }
        @objc private func one() { actions.tap() }
        @objc private func two(_ sender: UITapGestureRecognizer) {
            let x = sender.location(in: self).x / max(1, bounds.width)
            actions.doubleTap(x < 0.35 ? -1 : x > 0.65 ? 1 : 0)
        }
        @objc private func pressing(_ sender: UILongPressGestureRecognizer) {
            if sender.state == .began { actions.hold(true) }
            if sender.state == .ended || sender.state == .failed || sender.state == .cancelled { actions.hold(false) }
        }
        @objc private func sliding(_ sender: UIPanGestureRecognizer) {
            let delta = sender.translation(in: self)
            switch sender.state {
            case .began:
                horizontal = abs(delta.x) > abs(delta.y)
                left = sender.location(in: self).x < bounds.midX
                lastY = 0
            case .changed:
                if horizontal {
                    actions.slide(.seek(Double(delta.x / max(1, bounds.width))))
                } else {
                    let change = Double((lastY - delta.y) / max(1, bounds.height * 0.72))
                    lastY = delta.y
                    actions.slide(left ? .brightness(change) : .volume(change))
                }
            case .cancelled, .failed, .ended:
                actions.slide(.commit(sender.state == .ended))
            default: break
            }
        }
    }
}
