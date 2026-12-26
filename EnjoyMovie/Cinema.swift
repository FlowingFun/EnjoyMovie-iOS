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
    private let tabs = ["首页", "电影", "剧集", "我的收藏", "历史", "搜索"]
    private let icons = ["house", "movieclapper", "tv", "heart", "clock.arrow.circlepath", "magnifyingglass"]
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 791
            let screen = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                if app.tab != 0 && app.details == nil {
                    RadialGradient(
                        colors: [app.palette.accent.opacity(0.16), .clear], center: UnitPoint(x: 0.08, y: 0),
                        startRadius: 0, endRadius: geo.size.width * 0.77
                    ).ignoresSafeArea()
                }
                if let film = app.details {
                    FilmInfo(film: film, top: geo.safeAreaInsets.top).id(film.id)
                    accountButton
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            switch app.tab {
                            case 0:
                                Spotlight(
                                    login: false, wide: wide || geo.size.height < 440, topInset: geo.safeAreaInsets.top
                                )
                                .frame(
                                    minHeight: max(
                                        310,
                                        wide || geo.size.height < 440
                                            ? geo.size.height * 0.74 : min(460, max(220, screen * 0.41)) + 216
                                    ))
                                VStack(alignment: .leading, spacing: 26) { HomeRails() }.padding(.top, 4)
                            case 5: Search(typing: $typing)
                            default: Shelf(title: tabs[app.tab]).id(app.tab)
                            }
                        }.overlay(alignment: .topTrailing) {
                            if !wide && app.tab != 5 { accountButton }
                        }.padding(.top, wide && app.tab != 0 ? 64 : 0).padding(.bottom, 95)
                    }.id(app.tab).scrollClipDisabled(app.tab == 0).refreshable { await app.refresh() }
                        .scrollDismissesKeyboard(.interactively)
                    if wide || app.tab == 5 { accountButton }
                }
                if let current = app.playing {
                    Watch(film: current, full: $full).id(current.id).onDisappear { full = false }
                }
                if !full && (!typing || app.tab != 5) && !(wide && app.playing != nil) {
                    navigation(wide, geo.size.width)
                        .padding(.top, wide ? 10 : 0).padding(.bottom, wide ? 0 : 13)
                        .frame(maxHeight: .infinity, alignment: wide ? .top : .bottom)
                }
            }.environment(\.cinemaWidth, geo.size.width)
        }
        .allowsHitTesting(!app.settings).accessibilityHidden(app.settings)
        .blur(radius: app.settings ? 11 : 0)
        .overlay { if app.settings { Settings().transition(.move(edge: .bottom)) } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: app.settings)

    }
    var accountButton: some View {
        Button {
            app.settings = true
        } label: {
            Avatar().frame(width: 44, height: 44)
        }
        .accessibilityLabel("个人设置").padding(.trailing, 20).padding(.top, app.tab == 5 ? 20 : 17)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    func geoNavWidth(_ width: CGFloat) -> CGFloat { max(344, width * 0.40) }
    func navigation(_ wide: Bool, _ width: CGFloat) -> some View {
        let navWidth = min(width * 0.96, max(306, min(396, width * 0.9)))
        let ratio: CGFloat = app.tab == 3 ? 1.94 : 1.55
        let unit = (navWidth - 10) / (5 + ratio)
        return HStack(spacing: 0) {
            ForEach(tabs.indices, id: \.self) { index in
                let selected = app.tab == index
                Button {
                    typing = false
                    app.playing = nil
                    app.details = nil
                    app.tab = index
                } label: {
                    HStack(spacing: 4) {
                        if !wide || index == 5 {
                            Image(systemName: icons[index]).font(.system(size: width < 359 ? 14 : 15))
                        }
                        if (wide && index != 5) || (!wide && selected) {
                            Text(tabs[index]).font(.system(size: wide ? 15 : 12, weight: .semibold)).lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }.foregroundStyle(selected ? app.palette.light : .white)
                        .frame(
                            minWidth: wide ? 40 : 0, maxWidth: .infinity,
                            minHeight: 38
                        )
                        .background(selected ? app.palette.light.opacity(0.13) : Color.clear, in: Capsule())
                        .frame(width: wide ? nil : unit * (selected ? ratio : 1), height: 46).contentShape(Rectangle())
                }.accessibilityLabel(tabs[index]).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(.horizontal, 5).frame(
            width: wide ? min(434, geoNavWidth(width)) : min(width * 0.96, max(306, min(396, width * 0.9))), height: 48
        ).background(Color.base.opacity(0.59), in: Capsule()).glassPanel()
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
    private var film: Film { Film.features[index] }
    private var running: Bool { !paused && phase == .active && app.playing == nil && !app.settings }
    var body: some View {
        let thumbs = login || wide
        let titleSize: CGFloat = wide ? 54 : min(56, width * (login ? 0.095 : 0.116))
        VStack(alignment: thumbs ? .leading : .center, spacing: 0) {
            Spacer(minLength: wide ? 60 : 70)
            Text(film.data.text("english")).font(.system(size: 10, weight: .medium)).tracking(3.4).frame(height: 14)
            Text(film.name.replacingOccurrences(of: "蝙蝠侠：", with: ""))
                .font(.custom("STSongti-SC-Bold", size: titleSize)).tracking(2).lineLimit(1).minimumScaleFactor(0.65)
                .frame(height: titleSize * 1.18).padding(.top, login ? 5 : 6)
            if !login || wide {
                HStack(spacing: 9) {
                    Text([film.year, film.data.text("duration"), film.genre].joined(separator: "  ·  "))
                    if !login {
                        Button {
                            app.details = film
                        } label: {
                            HStack(spacing: 6) {
                                Text("详情")
                                Image(systemName: "chevron.right").font(.system(size: 10))
                            }
                            .frame(width: 55, height: 44)
                        }.foregroundStyle(.white)
                    }
                }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.75).frame(height: 44)
            }
            if !login {
                if wide, !app.catalog.lookup(film).data.text("description").isEmpty {
                    Text(app.catalog.lookup(film).data.text("description")).lineLimit(3).frame(maxWidth: 400).font(
                        .subheadline)
                }
                MovieActions(film: film).padding(.top, 7)
            }
            HStack(spacing: thumbs ? max(6, min(19, (width * 0.86 - 225) / 5)) : 0) {
                ForEach(Film.features.indices, id: \.self) { i in
                    Button {
                        index = i
                    } label: {
                        if thumbs {
                            Artwork(film: Film.features[i], wide: true).frame(width: 39, height: 59)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9).stroke(
                                        i == index ? app.palette.light : .clear, lineWidth: 2
                                    ).padding(-4)
                                )
                                .opacity(i == index ? 1 : 0.47).offset(y: i == index ? -5 : 0)
                        } else {
                            Circle().fill(i == index ? app.palette.light : .white.opacity(0.48))
                                .frame(width: i == index ? 6 : 4, height: i == index ? 6 : 4)
                                .frame(width: 17, height: 17)
                                .overlay(Circle().stroke(i == index ? .white.opacity(0.28) : .clear, lineWidth: 1))
                                .frame(width: 21, height: 44).contentShape(Rectangle())
                        }
                    }.accessibilityLabel(Film.features[i].name)
                }
                Button {
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: thumbs ? 13 : 10))
                        .foregroundStyle(.white.opacity(thumbs ? 0.9 : 0.56)).frame(width: 30, height: 30)
                        .overlay(Circle().stroke(.white.opacity(thumbs ? 0.55 : 0)))
                        .frame(width: thumbs ? 30 : 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(paused ? "继续轮播" : "暂停轮播")
            }.padding(.top, thumbs ? 17 : 2).offset(x: thumbs ? 0 : 22)
        }.padding(.horizontal, wide ? 36 : width * (login ? 0.07 : 0.05)).padding(.bottom, wide ? 20 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: thumbs ? .bottomLeading : .bottom)
            .background {
                GeometryReader { geo in
                    let h = geo.size.height + topInset
                    ZStack(alignment: .top) {
                        Color.base
                        Artwork(film: film, wide: true, large: true).id(index).transition(.opacity)
                            .frame(height: login && !wide ? h * 1.34 : h * 0.88)
                        if wide {
                            LinearGradient(colors: [Color.base, .clear], startPoint: .leading, endPoint: .trailing)
                        }
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(login ? 0.54 : 0.31), location: 0),
                                .init(color: .clear, location: login ? 0.2 : 0.19),
                                .init(color: .clear, location: login ? 0.25 : 0.28),
                                .init(color: .black.opacity(0.23), location: 0.48),
                                .init(color: .base.opacity(0.68), location: 0.68),
                                .init(color: .base, location: login ? 1 : 0.88),
                            ], startPoint: .top, endPoint: .bottom)
                    }.frame(height: login && !wide ? h * 1.34 : h).offset(y: -topInset)
                }.animation(reduce ? nil : .easeInOut(duration: 0.45), value: index)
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
            .task(id: running ? index : -1) {
                guard running else { return }
                do {
                    try await Task.sleep(for: .seconds(7))
                    index = (index + 1) % 5
                } catch {}
            }
    }
}

struct HomeRails: View {
    @Environment(Session.self) var app
    var body: some View {
        let recent = app.profile.recent
        let favorites = app.profile.favorites
        let seeds = app.prefs.flag("personalized") ? recent + favorites : []
        let recs = app.catalog.suggested(seeds)
        let shown = Set(recs.map(\.id))
        if app.prefs.flag("show_resume") {
            Rail(title: "继续观看", items: recent.filter { !app.profile.position($0).isEmpty }, wide: true)
        }
        Rail(title: seeds.isEmpty ? "高分精选" : "为你推荐", items: recs)
        Rail(title: "高分剧集", items: app.catalog.picks.filter { $0.series && !shown.contains($0.id) })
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
                    Text(title).font(.system(size: 18, weight: .bold)).frame(height: 28)
                    Spacer()
                    if title == "豆瓣 TOP 200" {
                        Button("查看全部 ›") {
                            app.topOnly = true
                            app.tab = 1
                        }.font(.caption)
                    }
                }.padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 9) {
                        ForEach(items) { film in
                            Tile(
                                film: film, wide: wide,
                                rank: title == "电影 TOP 10" ? (items.firstIndex { $0.id == film.id } ?? 0) + 1 : 0
                            )
                            .frame(width: min(240, width * (wide ? 0.58 : 0.296)))
                        }
                    }.padding(.horizontal, 20)
                }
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
        let pos = app.profile.position(film)
        Button {
            app.playing = film
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Artwork(film: film, wide: wide).aspectRatio(wide ? 16 / 9 : 2 / 3, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) {
                        if rank > 0 { Text("\(rank)").font(.largeTitle.bold().italic()).shadow(radius: 4).padding(6) }
                        if wide { ProgressBadge(pos: pos, film: film) }
                    }.clipShape(RoundedRectangle(cornerRadius: 8))
                Text(film.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(height: 20).padding(
                    .top, 7)
                if metadata || wide {
                    let rating = film.data.number("rating")
                    Text(
                        [film.year, rating > 0 ? String(format: "★ %.1f", rating) : film.kind].filter { !$0.isEmpty }
                            .joined(separator: " · ")
                    )
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.64)).lineLimit(1).frame(height: 18)
                }
            }
        }.buttonStyle(.plain).contextMenu {
            Button("详情") { app.details = film }
            Button(app.profile.saved(film) ? "取消收藏" : "收藏") { app.favorite(film) }
        }
    }
}

func progressText(_ pos: Object, _ film: Film) -> String {
    let time = Int(pos.number("time"))
    let duration = Int(pos.number("duration"))
    let prefix = film.series || pos.number("ep") > 0 ? "第 \(Int(pos.number("ep")) + 1) 集 · " : ""
    let elapsed = time < 60 ? "已看 \(time) 秒" : "已看 \(time/60) 分钟"
    return prefix + (duration > time ? "剩余 \((duration-time+59)/60) 分钟" : elapsed)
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
                    Text(film.name).font(.system(size: 32, weight: .bold)).frame(minHeight: 36)
                    VStack(alignment: .leading, spacing: 6) {
                        if info.number("rating") > 0 {
                            Text(
                                String(
                                    format: "豆瓣 %.1f · %.1f 万人评价", info.number("rating"), info.number("votes") / 10000)
                            )
                            .bold().foregroundStyle(app.palette.light).frame(height: 20)
                        }
                        Text(
                            [film.year, film.kind, info.text("country"), info.text("duration"), info.text("genre")]
                                .filter { !$0.isEmpty }.joined(separator: " · ")
                        ).frame(minHeight: 20)
                    }.font(.system(size: 13))
                    MovieActions(film: film)
                    if let trailer = Int(info.text("trailer")),
                        let url = URL(string: "https://movie.douban.com/trailer/\(trailer)/")
                    {
                        Link("预告片 ↗", destination: url)
                    }
                    if !synopsis.isEmpty { Text(synopsis).lineSpacing(7).frame(minHeight: 50) }
                    if !info.text("director").isEmpty { Text("导演　" + info.text("director")) }
                    if !info.text("cast").isEmpty { Text("主演　" + info.text("cast")) }
                }.padding(.horizontal, width * 0.05).font(.system(size: 14)).padding(.top, max(90, height - top - 94))
                    .padding(.bottom, 41)
                Rail(title: "相关推荐", items: app.catalog.related(film))
            }.padding(.bottom, 100)
                .background(alignment: .top) {
                    Artwork(film: film, wide: true, large: true).frame(height: height)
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
                Image(systemName: "chevron.left").foregroundStyle(.white).frame(width: 45, height: 45).background(
                    .black.opacity(0.43), in: Circle())
            }
            .padding(.top, 17).padding(.leading, width * 0.05).accessibilityLabel("返回")
        }.task(id: film.id) {
            extra = (try? await app.api?.object("details", query: ["name": film.name, "year": film.year])) ?? [:]
        }
    }
}
