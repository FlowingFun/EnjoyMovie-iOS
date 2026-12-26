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
    private let regions = [
        "国产": ["国产", "内地", "大陆"], "欧美": ["欧美", "美国", "英国", "美剧", "英剧"],
        "日韩": ["日韩", "韩国", "日本", "韩剧", "日剧"], "港台": ["港澳", "香港", "台湾"], "纪录": ["纪录", "记录"],
    ]
    private var filters: [String] {
        if history { return ["全部", "电影", "剧集", "综艺", "动漫", "其他"] }
        if title == "电影" {
            return ["全部"] + (app.catalog.top.isEmpty ? [] : ["豆瓣 TOP 200"]) + [
                "剧情", "动作", "科幻", "悬疑", "爱情", "喜剧", "动画", "犯罪", "纪录",
            ]
        }
        let tags = app.catalog.all.filter(\.series).map { $0.genre + $0.data.text("country") }.joined(separator: " ")
        return ["全部"]
            + ["国产", "欧美", "日韩", "港台", "动漫"].filter { label in
                (regions[label] ?? [label]).contains { tags.contains($0) }
            }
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
    @Environment(\.cinemaWidth) var width
    private var emptyShelf: Bool { history ? app.profile.recent.isEmpty : !library && app.profile.favorites.isEmpty }
    private func dropdown(_ value: String, _ values: [String], width: CGFloat, select: @escaping (String) -> Void)
        -> some View
    {
        Menu {
            ForEach(values, id: \.self) { label in Button(label) { select(label) } }
        } label: {
            HStack(spacing: 3) {
                Text(value).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 10))
            }.padding(.horizontal, 10).frame(width: width, height: 36).chip()
        }
    }
    private func heading(_ count: Int) -> some View {
        HStack(spacing: 9) {
            Text(title).font(.system(size: library || (history && !emptyShelf) ? 23 : 18, weight: .bold))
            if library || (history && !emptyShelf) {
                Text("\(count) 部").foregroundStyle(.white.opacity(0.65))
            }
            Spacer(minLength: 0)
            if library {
                dropdown(order, ["精选", "年份从新到旧", "年份从旧到新", "按影片名称"], width: min(123, width * 0.32)) { order = $0 }
            } else if history && !emptyShelf {
                if editing {
                    Button("清空全部") {
                        remove = nil
                        confirm = true
                    }.foregroundStyle(Color(rgb: 0xff998f))
                }
                Button(editing ? "完成" : "管理") { editing.toggle() }.foregroundStyle(app.palette.light).frame(
                    width: 45, height: 45)
            }
        }.font(.system(size: 13)).padding(.trailing, 56).frame(height: 62)
    }
    private var choices: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if history {
                    dropdown(filter == "全部" ? "全部类型" : filter, filters, width: 88) { filter = $0 }
                    dropdown(period, ["全部时间", "今天", "近 7 天", "近 30 天"], width: 88) { period = $0 }
                    Button("未看完") { unfinished.toggle() }.padding(.horizontal, 10).frame(height: 35).chip(
                        unfinished ? app.palette.light : nil)
                } else {
                    ForEach(filters, id: \.self) { f in
                        Button(f) { filter = f }.padding(.horizontal, 13).frame(height: 35).chip(
                            filter == f ? app.palette.light : nil)
                    }
                }
            }
        }.padding(.top, 9)
    }
    private var empty: some View {
        VStack(spacing: 0) {
            Image(systemName: history ? "clock.arrow.circlepath" : library ? "film" : "heart")
                .font(.system(size: 27)).foregroundStyle(app.palette.light).frame(width: 62, height: 62)
                .background(app.palette.accent.opacity(0.16), in: Circle())
            Text(!emptyShelf ? "暂无符合条件的影片" : history ? "还没有观看记录" : "还没有收藏的影片")
                .font(.system(size: 18, weight: .bold)).frame(height: 28).padding(.top, 16)
            Text(!emptyShelf ? "请尝试其他筛选条件。" : history ? "开始观看后，可以在这里接着看。" : "在详情页或播放页轻点爱心，收藏喜欢的影片。")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.66)).frame(minHeight: 23).padding(.top, 8)
            Button {
                if emptyShelf {
                    app.tab = 1
                } else {
                    filter = "全部"
                    unfinished = false
                    period = "全部时间"
                }
            } label: {
                Text(emptyShelf ? "浏览影片" : "重置筛选").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.ink).frame(width: 96, height: 44).background(
                        app.palette.gradient, in: Capsule())
            }.padding(.top, 24)
        }.frame(maxWidth: .infinity).padding(.top, 111)
    }
    var body: some View {
        let list = films
        VStack(alignment: .leading, spacing: 0) {
            heading(list.count)
            if library || history && !emptyShelf { choices }
            if list.isEmpty {
                empty
            } else if history {
                LazyVStack(spacing: 14) {
                    ForEach(list) { film in
                        HStack(spacing: 8) {
                            ResultRow(film: film, history: true, editing: editing)
                            if editing {
                                Button("移除") {
                                    remove = film
                                    confirm = true
                                }.font(.system(size: 13)).frame(width: 45, height: 44).foregroundStyle(
                                    Color(rgb: 0xff998f))
                            }
                        }
                    }
                }.padding(.top, 22)
            } else {
                PosterGrid(films: list).padding(.top, library ? 17 : 13)
            }
        }.padding(.top, 8).padding(.horizontal, width * 0.05)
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

extension View {
    func chip(_ selected: Color? = nil) -> some View {
        self.font(.system(size: 13, weight: selected == nil ? .regular : .semibold))
            .foregroundStyle(selected ?? .white.opacity(0.89))
            .background(
                (selected ?? .white).opacity(selected == nil ? 0.047 : 0.10), in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.08), lineWidth: 0.65))
    }
}

struct PosterGrid: View {
    @Environment(\.cinemaWidth) var width
    let films: [Film]
    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: max(3, Int(width / 137))), spacing: 18
        ) {
            ForEach(films) { Tile(film: $0, metadata: true) }
        }
    }
}

struct ProgressBadge: View {
    let pos: Object
    let film: Film
    @Environment(Session.self) var app
    var body: some View {
        if pos.number("time") > 0 {
            Text(progressText(pos, film)).font(.system(size: 11)).foregroundStyle(.white).lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.bottom, 9).frame(height: 45, alignment: .bottom)
                .background(
                    LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                )
                .overlay(alignment: .bottomLeading) {
                    if pos.number("duration") > 0 {
                        GeometryReader { geo in
                            app.palette.gradient.frame(
                                width: geo.size.width * min(1, pos.number("time") / pos.number("duration")))
                        }.frame(height: 3).background(.white.opacity(0.18))
                    }
                }
        }
    }
}

struct ResultRow: View {
    @Environment(Session.self) var app
    @Environment(\.cinemaWidth) var width
    let film: Film
    var history = false
    var editing = false
    var subtitle: String {
        let stamp = app.profile.stamp(film, "recent")
        if history && stamp > 0 {
            let date = Date(timeIntervalSince1970: Double(stamp) / 1000)
            let cal = Calendar.current
            return "\(film.kind) · \(cal.component(.month,from:date))月\(cal.component(.day,from:date))日"
        }
        return [film.year, film.kind].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        Button {
            app.playing = film
        } label: {
            HStack(spacing: editing ? 9 : 14) {
                Artwork(film: film, wide: true).aspectRatio(16 / 9, contentMode: .fit).frame(
                    width: min(190, width * (editing ? 0.29 : 0.36))
                )
                .overlay(alignment: .bottom) { ProgressBadge(pos: app.profile.position(film), film: film) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 8) {
                    Text(film.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { Button("详情") { app.details = film } }
    }
}

private struct SuggestionLayout: Layout {
    func cells(_ views: Subviews, _ width: CGFloat) -> ([CGPoint], CGFloat) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var h: CGFloat = 0
        var points = [CGPoint]()
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += h + 8
                h = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + 8
            h = max(h, size.height)
        }
        return (points, y + h)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 350
        return CGSize(width: width, height: cells(subviews, width).1)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, cells(subviews, bounds.width).0) {
            view.place(at: CGPoint(x: point.x + bounds.minX, y: point.y + bounds.minY), proposal: .unspecified)
        }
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
    @Environment(\.cinemaWidth) var width
    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐搜索").font(.system(size: 16, weight: .bold)).frame(height: 25)
            SuggestionLayout {
                ForEach(["霸王别姬", "琅琊榜", "无间道", "漫长的季节", "花样年华", "大明王朝1566"], id: \.self) { word in
                    Button(word) {
                        input = word
                        focus = false
                    }.padding(.horizontal, 10).frame(height: 37).chip()
                }
            }
        }
    }
    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 19, weight: .bold)).frame(height: 36).padding(.bottom, 18)
    }
    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.88)).font(.system(size: 17))
            TextField("搜索电影或剧集", text: $input, prompt: Text("搜索电影或剧集").foregroundStyle(.white.opacity(0.63)))
                .font(.system(size: 16)).focused($focus).submitLabel(.search).onSubmit { focus = false }
            Button("取消") {
                focus = false
                input = ""
                app.tab = app.previousTab
            }.font(.system(size: 14)).foregroundStyle(app.palette.light).frame(width: 45, height: 45)
        }.padding(.leading, 17).padding(.trailing, 12).frame(height: 48)
            .background(Color(rgb: 0x19171c).opacity(0.82), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.18)))
            .padding(.trailing, 53).padding(.top, 18).padding(.bottom, 26)
    }
    var body: some View {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            Section {
                if term.isEmpty {
                    suggestions.padding(.bottom, 26)
                    heading("经典电影")
                    PosterGrid(films: Array(Film.classics.prefix(10))).padding(.bottom, 26)
                    heading("经典剧集")
                    PosterGrid(films: Array(Film.classics.dropFirst(10)))
                } else if !results.isEmpty || loading {
                    HStack {
                        heading("搜索结果 · \(results.count) 部")
                        if loading { ProgressView() }
                    }
                    ForEach(results) { film in ResultRow(film: film).padding(.bottom, 14) }
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(failed ? "搜索暂时不可用" : "未找到与「\(term)」相关的影片").font(.system(size: 20, weight: .bold)).frame(
                            minHeight: 31)
                        if failed {
                            Button("重新搜索") { retry += 1 }
                        } else {
                            Text("请核对影片名称，或尝试用其他译名搜索。").font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                                .frame(height: 20)
                        }
                    }.padding(.top, 20).padding(.bottom, 54)
                    suggestions
                }
            } header: {
                field
            }
        }.padding(.horizontal, width * 0.05).onChange(of: focus) { _, v in typing = v }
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
