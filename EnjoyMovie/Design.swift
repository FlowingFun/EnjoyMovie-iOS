import ImageIO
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
        Text(caption).font(.system(size: 10, weight: .semibold)).tracking(2.3)
            .foregroundStyle(app.palette.light).lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityHidden(true)
    }
}

struct CinemaLight: View {
    @Environment(Session.self) private var app
    var body: some View {
        ZStack {
            Color.base
            RadialGradient(
                colors: [app.palette.accent.opacity(0.22), .clear],
                center: .topLeading, startRadius: 0, endRadius: 455)
            RadialGradient(
                colors: [app.palette.light.opacity(0.115), .clear],
                center: .bottomTrailing, startRadius: 0, endRadius: 350)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

extension View {
    func glassPanel(_ radius: CGFloat = 28, interactive: Bool = true, tint: Color? = nil) -> some View {
        modifier(CinemaGlass(radius: radius, interactive: interactive, tint: tint))
    }
    func pearl() -> some View { modifier(PrimaryLens()) }
}

private struct PrimaryLens: ViewModifier {
    @Environment(Session.self) var app
    func body(content: Content) -> some View {
        content.foregroundStyle(Color.ink)
            .background(
                LinearGradient(
                    colors: [.white, app.palette.light.opacity(0.92)],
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

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            CinemaMark().fill(.white, style: FillStyle(eoFill: true)).frame(width: 22, height: 21)
            Text("ENJOY MOVIE").font(.system(size: 13, weight: .bold)).tracking(1.6)
        }.foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: 8, y: 2)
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
        let base = try? Endpoint(app.address).base
        let hue = Double((film.name.unicodeScalars.first?.value ?? 1) * 37 % 360) / 360
        Rectangle().fill(
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.42, brightness: 0.36), .base],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        ).overlay {
            if fit { Color.black }
            if let image {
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
                Text(film.name).font(.system(.headline, design: .serif)).multilineTextAlignment(.center).padding(6)
            }
        }.clipped().accessibilityHidden(true)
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
                        .symbolEffect(.bounce, value: saved)
                }.accessibilityLabel(saved ? "取消收藏" : "收藏")
                Button {
                    app.playing = film
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "play.fill").font(.system(size: 16))
                        Text(app.profile.position(film).isEmpty ? "立即播放" : "继续播放")
                            .font(.system(size: 16, weight: .semibold))
                    }.frame(maxWidth: .infinity, minHeight: 50).pearl()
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
            }.buttonStyle(.plain).frame(maxWidth: showInfo ? 310 : 560)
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
        GeometryReader { geo in
            ZStack {
                Image(systemName: "play.fill").resizable().foregroundStyle(.clear)
                    .frame(width: geo.size.width * 0.45, height: geo.size.height * 0.53)
                    .offset(x: geo.size.width * 0.08)
                CinemaMark().fill(.white, style: FillStyle(eoFill: true))
            }
        }.accessibilityLabel("Enjoy Movie")
    }
}
