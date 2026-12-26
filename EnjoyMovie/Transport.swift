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
    @State private var paused = false
    @State private var time = 0.0
    @State private var duration = 0.0
    @State private var scrubbing = false
    @State private var speed: Float = 1
    @State private var muted = false
    @State private var audio: AVMediaSelectionGroup?
    @State private var subtitles: AVMediaSelectionGroup?
    @State private var nearEnd = false
    private var player: AVPlayer { model.player }
    private var controls: Bool { visible || paused || model.busy || !model.error.isEmpty }
    private func show(_ delay: TimeInterval = 4) {
        visible = true
        hideAt = Date().addingTimeInterval(delay)
    }
    private func toggle() {
        guard let item = player.currentItem else { return }
        if player.timeControlStatus == .paused {
            if item.currentTime().seconds >= item.duration.seconds - 0.25 {
                player.seek(to: .zero, completionHandler: { _ in })
            }
            player.playImmediately(atRate: speed)
        } else {
            player.pause()
        }
        show()
    }
    private func seek(_ position: Double) {
        guard position.isFinite else { return }
        let target = max(0, min(position, duration > 0 ? duration : position))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), completionHandler: { _ in })
        time = target
        show()
    }
    private func jump(_ delta: Double) {
        seek(player.currentTime().seconds + delta)
    }
    private func clock(_ value: Double) -> String {
        let seconds = Int(max(0, value))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    private func update() {
        let position = player.currentTime().seconds
        guard let item = player.currentItem, item.status == .readyToPlay, position.isFinite else { return }
        let length = item.duration.seconds
        paused = player.timeControlStatus == .paused
        nearEnd = length.isFinite && position > 0.95 * length && position >= length - 15 && position < length
        guard !scrubbing && controls else { return }
        if !paused && Date() > hideAt { visible = false }
        duration = length.isFinite ? max(0, length) : 0
        time = max(0, position)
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
                    if model.error.isEmpty { bottom }
                }
                if !model.busy && model.error.isEmpty {
                    HStack(spacing: 38) {
                        Button {
                            jump(-10)
                        } label: {
                            Image(systemName: "gobackward.10").frame(width: 44, height: 44)
                        }
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        Button(action: toggle) {
                            Image(systemName: paused ? "play.fill" : "pause.fill").frame(width: 52, height: 52)
                                .glassPanel()
                        }.keyboardShortcut(.space, modifiers: [])
                        Button {
                            jump(10)
                        } label: {
                            Image(systemName: "goforward.10").frame(width: 44, height: 44)
                        }
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    }.font(.title2).shadow(radius: 4)
                }
            }
            if nearEnd, let next = model.next {
                Button("下一集") { model.select(next) }.padding(10).glassPanel(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.bottom, controls ? 70 : 10).padding(.trailing, 12)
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
            paused = false
        }
        .task(id: model.busy) {
            guard !model.busy, let item = player.currentItem else { return }
            show(2)
            let a = try? await item.asset.loadMediaSelectionGroup(for: .audible)
            let s = try? await item.asset.loadMediaSelectionGroup(for: .legible)
            guard !Task.isCancelled, item === player.currentItem else { return }
            audio = a
            subtitles = s
        }
        .task {
            while !Task.isCancelled {
                update()
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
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
            if full { Text(film.name).font(.subheadline.bold()).lineLimit(1) }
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
            if duration <= 0 {
                Capsule().fill(.white.opacity(0.17)).frame(height: 4).overlay(alignment: .leading) {
                    Circle().fill(app.palette.light).frame(width: 13, height: 13)
                }.frame(height: 24)
            } else {
                Slider(
                    value: $time, in: 0...max(1, duration, time),
                    onEditingChanged: { editing in
                        scrubbing = editing
                        if !editing { seek(time) }
                    }
                ).disabled(duration <= 0).tint(app.palette.light).frame(height: 24)
            }
            HStack(spacing: 0) {
                Text(clock(time) + " / " + clock(duration)).font(.caption.monospacedDigit()).lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                if (audio?.options.count ?? 0) > 1 || subtitles?.options.isEmpty == false {
                    Menu {
                        if let audio, audio.options.count > 1 { tracks("音轨", audio) }
                        if let subtitles { tracks("字幕", subtitles) }
                    } label: {
                        Image(systemName: "captions.bubble").frame(width: 40, height: 44)
                    }
                }
                Button {
                    muted.toggle()
                    player.isMuted = muted
                    show()
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 40, height: 44)
                }
                .keyboardShortcut("m", modifiers: [])
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                        Button(String(format: "%g×", rate)) {
                            speed = rate
                            player.defaultRate = rate
                            if player.rate > 0 { player.rate = rate }
                            show()
                        }
                    }
                } label: {
                    Text(String(format: "%g×", speed)).font(.footnote.bold()).frame(width: 44, height: 44)
                }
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
                Button(option.displayName) {
                    player.currentItem?.select(option, in: group)
                    show()
                }
            }
        }
    }
}
