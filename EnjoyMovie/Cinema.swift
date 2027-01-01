import SwiftUI

private struct CinemaWidth: EnvironmentKey {
    static let defaultValue: CGFloat = 393
}
extension EnvironmentValues {
    var cinemaWidth: CGFloat {
        get { self[CinemaWidth.self] }
        set { self[CinemaWidth.self] = newValue }
    }
}

struct Cinema: View {
    @Environment(Session.self) var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var typing = false
    @State private var full = false
    @State private var visited = Set<Int>()
    @State private var scrollRequests = Array(repeating: 0, count: 6)
    private var pop: AnyTransition {
        .asymmetric(insertion: .identity, removal: .move(edge: .trailing).combined(with: .opacity))
    }
    private let tabs = ["首页", "电影", "剧集", "我的收藏", "历史", "搜索"]
    private let icons = ["house", "movieclapper", "tv", "heart", "clock.arrow.circlepath", "magnifyingglass"]
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 791
            let screen = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                CinemaLight()
                // Stable scroll containers retain offsets, decoded posters and filters.
                ForEach(0..<6, id: \.self) { index in
                    if index == app.tab || visited.contains(index) {
                        let active = index == app.tab && app.details == nil && app.playing == nil
                        CinemaPage(
                            index: index, title: tabs[index], wide: wide, top: geo.safeAreaInsets.top,
                            height: geo.size.height, screen: screen, scrollRequest: scrollRequests[index],
                            typing: $typing
                        )
                        .equatable()
                        .opacity(index == app.tab && app.details == nil ? 1 : 0)
                        .allowsHitTesting(active).accessibilityHidden(!active)
                    }
                }
                if let film = app.details {
                    FilmInfo(film: film, top: geo.safeAreaInsets.top).id(film.id)
                        .transition(pop).zIndex(1)
                        .allowsHitTesting(app.playing == nil).accessibilityHidden(app.playing != nil)
                    if app.playing == nil { AccountButton().zIndex(1.5) }
                } else if app.playing == nil && (wide || app.tab == 5) {
                    AccountButton(search: app.tab == 5)
                }
                if let current = app.playing {
                    Watch(film: current, full: $full).id(current.id).transition(pop).zIndex(2).onDisappear { full = false }
                }
                if !full && (!typing || app.tab != 5) && !(wide && app.playing != nil) {
                    if !wide {
                        // Keep bright artwork from washing through the floating controls.
                        LinearGradient(
                            colors: [.clear, .base.opacity(0.6), .base.opacity(0.92)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 100 + geo.safeAreaInsets.bottom)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .ignoresSafeArea(edges: .bottom).allowsHitTesting(false).accessibilityHidden(true).zIndex(3)
                    }
                    navigation(wide, geo.size.width).zIndex(4)
                        .padding(.top, wide ? 10 : 0).padding(.bottom, wide ? 0 : 5)
                        .frame(maxHeight: .infinity, alignment: wide ? .top : .bottom)
                }
            }
            .animation(reduceMotion || app.playing != nil ? nil : .easeOut(duration: 0.22), value: app.playing == nil)
            .animation(reduceMotion || app.details != nil ? nil : .easeOut(duration: 0.22), value: app.details == nil)
            .environment(\.cinemaWidth, geo.size.width)
        }
        .allowsHitTesting(!app.settings).accessibilityHidden(app.settings)
        .onChange(of: app.tab, initial: true) { _, index in
            visited.insert(index)
            if index != 5 { typing = false }
        }
        .onChange(of: app.settings || app.playing != nil || app.details != nil) { _, presented in
            if presented { typing = false }
        }
        .task(id: app.tab) { if app.tab == 1 || app.tab == 2 { await app.discover() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            visited = [app.tab]
        }
        .overlay { if app.settings { Settings().transition(.move(edge: .bottom)) } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: app.settings)

    }

    private func item(_ index: Int, wide: Bool) -> some View {
        let selected = app.tab == index
        return Button {
            if app.tab == index && app.playing == nil && app.details == nil {
                scrollRequests[index] &+= 1
                return
            }
            typing = false
            app.playing = nil
            app.details = nil
            if app.tab != index { app.tab = index }
        } label: {
            Group {
                let icon = Image(systemName: icons[index]).symbolVariant(selected ? .fill : .none)
                let label = Text(index == 3 ? "收藏" : tabs[index])
                if wide {
                    HStack(spacing: 6) {
                        icon.font(.system(size: 16, weight: .medium))
                        if index != 5 { label.font(.system(size: 15, weight: .medium)) }
                    }
                } else if index == 5 {
                    icon.font(.system(size: 21, weight: .medium))
                } else {
                    VStack(spacing: 3) {
                        icon.font(.system(size: 17, weight: selected ? .semibold : .medium)).frame(height: 19)
                        label.font(.system(size: 10, weight: .medium))
                    }
                }
            }.lineLimit(1).foregroundStyle(selected ? app.palette.light : Color.white.opacity(0.88))
                .frame(maxWidth: .infinity, minHeight: 46)
                .background {
                    if selected {
                        Capsule().fill(app.palette.gradient.opacity(0.26))
                            .background(.black.opacity(0.32), in: Capsule())
                            .overlay(Capsule().strokeBorder(app.palette.gradient.opacity(0.36), lineWidth: 0.85))

                    }
                }.contentShape(Capsule())
        }.accessibilityLabel(tabs[index]).accessibilityAddTraits(selected ? .isSelected : [])
    }
    func navigation(_ wide: Bool, _ width: CGFloat) -> some View {
        GlassGroup {
            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { index in item(index, wide: wide) }
                }.padding(5).glassPanel(32, tint: app.palette.accent.opacity(0.12))
                item(5, wide: wide).padding(5).frame(width: 56).glassPanel(30, tint: app.palette.accent.opacity(0.15))
            }.frame(width: wide ? 560 : min(392, width * 0.91))

                .sensoryFeedback(.selection, trigger: app.tab)
        }
    }
}

private struct AccountButton: View {
    @Environment(Session.self) private var app
    var search: Bool = false
    var body: some View {
        Button {
            app.settings = true
        } label: {
            Avatar(size: 40).frame(width: 44, height: 44)
        }
        .accessibilityLabel("个人设置").padding(.trailing, 20).padding(.top, search ? 20 : 17)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// Switching tabs changes only the outer hit-testing and visibility layers. Keep the
// scroll tree stable while its own observed catalog, profile and palette stay live.
private struct CinemaPage: View, Equatable {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    let title: String
    let wide: Bool
    let top, height, screen: CGFloat
    let scrollRequest: Int
    @Binding var typing: Bool
    @State private var searchBounds = CGRect.zero

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.title == rhs.title && lhs.wide == rhs.wide && lhs.top == rhs.top
            && lhs.height == rhs.height && lhs.screen == rhs.screen && lhs.scrollRequest == rhs.scrollRequest
    }

    var body: some View {
        let landscape = wide || height < 440
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("pageStart")
                    switch index {
                    case 0:
                        Spotlight(login: false, wide: landscape, topInset: top)
                            .frame(minHeight: max(310, landscape ? height * 0.74 : min(680, screen * 0.655)))
                        LazyVStack(alignment: .leading, spacing: 30) { HomeRails() }.padding(.top, 10)
                    case 5: Search(typing: $typing)
                    default: Shelf(title: title)
                    }
                }.overlay(alignment: .topTrailing) {
                    if !wide && index != 5 { AccountButton() }
                }.padding(.top, wide && index != 0 ? 64 : 0).padding(.bottom, 108)
            }.scrollClipDisabled(index == 0).refreshable { await app.refresh() }
                .scrollDismissesKeyboard(index == 5 ? .immediately : .interactively)
                .onPreferenceChange(SearchBarBounds.self) { searchBounds = $0 }
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
                        if index == 5 && typing && !searchBounds.contains(tap.location) { typing = false }
                    }, including: index == 5 && typing ? .all : .subviews
                )
                .onChange(of: scrollRequest) { _, _ in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.26)) {
                        proxy.scrollTo("pageStart", anchor: .top)
                    }
                }
        }
    }
}

struct Spotlight: View {
    @Environment(Session.self) var app
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.scenePhase) var phase
    @Environment(\.cinemaWidth) var width
    let login: Bool
    let wide: Bool
    let topInset: CGFloat

    @State private var index = 0
    @State private var paused = false
    @State private var visible = true
    private var film: Film { Film.features[index] }
    private var spotlight: Int {
        !login && visible && phase == .active && app.playing == nil && app.details == nil &&
            !app.settings && app.tab == 0 ? index : -1
    }
    private var running: Bool {
        visible && !paused && phase == .active && app.playing == nil && !app.settings && app.details == nil
            && (login || app.tab == 0)
    }
    var body: some View {
        let thumbs = wide
        let titleSize: CGFloat = wide ? 58 : min(54, width * 0.13)
        VStack(alignment: wide ? .leading : .center, spacing: 0) {
            Spacer(minLength: wide ? 60 : 70)
            if !login {
                HStack(spacing: 10) {
                    Capsule().fill(.white.opacity(0.65)).frame(width: 22, height: 0.7)
                    Text(film.data.text("english")).font(.system(size: 10, weight: .semibold)).tracking(2.7)
                        .foregroundStyle(.white.opacity(0.92)).lineLimit(1).minimumScaleFactor(0.8)
                    if !wide { Capsule().fill(.white.opacity(0.65)).frame(width: 22, height: 0.7) }
                }.frame(height: 16)
                Text(film.name.replacingOccurrences(of: "蝙蝠侠：", with: ""))
                    .font(.system(size: titleSize, weight: .medium, design: .serif)).tracking(3.5).lineLimit(1)
                    .minimumScaleFactor(0.65).frame(height: titleSize * 1.28).padding(.top, 5)
                Text([film.year, film.data.text("duration"), film.genre].joined(separator: "   ·   "))
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1).minimumScaleFactor(0.75).frame(height: 24).padding(.top, 6)
                if wide, !app.catalog.lookup(film).data.text("description").isEmpty {
                    Text(app.catalog.lookup(film).data.text("description")).lineLimit(3).frame(maxWidth: 400).font(
                        .subheadline
                    ).padding(.top, 8)
                }
                MovieActions(film: film, showInfo: true).padding(.top, 18)
            }
            HStack(spacing: thumbs ? 16 : 0) {
                ForEach(Film.features.indices, id: \.self) { i in
                    Button {
                        index = i
                    } label: {
                        if thumbs {
                            Artwork(film: Film.features[i]).frame(width: 40, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10).stroke(
                                        i == index ? app.palette.light : .clear, lineWidth: 1.5
                                    ).padding(-3)
                                )
                                .opacity(i == index ? 1 : 0.53)
                        } else {
                            SlideTrack(selected: i == index, running: running)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                    }.accessibilityLabel(Film.features[i].name).accessibilityAddTraits(i == index ? .isSelected : [])
                }
                Button {
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.65)).frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(paused ? "继续轮播" : "暂停轮播")
            }.padding(.top, thumbs ? 17 : 4).frame(maxWidth: .infinity, alignment: thumbs ? .leading : .center)
                .animation(reduce ? nil : .easeInOut(duration: 0.27), value: index)
        }.padding(.horizontal, wide ? 36 : width * 0.061).padding(.bottom, wide ? 20 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .bottomLeading : .bottom)
            .background {
                GeometryReader { geo in
                    let h = geo.size.height + topInset
                    let canvas = login && !wide ? h + 154 : h
                    ZStack {
                        Artwork(film: film, wide: true, large: true, portrait: !wide).id(index).transition(.opacity)
                        if wide {
                            LinearGradient(
                                colors: [Color.base.opacity(0.82), .clear], startPoint: .leading, endPoint: .trailing)
                        }
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(login ? 0.22 : 0.38), location: 0),
                                .init(color: .clear, location: 0.3),
                                .init(color: .black.opacity(0.08), location: 0.43),
                                .init(color: .base.opacity(0.48), location: 0.62),
                                .init(color: .base.opacity(0.74), location: 0.85),
                                .init(color: .base, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    }.frame(height: canvas).offset(y: -topInset).allowsHitTesting(false)
                }.animation(reduce ? nil : .easeInOut(duration: 0.55), value: index)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 26).onEnded { event in
                    if abs(event.translation.width) > abs(event.translation.height) {
                        index = (index + (event.translation.width < 0 ? 1 : 4)) % 5
                    }
                }
            )
            .onAppear { if reduce { paused = true } }
            .onChange(of: reduce) { _, enabled in if enabled { paused = true } }
            .observeSpotlightVisibility($visible)
            .task(id: spotlight) {
                guard spotlight >= 0 else { return }
                await app.primer.prepare(film, session: app, home: true)
            }
            .onChange(of: phase) { _, state in
                if !login && state == .background { app.primer.reset() }
            }
            .task(id: running ? index : -1) {
                guard running else { return }
                do {
                    let deadline = ContinuousClock.now.advanced(by: .seconds(7))
                    try await Task.sleep(for: .seconds(2))
                    if let base = try? Endpoint(app.address).base {
                        let next = Film.features[(index + 1) % Film.features.count]
                        if let url = URL(string: wide ? next.backdrop : next.portrait, relativeTo: base) {
                            _ = await ArtworkCache.shared.load(url.absoluteURL, pixels: wide ? 1600 : 2048)
                        }
                    }
                    try await Task.sleep(until: deadline, clock: .continuous)
                    try Task.checkCancellation()
                    index = (index + 1) % Film.features.count
                } catch {}
            }
    }
}

extension View {
    @ViewBuilder fileprivate func observeSpotlightVisibility(_ visible: Binding<Bool>) -> some View {
        if #available(iOS 18, *) {
            onScrollVisibilityChange(threshold: 0.35) { visible.wrappedValue = $0 }
        } else {
            self
        }
    }
}

private struct SlideTrack: View {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduce
    let selected, running: Bool
    @State private var filled = false
    var body: some View {
        Capsule().fill(.white.opacity(selected ? 0.27 : 0.42))
            .frame(width: selected ? 34 : 24, height: 3)
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(app.palette.light)
                        .scaleEffect(x: filled || !running || reduce ? 1 : 0.12, anchor: .leading)
                }
            }
            .task(id: selected && running && !reduce) {
                filled = false
                guard selected && running && !reduce else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: 7)) { filled = true }
            }
    }
}

struct HomeRails: View {
    @State private var selection = HomeSelection()
    @Environment(Session.self) var app
    var body: some View {
        let recent = app.profile.recent
        let favorites = app.profile.favorites
        let rails = selection.read(app.catalog, app.profile, personalized: app.prefs.flag("personalized"))
        if app.prefs.flag("show_resume") {
            Rail(title: "继续观看", items: recent.filter { !app.profile.position($0).isEmpty }, wide: true)
        }
        Rail(title: rails.personalized ? "为你推荐" : "高分精选", items: rails.recommended)
        Rail(title: "高分剧集", items: rails.series)
        Rail(title: "电影 TOP 10", items: [4, 1, 2, 3, 0, 6, 8, 5, 7, 9].map { Film.classics[$0] })
        Rail(title: "我的收藏", items: favorites)
        Rail(title: "豆瓣 TOP 200", items: Array(app.catalog.top.prefix(20)))
        Rail(title: "经典剧集", items: Array(Film.classics.dropFirst(10)))
    }
}

struct Rail: View {
    @Environment(\.cinemaWidth) var width
    @Environment(Session.self) var app
    let title: String
    let items: [Film]
    var wide = false
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text(title).font(.system(size: 21, weight: .semibold, design: .serif)).frame(height: 30)
                    Spacer()
                    if let destination = ["豆瓣 TOP 200": 1, "我的收藏": 3, "继续观看": 4][title] {
                        Button {
                            if destination == 1 { app.topOnly = true }
                            app.tab = destination
                        } label: {
                            HStack(spacing: 5) {
                                Text("查看全部")
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                            }.compactAction(app.palette.light)
                        }
                    }
                }.frame(height: 30).padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { film in
                            Tile(
                                film: film, wide: wide,
                                rank: title == "电影 TOP 10" ? (items.firstIndex { $0.id == film.id } ?? 0) + 1 : 0
                            )
                            .frame(width: min(wide ? 300 : 220, width * (wide ? 0.71 : 0.38)))
                        }
                    }.scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

struct Tile: View {
    @Environment(Session.self) var app
    let film: Film
    var wide = false
    var rank = 0
    var metadata = false
    var body: some View {
        let pos: Object = wide ? app.profile.position(film) : [:]
        Button {
            app.playing = film
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Artwork(film: film, wide: wide, focalY: wide ? 0.31 : 0.5).aspectRatio(
                    wide ? 16 / 9 : 2 / 3, contentMode: .fit
                )
                .overlay(alignment: .bottomLeading) {
                    if rank > 0 {
                        Text(String(format: "%02d", rank)).font(.system(size: 30, weight: .bold, design: .serif))
                            .italic().shadow(radius: 4).padding(10)
                    }
                    if wide {
                        ProgressBadge(pos: pos, film: film)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .overlay {
                                Image(systemName: "play.fill").font(.system(size: 14))
                                    .frame(width: 40, height: 40).glassPanel(20, interactive: false)
                                    .accessibilityHidden(true)
                            }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.105), lineWidth: 0.65))
                Text(film.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.88).frame(
                    height: 21
                ).padding(
                    .top, 7)
                if metadata || wide || !film.year.isEmpty {
                    let rating = film.data.number("rating")
                    Text(
                        [film.year, rating > 0 ? String(format: "★ %.1f", rating) : film.kind].filter { !$0.isEmpty }
                            .joined(separator: " · ")
                    )
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.68)).lineLimit(1).frame(height: 18)
                }
            }.contentShape(Rectangle())
        }.contentShape(Rectangle()).contextMenu {
            Button("详情") { app.details = film }
            Button(app.profile.saved(film) ? "取消收藏" : "收藏") { app.favorite(film) }
        }
    }
}

func progressText(_ pos: Object, _ film: Film) -> String {
    guard let progress = ResumePoint(pos) else { return "" }
    let prefix = film.series || pos.number("ep") > 0 ? "第 \(Int(pos.number("ep")) + 1) 集 · " : ""
    return prefix + progress.caption
}

struct FilmInfo: View {
    @Environment(Session.self) var app
    let film: Film
    let top: CGFloat
    @Environment(\.cinemaWidth) var width
    @State private var extra: Object = [:]
    var body: some View {
        let info = app.catalog.lookup(film).data.merging(extra) { _, new in new }
        let height = min(width * 1.04, 560)
        let synopsis = info.text("description")
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .bottom, spacing: 18) {
                        Artwork(film: film).aspectRatio(2 / 3, contentMode: .fit)
                            .frame(width: min(116, width * 0.25))
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.25)))
                            .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
                        VStack(alignment: .leading, spacing: 9) {
                            SectionMark(film.kind.isEmpty ? "影片" : film.kind)
                            Text(film.name).font(.system(size: 29, weight: .semibold, design: .serif)).lineLimit(3)
                                .minimumScaleFactor(0.72)
                            FilmMetadata(facts: [film.year, info.text("country"), info.text("duration")],
                                         genre: info.text("genre"))
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                            if info.number("rating") > 0 {
                                Text(
                                    String(
                                        format: "豆瓣 %.1f · %.1f 万人评价", info.number("rating"),
                                        info.number("votes") / 10000)
                                )
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(app.palette.light)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }

                    MovieActions(film: film)
                    if let trailer = Int(info.text("trailer")),
                        let url = URL(string: "https://movie.douban.com/trailer/\(trailer)/")
                    {
                        Link("预告片 ↗", destination: url)
                    }
                    if !synopsis.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            Text("剧情简介").font(.system(size: 20, weight: .semibold, design: .serif))
                            Text(synopsis).font(.system(size: 15)).lineSpacing(8).foregroundStyle(.white.opacity(0.82))
                                .textSelection(.enabled)
                        }
                    }
                    if !info.text("director").isEmpty || !info.text("cast").isEmpty {
                        FilmCredits(info: info)
                    }
                }.padding(.horizontal, width * 0.05).font(.system(size: 14)).padding(.top, max(90, height - top - 115))
                    .padding(.bottom, 30)
                Rail(title: "相关推荐", items: app.catalog.related(film))
            }.padding(.bottom, 100)
                .background(alignment: .top) {
                    Artwork(film: film, wide: true, large: true, portrait: width < 600, focalY: 0.35).frame(
                        height: height
                    )
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.22), .clear, .base.opacity(0.77), .base], startPoint: .top,
                            endPoint: .bottom)
                    )
                    .offset(y: -top)
                }
        }.scrollClipDisabled().overlay(alignment: .topLeading) {
            Button {
                app.details = nil
            } label: {
                Image(systemName: "chevron.left").foregroundStyle(.white).frame(width: 45, height: 45).glassPanel()
            }
            .padding(.top, 17).padding(.leading, width * 0.05).accessibilityLabel("返回")
        }.task(id: film.id) {
            await app.primer.prepare(film, session: app)
        }.task(id: film.id) {
            extra = (try? await app.api?.object("details", query: ["name": film.name, "year": film.year])) ?? [:]
        }
    }
}

struct FilmCredits: View {
    let info: Object
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(["director", "cast"], id: \.self) { key in
                if !info.text(key).isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(key == "cast" ? "主演" : "导演").foregroundStyle(.secondary).fixedSize()
                        Text(info.text(key)).lineSpacing(5).textSelection(.enabled)
                    }
                }
            }
        }.font(.system(size: 14))
    }
}
