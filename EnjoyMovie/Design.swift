import ImageIO
import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let base = Color(rgb: 0x0b0b0e)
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
    func glassPanel(_ radius: CGFloat = 28) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(.ultraThinMaterial, in: shape).overlay(shape.stroke(.white.opacity(0.16), lineWidth: 0.7))
    }
    func movieButton(_ palette: Palette, primary: Bool = true) -> some View {
        self.font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 45)
            .foregroundStyle(primary ? Color.ink : Color.white)
            .background { if primary { palette.gradient } else { Color.white.opacity(0.12) } }
            .clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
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
                Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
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
            app.palette.gradient
            if !defaultOnly, let encoded = app.user.text("avatar").split(separator: ",").last,
                let bytes = Data(base64Encoded: String(encoded)), let photo = UIImage(data: bytes)
            {
                Image(uiImage: photo).resizable()
            } else {
                Text(String(app.user.text("username").prefix(1)).uppercased()).font(
                    .system(size: min(25, size * 0.48), weight: .bold)
                ).foregroundStyle(Color.ink)
            }
        }.frame(width: size, height: size).clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.4)))
    }
}

struct MovieActions: View {
    @Environment(Session.self) var app
    let film: Film
    var body: some View {
        let saved = app.profile.saved(film)
        HStack(spacing: 12) {
            Button {
                app.playing = film
            } label: {
                Label(app.profile.position(film).isEmpty ? "立即播放" : "继续播放", systemImage: "play.fill").movieButton(
                    app.palette)
            }
            Button {
                app.favorite(film)
            } label: {
                HStack {
                    Image(systemName: saved ? "heart.fill" : "heart").foregroundStyle(saved ? Color.red : .white)
                    Text(saved ? "已收藏" : "收藏")
                }.movieButton(app.palette, primary: false)
            }
        }.frame(maxWidth: 360)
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
                Image(systemName: "play.fill").resizable().foregroundStyle(.white)
                    .frame(width: geo.size.width * 0.45, height: geo.size.height * 0.53)
                    .offset(x: geo.size.width * 0.08)
                CinemaMark().fill(app.palette.gradient, style: FillStyle(eoFill: true))
            }
        }.accessibilityLabel("Enjoy Movie")
    }
}
