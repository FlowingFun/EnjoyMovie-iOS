import SwiftUI

struct Shelf: View {
    @Environment(Session.self) var app
    let title: String
    @State private var filter = "全部"
    @State private var order = "精选"
    @State private var unfinished = false
    @State private var editing = false
    @State private var confirm = false
    @State private var remove: Film?
    @State private var period = "全部时间"
    private var history: Bool { title == "历史" }
    private var library: Bool { title == "电影" || title == "剧集" }
    private var filters: [String] {
        if history { return ["全部", "电影", "剧集", "综艺", "动漫", "其他"] }
        if title == "电影" { return ["全部", "豆瓣 TOP 200", "剧情", "动作", "科幻", "悬疑", "爱情", "喜剧", "动画", "犯罪", "纪录"] }
        return ["全部", "国产", "欧美", "日韩", "港台", "动漫"]
    }
    private var films: [Film] {
        if !library && !history { return app.profile.favorites }
        if history {
            let days = ["今天": 1, "近 7 天": 7, "近 30 天": 30][period]
            return app.profile.recent.filter { x in
                if let days,
                    let date = Calendar.current.date(
                        byAdding: .day, value: 1 - days, to: Calendar.current.startOfDay(for: Date())),
                    app.profile.stamp(x, "recent") < Int(date.timeIntervalSince1970 * 1000)
                {
                    return false
                }
                if unfinished && app.profile.position(x).number("time") <= 0 { return false }
                return filter == "全部" || x.category == filter
            }
        }
        let regions = [
            "国产": ["国产", "内地", "大陆"], "欧美": ["欧美", "美国", "英国", "美剧", "英剧"],
            "日韩": ["日韩", "韩国", "日本", "韩剧", "日剧"], "港台": ["港澳", "香港", "台湾"], "纪录": ["纪录", "记录"],
        ]
        var list =
            filter == "豆瓣 TOP 200"
            ? app.catalog.top
            : app.catalog.all.filter { x in
                guard x.kind == title else { return false }
                let tags = x.genre + x.data.text("country")
                return filter == "全部" || (regions[filter] ?? [filter]).contains { tags.contains($0) }
            }
        switch order {
        case "年份从新到旧": list.sort { $0.year > $1.year }
        case "年份从旧到新": list.sort { $0.year < $1.year }
        case "按影片名称": list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        default: break
        }
        return list
    }
    var body: some View {
        let list = films
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.title2.bold())
                Text("\(list.count) 部").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if library {
                    Menu(order) {
                        ForEach(["精选", "年份从新到旧", "年份从旧到新", "按影片名称"], id: \.self) { label in
                            Button(label) { order = label }
                        }
                    }
                }
                if history {
                    Menu(period) {
                        ForEach(["全部时间", "今天", "近 7 天", "近 30 天"], id: \.self) { p in Button(p) { period = p } }
                    }
                    Button(editing ? "完成" : "管理") { editing.toggle() }
                }
            }.font(.footnote).padding(.trailing, 48).frame(height: 62)
            if library || history {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        if history {
                            Button("未看完") { unfinished.toggle() }.font(.subheadline)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(
                                    unfinished ? app.palette.accent.opacity(0.18) : .white.opacity(0.08), in: Capsule()
                                )
                                .foregroundStyle(unfinished ? app.palette.light : .white)
                        }
                        ForEach(filters, id: \.self) { f in
                            Button(f) { filter = f }.font(.subheadline)
                                .foregroundStyle(filter == f ? app.palette.light : .white)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(
                                    filter == f ? app.palette.accent.opacity(0.18) : .white.opacity(0.08), in: Capsule()
                                )
                        }
                    }
                }
            }
            if history && editing {
                Button("清空全部历史", role: .destructive) {
                    remove = nil
                    confirm = true
                }
            }
            if list.isEmpty {
                ContentUnavailableView {
                    Label(
                        history ? "还没有观看记录" : library ? "暂无影片" : "还没有收藏的影片",
                        systemImage: history ? "clock" : "film")
                } actions: {
                    if history && !app.profile.recent.isEmpty {
                        Button("重置筛选") {
                            filter = "全部"
                            unfinished = false
                            period = "全部时间"
                        }
                    } else {
                        Button("浏览影片") { app.tab = 1 }
                    }
                }.padding(.top, 70)
            } else if history {
                LazyVStack(spacing: 14) {
                    ForEach(list) { film in
                        HStack {
                            ResultRow(film: film)
                            if editing {
                                Button(role: .destructive) {
                                    remove = film
                                    confirm = true
                                } label: {
                                    Image(systemName: "trash").padding(8)
                                }
                            }
                        }
                    }
                }
            } else {
                PosterGrid(films: list)
            }
        }.padding(.horizontal, 18)
            .confirmationDialog(
                remove.map { "移除《\($0.name)》的观看记录和进度？" } ?? "清空全部历史和进度，包括筛选外的影片？",
                isPresented: $confirm, titleVisibility: .visible
            ) {
                Button("确认移除", role: .destructive) { app.remove(remove) }
                Button("取消", role: .cancel) {}
            }
            .task {
                if app.topOnly && title == "电影" {
                    filter = "豆瓣 TOP 200"
                    app.topOnly = false
                }
                if library { await app.discover() }
            }
    }
}

struct PosterGrid: View {
    let films: [Film]
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 86, maximum: 158), spacing: 10)], alignment: .leading, spacing: 16
        ) {
            ForEach(films) { Tile(film: $0) }
        }
    }
}

struct ResultRow: View {
    @Environment(Session.self) var app
    let film: Film
    var body: some View {
        let pos = app.profile.position(film)
        Button {
            app.playing = film
        } label: {
            HStack(spacing: 14) {
                Artwork(film: film, wide: true).frame(width: 120, height: 68).clipShape(
                    RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    Text(film.name).font(.headline).lineLimit(2)
                    Text(
                        [film.year, film.kind, pos.isEmpty ? "" : progressText(pos, film)].filter { !$0.isEmpty }
                            .joined(
                                separator: " · ")
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { Button("详情") { app.details = film } }
    }
}

struct Search: View {
    @Environment(Session.self) var app
    @Binding var typing: Bool
    @FocusState private var focus: Bool
    @State private var input = ""
    @State private var loading = false
    @State private var failed = false
    @State private var results = [Film]()
    @State private var retry = 0
    var body: some View {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        LazyVStack(alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
            Section {
                if term.isEmpty {
                    Text("推荐搜索").font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(app.catalog.picks.prefix(10)) { film in
                                Button(film.name) {
                                    input = film.name
                                    focus = false
                                }.font(.footnote).padding(10).glassPanel()
                            }
                        }
                    }
                    Text("经典电影").font(.headline)
                    PosterGrid(films: Array(Film.classics.prefix(10)))
                    Text("经典剧集").font(.headline)
                    PosterGrid(films: Array(Film.classics.dropFirst(10)))
                } else {
                    HStack {
                        Text("搜索结果 · \(results.count) 部").font(.headline)
                        if loading { ProgressView() }
                    }
                    ForEach(results) { film in ResultRow(film: film) }
                    if !loading && results.isEmpty {
                        Text(failed ? "搜索暂时不可用" : "未找到相关影片，请尝试其他译名。")
                        if failed { Button("重新搜索") { retry += 1 } }
                    }
                }
            } header: {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("搜索影片", text: $input).focused($focus).submitLabel(.search).onSubmit { focus = false }
                    if !input.isEmpty {
                        Button {
                            input = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                    }
                }.padding(.horizontal, 15).frame(height: 46).glassPanel().padding(.trailing, 52).frame(height: 64)
                    .background(Color.base)
            }
        }.padding(.horizontal, 18).onChange(of: focus) { _, v in typing = v }
            .onDisappear { typing = false }
            .task(id: "\(retry):\(term)") {
                results = []
                failed = false
                loading = false
                guard let api = app.api, !term.isEmpty else { return }
                loading = true
                var seen = Set<TitleKey>()
                var rows: [Object] = []
                do {
                    try await Task.sleep(for: .milliseconds(280))
                    try await api.search(["q": String(term.prefix(60))]) { part in
                        guard !Task.isCancelled else { return }
                        rows.append(contentsOf: part.items("routes"))
                        for row in part.items("cards") {
                            let film = Film(row)
                            if seen.insert(film.routeKey).inserted { results.append(film) }
                        }
                    }
                    if !Task.isCancelled && app.api?.token == api.token { app.rememberRoutes(rows) }
                } catch Failure.expired { app.handle(Failure.expired, api) } catch {
                    if !Task.isCancelled { failed = true }
                }
                if !Task.isCancelled { loading = false }
            }
    }
}
