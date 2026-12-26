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
    var palette: Palette { Palette.all.first { $0.id == theme } ?? Palette.all[0] }
}
extension View {
    func glassPanel(_ radius: CGFloat = 28, interactive: Bool = true) -> some View {
        modifier(CinemaGlass(radius: radius, interactive: interactive))
    }
    func pearl() -> some View {
        self.foregroundStyle(Color.ink)
            .background(
                LinearGradient(colors: [.white, Color(rgb: 0xe9e9ec)], startPoint: .top, endPoint: .bottom),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 0.8))
            .contentShape(Capsule())
    }
}

private struct CinemaGlass: ViewModifier {
    let radius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) var opaque
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(rgb: 0x26262c), in: shape)
        } else if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.54), .white.opacity(0.08), .white.opacity(0.23)],
                            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85
                    ).allowsHitTesting(false)
                )
                .shadow(color: .black.opacity(0.20), radius: 12, y: 6)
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
            CinemaMark().fill(.white, style: FillStyle(eoFill: true)).frame(width: 24, height: 23)
            Text("Enjoy Movie").font(.system(size: 19, weight: .semibold)).tracking(-0.55)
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
        config.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 128 << 20, diskPath: "Artwork")
        config.timeoutIntervalForRequest = 8
        client = URLSession(configuration: config)
    }
    func load(_ url: URL, pixels: Int) async -> UIImage? {
        let key = url.absoluteString + "#\(pixels)"
        if let image = memory.object(forKey: key as NSString) { return image }
        if let job = active[key] { return await job.value }
        let job = Task<UIImage?, Never> { [client] in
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
    var focalY: CGFloat = 0.5
    @State private var image: UIImage?
    var body: some View {
        let item = app.catalog.lookup(film)
        let paths = (wide ? [item.backdrop] : []) + item.pictures + film.pictures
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
                    Image(uiImage: image).resizable().frame(width: w, height: h)
                        .offset(x: (rect.width - w) * 0.5, y: (rect.height - h) * focalY)
                }
            } else if !large {
                Text(film.name).font(.system(.headline, design: .serif)).multilineTextAlignment(.center).padding(6)
            }
        }.clipped().accessibilityHidden(true)
            .task(id: paths + [base?.absoluteString ?? ""]) {
                image = nil
                var seen = Set<String>()
                for path in paths where seen.insert(path).inserted {
                    guard !Task.isCancelled, path.hasPrefix("art/") || path.hasPrefix("https://"),
                        let url = URL(string: path, relativeTo: base)?.absoluteURL, url.scheme == "https"
                    else { continue }
                    if let result = await ArtworkCache.shared.load(url, pixels: large ? 1600 : 480) {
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
            if !defaultOnly, let encoded = app.user.text("avatar").split(separator: ",").last,
                let bytes = Data(base64Encoded: String(encoded)), let photo = UIImage(data: bytes)
            {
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
                    app.playing = film
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "play.fill").font(.system(size: 16))
                        Text(app.profile.position(film).isEmpty ? "立即播放" : "继续播放")
                            .font(.system(size: 16, weight: .semibold))
                    }.frame(maxWidth: .infinity, minHeight: 50).pearl()
                }
                Button {
                    app.favorite(film)
                } label: {
                    Image(systemName: saved ? "heart.fill" : "heart").font(.system(size: 20, weight: .medium))
                        .foregroundStyle(saved ? app.palette.light : .white).frame(width: 50, height: 50).glassPanel()
                        .symbolEffect(.bounce, value: saved)
                }.accessibilityLabel(saved ? "取消收藏" : "收藏")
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
            }.buttonStyle(.plain).frame(maxWidth: 356)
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
