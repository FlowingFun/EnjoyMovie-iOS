import SwiftUI

struct Cinema: View {
    @Environment(Session.self) var app
    @State private var typing = false
    private let tabs = ["首页", "电影", "剧集", "我的收藏", "历史", "搜索"]
    private let icons = ["house", "film", "tv", "heart", "clock.arrow.circlepath", "magnifyingglass"]
    var body: some View {
        @Bindable var state = app
        GeometryReader { geo in
            let wide = geo.size.width >= 791
            ZStack(alignment: .top) {
                if let film = app.details {
                    FilmInfo(film: film).id(film.id)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            switch app.tab {
                            case 0:
                                Spotlight(
                                    login: false, wide: wide || geo.size.height < 440, topInset: geo.safeAreaInsets.top
                                )
                                .frame(
                                    minHeight: max(
                                        310, geo.size.height * (wide ? 0.74 : (geo.size.height < 610 ? 0.87 : 0.70))
                                    ))
                                HomeRails()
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
                if !typing || app.tab != 5 {
                    navigation(wide, geo.size.width)
                        .padding(.top, wide ? 10 : 0).padding(.bottom, wide ? 0 : 13)
                        .frame(maxHeight: .infinity, alignment: wide ? .top : .bottom)
                }
                if let current = app.playing {
                    Watch(film: current).id(current.id).zIndex(5)
                }
            }
        }.sheet(isPresented: $state.settings) { Settings().presentationBackground(.ultraThinMaterial) }
    }
    var accountButton: some View {
        Button {
            app.settings = true
        } label: {
            Avatar().frame(width: 48, height: 48)
        }
        .accessibilityLabel("个人设置").padding(.trailing, 12).padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    func geoNavWidth(_ width: CGFloat) -> CGFloat { max(344, width * 0.40) }
    func navigation(_ wide: Bool, _ width: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs.indices, id: \.self) { index in
                let selected = app.tab == index && app.details == nil
                Button {
                    typing = false
                    app.details = nil
                    app.tab = index
                } label: {
                    HStack(spacing: 4) {
                        if !wide || index == 5 {
                            Image(systemName: icons[index]).font(.system(size: width < 359 ? 16 : 17))
                        }
                        if (wide && index != 5) || (!wide && selected) {
                            Text(tabs[index]).font(.system(size: wide ? 15 : 12, weight: .semibold)).lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }.foregroundStyle(selected ? app.palette.light : .white)
                        .frame(
                            minWidth: selected && !wide ? (index == 3 ? 74 : 53) : 40, maxWidth: .infinity,
                            minHeight: 38
                        )
                        .background(selected ? app.palette.accent.opacity(0.2) : Color.clear, in: Capsule())
                        .frame(height: 46).contentShape(Rectangle())
                }.accessibilityLabel(tabs[index]).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(.horizontal, 5).frame(
            width: wide ? min(434, geoNavWidth(width)) : min(width * 0.96, max(306, min(396, width * 0.9))), height: 48
        ).background(Color.base.opacity(0.48), in: Capsule()).glassPanel()
    }
}

struct Spotlight: View {
    @Environment(Session.self) var app
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.scenePhase) var phase
    let login: Bool
    let wide: Bool
    let topInset: CGFloat
    @State private var index = 0
    @State private var paused = false
    private var film: Film { Film.features[index] }
    private var running: Bool { !paused && phase == .active && app.playing == nil && !app.settings }
    var body: some View {
        VStack(alignment: wide || login ? .leading : .center, spacing: 9) {
            Spacer(minLength: wide ? 60 : 125)
            Text(film.data.text("english")).font(.system(size: wide ? 12 : 10, weight: .medium)).tracking(3.4)
            Text(film.name.replacingOccurrences(of: "蝙蝠侠：", with: ""))
                .font(.custom("Songti SC", size: wide ? 54 : (login ? 38 : 45))).bold().tracking(2).lineLimit(1)
                .minimumScaleFactor(
                    0.65)
            if !login || wide {
                HStack(spacing: 8) {
                    Text([film.year, film.data.text("duration"), film.genre].joined(separator: "  ·  "))
                    if !login {
                        Button("详情 ›") { app.details = film }.foregroundStyle(.white)
                    }
                }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.75)
            }
            if !login {
                if wide, !app.catalog.lookup(film).data.text("description").isEmpty {
                    Text(app.catalog.lookup(film).data.text("description")).lineLimit(3).frame(maxWidth: 400).font(
                        .subheadline)
                }
                MovieActions(film: film).padding(.top, 7)
            }
            HStack(spacing: login || wide ? 13 : 0) {
                ForEach(Film.features.indices, id: \.self) { i in
                    Button {
                        index = i
                    } label: {
                        if login || wide {
                            Artwork(film: Film.features[i]).frame(width: 39, height: 58).clipShape(
                                RoundedRectangle(cornerRadius: 6)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6).stroke(
                                    i == index ? app.palette.light : .clear, lineWidth: 2)
                            )
                            .opacity(i == index ? 1 : 0.65)
                        } else {
                            Circle().fill(i == index ? app.palette.light : .white.opacity(0.6))
                                .frame(width: i == index ? 6 : 4, height: i == index ? 6 : 4)
                                .frame(width: 17, height: 17)
                                .overlay(
                                    Circle().stroke(i == index ? Color.white.opacity(0.25) : .clear, lineWidth: 1.5)
                                )
                                .frame(width: 21, height: 36).contentShape(Rectangle())
                        }
                    }.accessibilityLabel(Film.features[i].name)
                }
                Button {
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.caption2).frame(width: 30, height: 34)
                        .foregroundStyle(.white.opacity(0.8))
                }.accessibilityLabel(paused ? "继续轮播" : "暂停轮播")
            }.padding(.top, login || wide ? 10 : 0)
        }.padding(.horizontal, wide ? 36 : (login ? 27 : 19)).padding(.bottom, wide ? 20 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide || login ? .bottomLeading : .bottom)
            .background {
                ZStack {
                    Artwork(film: film, wide: true, large: true).id(index).transition(
                        .opacity)
                    if wide { LinearGradient(colors: [Color.base, .clear], startPoint: .leading, endPoint: .trailing) }
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.26), .init(color: .black.opacity(0.45), location: 0.62),
                            .init(color: .base, location: login ? 1 : 0.94),
                        ], startPoint: .top, endPoint: .bottom)
                }.padding(.top, -topInset).animation(reduce ? nil : .easeInOut(duration: 0.45), value: index)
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
    @Environment(Session.self) var app
    let title: String
    let items: [Film]
    var wide = false
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text(title).font(.headline)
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
                            .frame(width: wide ? 218 : 115)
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
    var body: some View {
        let pos = app.profile.position(film)
        Button {
            app.playing = film
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                Artwork(film: film, wide: wide).aspectRatio(wide ? 16 / 9 : 2 / 3, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) {
                        if rank > 0 { Text("\(rank)").font(.largeTitle.bold().italic()).shadow(radius: 4).padding(6) }
                        if pos.number("duration") > 0 {
                            ProgressView(value: min(1, pos.number("time") / pos.number("duration"))).tint(
                                app.palette.accent)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 8))
                Text(film.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                if wide && pos.number("time") > 0 {
                    Text(progressText(pos, film)).font(.caption).foregroundStyle(.secondary)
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
    @State private var extra: Object = [:]
    var body: some View {
        let info = app.catalog.lookup(film).data.merging(extra) { _, new in new }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Artwork(film: film, wide: true, large: true).aspectRatio(1.6, contentMode: .fit)
                    .overlay(LinearGradient(colors: [.clear, .base], startPoint: .center, endPoint: .bottom))
                VStack(alignment: .leading, spacing: 16) {
                    Text(film.name).font(.custom("Songti SC", size: 36)).bold()
                    if info.number("rating") > 0 {
                        Text(String(format: "豆瓣 %.1f · %.1f 万人评价", info.number("rating"), info.number("votes") / 10000))
                            .foregroundStyle(app.palette.light)
                    }
                    Text(
                        [film.year, film.kind, info.text("country"), info.text("duration"), info.text("genre")].filter {
                            !$0.isEmpty
                        }.joined(separator: " · "))
                    MovieActions(film: film)
                    if let trailer = Int(info.text("trailer")),
                        let url = URL(string: "https://movie.douban.com/trailer/\(trailer)/")
                    {
                        Link("预告片 ↗", destination: url)
                    }
                    Text(info.text("description")).lineSpacing(7)
                    if !info.text("director").isEmpty { Text("导演　" + info.text("director")) }
                    if !info.text("cast").isEmpty { Text("主演　" + info.text("cast")) }
                }.padding(.horizontal, 20).font(.subheadline)
                Rail(title: "相关推荐", items: app.catalog.suggested([film], kind: film.kind))
            }.padding(.bottom, 90)
        }.overlay(alignment: .topLeading) {
            Button {
                app.details = nil
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44).glassPanel()
            }
            .padding().accessibilityLabel("返回")
        }.task(id: film.id) {
            extra = (try? await app.api?.object("details", query: ["name": film.name, "year": film.year])) ?? [:]
        }
    }
}
