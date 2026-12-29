import ImageIO
import UIKit.UIGestureRecognizerSubclass
import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let base = Color(rgb: 0x090a0d)
    static let ink = Color(rgb: 0x110e14)
}
struct Palette: Identifiable {
    let id: String
    let name: String
    let accent: Color
    let light: Color
    init(_ key: String, _ title: String, _ color: Int, _ highlight: Int) {
        id = key
        name = title
        accent = Color(rgb: color)
        light = Color(rgb: highlight)
    }
    var gradient: LinearGradient {
        LinearGradient(colors: [light, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var art: Film {
        let number =
            ["ember": 3, "garnet": 22, "orchid": 12, "nebula": 1, "lunar": 21, "tide": 2, "jade": 20, "amber": 5][id]
            ?? 3
        return Film(["name": name, "pic": "art/\(number).webp?v=1"])
    }
    static let all = [
        Palette("ember", "余烬橙", 0xff693d, 0xffa260), Palette("garnet", "绯幕红", 0xff5168, 0xff9791),
        Palette("orchid", "暮光玫瑰", 0xef75ba, 0xffb2d1), Palette("nebula", "星云紫", 0xb28aff, 0xddafff),
        Palette("lunar", "深空蓝", 0x709dff, 0xa1d3ff), Palette("tide", "极夜青", 0x49cce3, 0x9debf5),
        Palette("jade", "秘境绿", 0x4ed6a4, 0xa5f1c6), Palette("amber", "鎏金琥珀", 0xeeb758, 0xffe2a2),
    ]
}
extension Session {
    var palette: Palette { Palette.all.first { $0.id == (previewTheme ?? theme) } ?? Palette.all[0] }
}
struct SectionMark: View {
    @Environment(Session.self) private var app
    let caption: String
    init(_ caption: String) { self.caption = caption }
    var body: some View {
        HStack(spacing: 7) {
            Capsule().fill(app.palette.gradient).frame(width: 18, height: 2)
            Text(caption).font(.system(size: 11, weight: .semibold)).tracking(1.4)
                .foregroundStyle(app.palette.light).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityHidden(true)
    }
}

// Wrap at a semantic boundary instead of leaving a separator or a single
// character on a line of its own when space is tight beside the poster.
struct FilmMetadata: View {
    let facts: [String]
    let genre: String
    var body: some View {
        let summary = facts.filter { !$0.isEmpty }.joined(separator: " · ")
        let parts = [summary, genre].filter { !$0.isEmpty }
        ViewThatFits(in: .horizontal) {
            Text(parts.joined(separator: " · ")).fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 4) {
                if !summary.isEmpty { Text(summary) }
                if !genre.isEmpty { Text(genre) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct CinemaLight: View {
    @Environment(Session.self) private var app
    var body: some View {
        ZStack {
            Color.base
            RadialGradient(
                colors: [app.palette.accent.opacity(0.15), .clear],
                center: .topLeading, startRadius: 0, endRadius: 455)
            RadialGradient(
                colors: [app.palette.light.opacity(0.065), .clear],
                center: .bottomTrailing, startRadius: 0, endRadius: 350)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

extension View {
    func glassPanel(_ radius: CGFloat = 28, interactive: Bool = true, tint: Color? = nil) -> some View {
        modifier(CinemaGlass(radius: radius, interactive: interactive, tint: tint))
    }
    func compactAction(_ tint: Color, height: CGFloat = 32, inset: CGFloat = 12) -> some View {
        self.font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(tint).padding(.horizontal, inset).frame(minWidth: 44, minHeight: height)
            .glassPanel(height / 2, tint: tint.opacity(0.10))
            .frame(minHeight: 44).contentShape(Rectangle())
    }
    func pearl() -> some View { modifier(PrimaryLens()) }
}

// Read the initial contact once per window. Failing immediately leaves scrolling,
// context menus, video gestures and the Button's own cancellation rules intact.
final class GlassContact: UIGestureRecognizer {
    private var point = CGPoint.zero
    private var began = -Double.infinity

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            point = touch.location(in: nil)
            began = ProcessInfo.processInfo.systemUptime
        }
        state = .failed
    }

    func origin(in frame: CGRect) -> UnitPoint {
        guard ProcessInfo.processInfo.systemUptime - began < 0.4,
            frame.width > 0, frame.height > 0, frame.contains(point)
        else { return .center }
        return UnitPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
    }
}

struct GlassContactReader: UIViewRepresentable {
    let contact: GlassContact
    final class Anchor: UIView {
        var contact: GlassContact?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let contact, contact.view !== window else { return }
            contact.view?.removeGestureRecognizer(contact)
            window?.addGestureRecognizer(contact)
        }
    }
    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.contact = contact
        return view
    }
    func updateUIView(_ view: Anchor, context: Context) {}
}

// Keep the idle label unchanged. Only the currently pressed control draws a lens.
struct LiquidButtonStyle: ButtonStyle {
    let contact: GlassContact
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        let compress = pressed && !still
        configuration.label
            .overlay {
                if pressed {
                    GeometryReader { proxy in
                        let origin = contact.origin(in: proxy.frame(in: .global))
                        let edge = min(proxy.size.width, proxy.size.height)
                        let shape = RoundedRectangle(cornerRadius: edge <= 58 ? edge / 2 : 16, style: .continuous)
                        if opaque {
                            shape.strokeBorder(tint, lineWidth: 2)
                        } else {
                            shape.fill(
                                RadialGradient(colors: [.white.opacity(0.37), tint.opacity(0.22), tint.opacity(0.06)],
                                    center: origin, startRadius: 0, endRadius: min(140, max(42, edge * 1.65)))
                            )
                            .overlay {
                                shape.strokeBorder(
                                    LinearGradient(colors: [.white.opacity(0.88), .white.opacity(0.12),
                                        tint.opacity(0.42), .white.opacity(0.65)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                            }
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .visualEffect { content, proxy in
                // Bound the travel of long rows and large poster cards.
                let span = max(1, max(proxy.size.width, proxy.size.height))
                let compression = min(0.033, 5 / span)
                return content.scaleEffect(compress ? 1 - compression : 1)
            }
            .animation(still ? nil : pressed ? .easeOut(duration: 0.075) : .spring(duration: 0.34, bounce: 0.26),
                value: pressed)
    }
}

private struct PrimaryLens: ViewModifier {
    @Environment(Session.self) var app
    func body(content: Content) -> some View {
        content.foregroundStyle(Color.ink)
            .background(
                LinearGradient(
                    colors: [.white, app.palette.light, app.palette.light.opacity(0.90)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.65), .clear, .white.opacity(0.3)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .glassPanel(28, tint: app.palette.accent.opacity(0.32))
            .shadow(color: app.palette.accent.opacity(0.2), radius: 14, y: 6)
            .contentShape(Capsule())
    }
}

private struct CinemaGlass: ViewModifier {
    let radius: CGFloat
    let interactive: Bool
    let tint: Color?
    @Environment(\.accessibilityReduceTransparency) var opaque
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(rgb: 0x26262c), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.8).allowsHitTesting(false))
        } else {
            Group {
                if #available(iOS 26.0, *) {
                    let glass = Glass.regular.tint(tint)
                    content.glassEffect(interactive ? glass.interactive() : glass, in: shape)
                } else {
                    content.background(tint ?? .clear, in: shape)
                        .background(.ultraThinMaterial, in: shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.64), location: 0),
                            .init(color: .white.opacity(0.12), location: 0.25),
                            .init(color: .white.opacity(0.04), location: 0.55),
                            .init(color: .white.opacity(0.32), location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85
                )
                .allowsHitTesting(false)
            }
        }
    }
}

struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: 6) { content } } else { content }
    }
}

actor ArtworkCache {
    static let shared = ArtworkCache()
    private let memory = NSCache<NSString, UIImage>()
    private var active = [String: Task<UIImage?, Never>]()
    private let client: URLSession
    init() {
        memory.totalCostLimit = 64 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpMaximumConnectionsPerHost = 5
        config.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 128 << 20, diskPath: "Artwork")
        config.timeoutIntervalForRequest = 8
        client = URLSession(configuration: config)
    }
    func load(_ url: URL, pixels: Int) async -> UIImage? {
        let key = url.absoluteString + "#\(pixels)"
        if let image = memory.object(forKey: key as NSString) { return image }
        if let job = active[key] { return await job.value }
        guard !Task.isCancelled else { return nil }
        let job = Task.detached(priority: pixels > 480 ? .userInitiated : .utility) { [client] () -> UIImage? in
            guard let (data, response) = try? await client.data(from: url),
                (response as? HTTPURLResponse)?.statusCode == 200,
                let source = CGImageSourceCreateWithData(data as CFData, nil)
            else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        active[key] = job
        let image = await job.value
        active[key] = nil
        if let image, let cg = image.cgImage {
            memory.setObject(image, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
        }
        return image
    }
}

struct Artwork: View {
    @Environment(Session.self) private var app
    let film: Film
    var wide = false
    var large = false
    var fit = false
    var portrait = false
    var focalY: CGFloat = 0.5
    @State private var image: UIImage?
    var body: some View {
        let item = app.catalog.lookup(film)
        let hero = portrait ? [item.portrait, item.backdrop] : [item.backdrop]
        let paths = (wide ? hero : []) + item.pictures + film.pictures
        let pixels = large ? (portrait ? 2048 : 1600) : 480
        let base = app.artworkBase
        let hue = Double((film.name.unicodeScalars.first?.value ?? 1) * 37 % 360) / 360
        Rectangle().fill(
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.42, brightness: 0.36), .base],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        ).overlay {
            artworkLayer.allowsHitTesting(false)
        }
        // Fill-mode artwork can extend beyond the crop. Only the layout
        // rectangle participates in a parent button's tap or long press.
        .clipped().contentShape(Rectangle()).accessibilityHidden(true)
        .task(id: paths + [base?.absoluteString ?? "", String(pixels)]) {
            image = nil
            var seen = Set<String>()
            for path in paths where seen.insert(path).inserted {
                guard !Task.isCancelled, path.hasPrefix("art/") || path.hasPrefix("https://"),
                    let url = URL(string: path, relativeTo: base)?.absoluteURL, url.scheme == "https"
                else { continue }
                if let result = await ArtworkCache.shared.load(url, pixels: pixels) {
                    if !Task.isCancelled { image = result }
                    return
                }
            }
        }
    }

    @ViewBuilder private var artworkLayer: some View {
        if fit { Color.black }
        if let image, !fit && focalY == 0.5 {
            Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
        } else if let image {
            GeometryReader { geometry in
                let rect = geometry.size
                let sx = rect.width / max(1, image.size.width)
                let sy = rect.height / max(1, image.size.height)
                let scale = fit ? min(sx, sy) : max(sx, sy)
                let w = image.size.width * scale
                let h = image.size.height * scale
                Image(uiImage: image).resizable().interpolation(.high).frame(width: w, height: h)
                    .offset(x: (rect.width - w) * 0.5, y: (rect.height - h) * focalY)
            }
        } else if !large {
            Image(systemName: "film").font(.title2.weight(.thin)).foregroundStyle(.white.opacity(0.38))
        }
    }
}

struct Avatar: View {
    var size: CGFloat = 37
    var defaultOnly = false
    @Environment(Session.self) var app
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [app.palette.light.opacity(0.36), app.palette.accent.opacity(0.06)], startPoint: .topLeading,
                endPoint: .bottom)
            if !defaultOnly, let photo = app.avatar {
                Image(uiImage: photo).resizable()
            } else {
                Text(String(app.user.text("username").prefix(1)).uppercased()).font(
                    .system(size: min(25, size * 0.46), weight: .semibold)
                ).foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(Circle()).glassPanel(size / 2)
    }
}

private struct PlayLabel: View {
    let resume: ResumePoint?
    var body: some View {
        HStack(spacing: 9) {
            if let resume {
                ZStack {
                    if let fraction = resume.fraction {
                        Circle().stroke(Color.ink.opacity(0.18), lineWidth: 2)
                        Circle().trim(from: 0, to: CGFloat(fraction))
                            .stroke(Color.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Image(systemName: "play.fill").font(.system(size: 11)).offset(x: 1)
                }.frame(width: 24, height: 24).accessibilityHidden(true)
                VStack(spacing: 1) {
                    Text("继续播放").font(.system(size: 15, weight: .semibold))
                    Text(resume.caption).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(0.76)).monospacedDigit()
                }.lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Image(systemName: "play.fill").font(.system(size: 16)).accessibilityHidden(true)
                Text("立即播放").font(.system(size: 16, weight: .semibold))
            }
        }.frame(maxWidth: .infinity, minHeight: 50).pearl()
    }
}

struct MovieActions: View {
    @Environment(Session.self) var app
    let film: Film
    var showInfo = false
    var body: some View {
        let saved = app.profile.saved(film)
        GlassGroup {
            HStack(spacing: 12) {
                Button {
                    app.favorite(film)
                } label: {
                    Image(systemName: saved ? "heart.fill" : "heart").font(.system(size: 20, weight: .medium))
                        .foregroundStyle(saved ? app.palette.light : .white).frame(width: 50, height: 50).glassPanel()
                        .sensoryFeedback(.selection, trigger: saved)
                }.accessibilityLabel(saved ? "取消收藏" : "收藏")
                Button {
                    app.playing = film
                } label: {
                    PlayLabel(resume: ResumePoint(app.profile.position(film)))
                }
                if showInfo {
                    Button {
                        app.details = film
                    } label: {
                        Image(systemName: "info.circle").font(.system(size: 22, weight: .medium)).foregroundStyle(
                            .white
                        )
                        .frame(width: 50, height: 50).glassPanel()
                    }.accessibilityLabel("详情")
                }
            }.frame(maxWidth: showInfo ? 310 : 560)
        }
    }
}

struct CinemaMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0.06, y: 0.14))
        path.addQuadCurve(to: CGPoint(x: 0.22, y: 0.04), control: CGPoint(x: 0.06, y: -0.04))
        path.addLine(to: CGPoint(x: 0.91, y: 0.4))
        path.addQuadCurve(to: CGPoint(x: 0.91, y: 0.6), control: CGPoint(x: 1.05, y: 0.5))
        path.addLine(to: CGPoint(x: 0.22, y: 0.96))
        path.addQuadCurve(to: CGPoint(x: 0.06, y: 0.86), control: CGPoint(x: 0.06, y: 1.04))
        path.closeSubpath()
        path.move(to: CGPoint(x: 0.39, y: 0.3))
        path.addLine(to: CGPoint(x: 0.39, y: 0.7))
        path.addLine(to: CGPoint(x: 0.76, y: 0.5))
        path.closeSubpath()
        for index in 0..<5 {
            path.addRect(CGRect(x: 0.14, y: 0.14 + CGFloat(index) * 0.16, width: 0.1, height: 0.08))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width, y: rect.height))
    }
}

struct BrandMark: View {
    @Environment(Session.self) var app
    var body: some View {
        CinemaMark().fill(app.palette.gradient, style: FillStyle(eoFill: true))
            .accessibilityLabel("Enjoy Movie")
    }
}
