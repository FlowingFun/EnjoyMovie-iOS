import SwiftUI

struct Shelf: View {
    @Environment(Session.self) var app
    let title: String
    @State private var filter = "全部"
    @State private var order = "精选"
    @State private var progress = "全部状态"
    @State private var editing = false
    @State private var confirm = false
    @State private var remove: Film?
    @State private var period = "全部时间"
    private var history: Bool { title == "历史" }
    private var library: Bool { title == "电影" || title == "剧集" }
    private var filters: [String] {
        if !library { return ["全部", "电影", "剧集", "综艺", "动漫", "其他"] }
        if title == "电影" {
            return ["全部"] + (app.catalog.top.isEmpty ? [] : ["豆瓣 TOP 200"]) + [
                "剧情", "动作", "科幻", "悬疑", "爱情", "喜剧", "动画", "犯罪", "纪录",
            ]
        }
        return ["全部"] + app.catalog.shelves.regions
    }
    @State private var selection: Selection?
    private struct Selection {
        var revision: UUID
        var filter: String
        var order: String
        var items: [Film]
    }
    private var films: [Film] {
        if !library && !history {
            return filter == "全部" ? app.profile.favorites : app.profile.favorites.filter { $0.category == filter }
        }
        if history {
            let days = ["今天": 1, "近 7 天": 7, "近 30 天": 30][period]
            let calendar = Calendar.current
            let start = days.flatMap {
                calendar.date(byAdding: .day, value: 1 - $0, to: calendar.startOfDay(for: Date()))
            }
            let cutoff = start.map { Int($0.timeIntervalSince1970 * 1000) } ?? 0
            if cutoff == 0 && progress == "全部状态" && filter == "全部" { return app.profile.recent }
            return app.profile.recent.filter { x in
                if cutoff > 0 && app.profile.stamp(x, "recent") < cutoff { return false }
                if progress != "全部状态" {
                    let resumable = app.profile.position(x).number("time") > 0
                    if resumable != (progress == "未看完") { return false }
                }
                return filter == "全部" || x.category == filter
            }
        }
        if let selection, selection.revision == app.catalog.revision,
            selection.filter == filter, selection.order == order
        {
            return selection.items
        }
        return filter == "豆瓣 TOP 200" ? app.catalog.top : app.catalog.shelves.list(title, filter: filter)
    }
    private func updateOrder() async {
        guard library else { return }
        selection = nil
        guard order != "精选" else { return }
        let source = films
        let sort = order
        let revision = app.catalog.revision
        let criteria = filter
        let sorted = await Task.detached(priority: .userInitiated) {
            switch sort {
            case "年份从新到旧": return source.sorted { $0.year > $1.year }
            case "年份从旧到新": return source.sorted { $0.year < $1.year }
            default: return source.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
        }.value
        guard !Task.isCancelled else { return }
        selection = Selection(revision: revision, filter: criteria, order: sort, items: sorted)
    }
    @Environment(\.cinemaWidth) var width
    private var emptyShelf: Bool { history ? app.profile.recent.isEmpty : !library && app.profile.favorites.isEmpty }
    private func dropdown(_ value: String, _ values: [String], width: CGFloat, select: @escaping (String) -> Void)
        -> some View
    {
        let selected = value != values.first
        return Menu {
            ForEach(values, id: \.self) { label in
                Button { select(label) } label: {
                    if label == value { Label(label, systemImage: "checkmark") } else { Text(label) }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(value).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 10))
            }.padding(.horizontal, width < 96 ? 9 : 13).frame(width: width, height: 40)
                .foregroundStyle(selected ? app.palette.light : Color.white)
                .font(.system(size: 13, weight: .medium))
                .glassPanel(20, tint: selected ? app.palette.accent.opacity(0.18) : nil)
                .frame(height: 44).contentShape(Rectangle())
        }
    }
    private func heading(_ count: Int) -> some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 30, weight: .semibold, design: .serif))
                    if !emptyShelf && !editing {
                        Text("\(count) 部").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(
                            app.palette.light
                        ).monospacedDigit()
                    }
                }.lineLimit(1).minimumScaleFactor(0.78)
            }
            Spacer(minLength: 0)
            if library {
                dropdown(order, ["精选", "年份从新到旧", "年份从旧到新", "按影片名称"], width: min(123, width * 0.32)) { order = $0 }
            } else if history && !emptyShelf {
                if editing {
                    Button {
                        remove = nil
                        confirm = true
                    } label: {
                        Image(systemName: "trash").compactAction(Color(rgb: 0xff998f), height: 36)
                    }.accessibilityLabel("清空全部")
                }
                Button { editing.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: editing ? "checkmark" : "checklist").accessibilityHidden(true)
                        Text(editing ? "完成" : "管理")
                    }.compactAction(app.palette.light, height: 36)
                }
            }
        }.font(.system(size: 13)).padding(.trailing, 54).frame(height: 66)
    }
    private var choices: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if history {
                    let slot = min(128, floor((width * 0.9 - 14) / 3))
                    dropdown(filter == "全部" ? "全部类型" : filter, ["全部类型"] + Array(filters.dropFirst()), width: slot) {
                        filter = $0 == "全部类型" ? "全部" : $0
                    }
                    dropdown(period, ["全部时间", "今天", "近 7 天", "近 30 天"], width: slot) { period = $0 }
                    dropdown(progress, ["全部状态", "未看完", "无进度"], width: slot) { progress = $0 }
                } else {
                    ForEach(filters, id: \.self) { f in
                        Button {
                            filter = f
                        } label: {
                            Text(f).font(.system(size: 14, weight: filter == f ? .semibold : .regular))
                                .fixedSize().padding(.horizontal, 15).frame(height: 36)
                                .foregroundStyle(filter == f ? app.palette.light : Color.white.opacity(0.74))
                                .background(filter == f ? app.palette.accent.opacity(0.19) : .clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(filter == f ? app.palette.light.opacity(0.4) : .clear))
                                .frame(height: 44).contentShape(Rectangle())
                        }.accessibilityAddTraits(filter == f ? .isSelected : [])
                    }
                }
            }
        }.padding(.top, 4)
    }
    private var empty: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(-1...1, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 16).fill(app.palette.gradient.opacity(i == 0 ? 0.16 : 0.05))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.18)))
                        .frame(width: 77, height: 106).rotationEffect(.degrees(Double(i) * 15))
                        .offset(x: CGFloat(i) * 39, y: i == 0 ? -6 : 0)
                }
                Image(systemName: history ? "clock.arrow.circlepath" : library ? "film" : "heart")
                    .font(.system(size: 27)).foregroundStyle(app.palette.light).frame(width: 62, height: 62)
                    .glassPanel(32, interactive: false)
            }.padding(.bottom, 14).accessibilityHidden(true)
            Text(!emptyShelf ? "暂无符合条件的影片" : history ? "还没有观看记录" : "还没有收藏的影片")
                .font(.system(size: 18, weight: .bold)).frame(height: 28).padding(.top, 16)
            Text(!emptyShelf ? "请尝试其他筛选条件。" : history ? "开始观看后，可以在这里接着看。" : "轻点影片旁的爱心，即可加入收藏。")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.66)).frame(minHeight: 23).padding(.top, 8)
            Button {
                if emptyShelf {
                    app.tab = 1
                } else {
                    filter = "全部"
                    progress = "全部状态"
                    period = "全部时间"
                }
            } label: {
                Text(emptyShelf ? "浏览影片" : "重置筛选").font(.system(size: 14, weight: .semibold))
                    .frame(width: 120, height: 46).pearl()
            }.padding(.top, 24)
        }.frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.horizontal, 14).padding(.top, 88)
    }
    var body: some View {
        let list = films
        VStack(alignment: .leading, spacing: 0) {
            heading(list.count)
            if !editing && (library || !emptyShelf) { choices }
            if list.isEmpty {
                empty
            } else if history {
                LazyVStack(spacing: 14) {
                    ForEach(list) { film in
                        HStack(spacing: 8) {
                            ResultRow(film: film, history: true, editing: editing)
                            if editing {
                                Button {
                                    remove = film
                                    confirm = true
                                } label: {
                                    Image(systemName: "minus.circle").frame(width: 44, height: 44).contentShape(
                                        Rectangle())
                                }.accessibilityLabel("移除" + film.name).foregroundStyle(Color(rgb: 0xffa69e))
                            }
                        }
                    }
                }.padding(.top, 22)
            } else {
                if library, order == "精选", filter == "全部", let featured = list.first {
                    FeatureStrip(film: featured).padding(.top, 16).padding(.bottom, 24)
                    PosterGrid(films: list, skip: 1)
                } else {
                    PosterGrid(films: list, collection: !library).padding(.top, 20)
                }
            }
        }.padding(.top, 8).padding(.horizontal, width * 0.05)
            .confirmationDialog(
                remove.map { "移除《\($0.name)》的观看记录和进度？" } ?? "清空全部历史和进度，包括筛选外的影片？",
                isPresented: $confirm, titleVisibility: .visible
            ) {
                Button("确认移除", role: .destructive) { app.remove(remove) }
                Button("取消", role: .cancel) {}
            }
            .task(id: "\(app.catalog.revision)-\(order)-\(filter)") { await updateOrder() }
            .onChange(of: list.isEmpty) { _, empty in if empty { editing = false } }
            .onChange(of: app.topOnly, initial: true) { _, showTop in
                if showTop && title == "电影" {
                    filter = "豆瓣 TOP 200"
                    app.topOnly = false
                }

            }
    }
}

extension View {
    func chip(_ selected: Color? = nil) -> some View {
        self.font(.system(size: 13, weight: .medium))
            .foregroundStyle(selected == nil ? Color.white.opacity(0.87) : Color.ink)
            .background(selected ?? Color.white.opacity(0.07), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(selected == nil ? 0.09 : 0.44), lineWidth: 0.65))
            .contentShape(Capsule())
    }
}

struct FeatureStrip: View {
    @Environment(Session.self) private var app
    @Environment(\.cinemaWidth) private var width
    let film: Film
    var body: some View {
        Button {
            app.playing = film
        } label: {
            ZStack(alignment: .bottomLeading) {
                Artwork(film: film, wide: true, large: true, focalY: 0.32)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .black.opacity(0.87)], startPoint: .top, endPoint: .bottom)
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text([film.year, film.genre.isEmpty ? film.kind : film.genre].joined(separator: "   ·   "))
                            .font(.system(size: 12, weight: .medium)).lineLimit(1).foregroundStyle(.white.opacity(0.8))
                        Text(film.name).font(.system(size: 26, weight: .semibold, design: .serif)).lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill").frame(width: 48, height: 48).glassPanel(
                        24, tint: app.palette.accent.opacity(0.22))
                }.foregroundStyle(.white).padding(19)
            }.frame(height: min(315, width * 0.54)).clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
                .contentShape(RoundedRectangle(cornerRadius: 24))
        }.contentShape(RoundedRectangle(cornerRadius: 24)).contextMenu {
            Button("详情") { app.details = film }
            Button(app.profile.saved(film) ? "取消收藏" : "收藏") { app.favorite(film) }
        }
    }
}

struct PosterGrid: View {
    @Environment(\.cinemaWidth) var width
    let films: [Film]
    var collection = false
    var skip = 0
    var body: some View {
        // A lazy row has a constant-time identity even in very large libraries.
        // Only visible rows enumerate their film IDs and build poster views.
        let columns = collection ? max(2, Int(width / 181)) : max(3, Int(width / 137))
        let count = max(0, films.count - skip)
        let cell = max(1, (width * 0.9 - CGFloat(columns - 1) * 11) / CGFloat(columns))
        LazyVStack(alignment: .leading, spacing: 22) {
            ForEach(0..<((count + columns - 1) / columns), id: \.self) { row in
                let start = skip + row * columns
                let end = min(start + columns, films.count)
                HStack(alignment: .top, spacing: 11) {
                    ForEach(films[start..<end]) { film in
                        Tile(film: film, metadata: true).frame(width: cell)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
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
            let day =
                cal.isDateInToday(date)
                ? "今天"
                : cal.isDateInYesterday(date)
                    ? "昨天" : "\(cal.component(.month,from:date))月\(cal.component(.day,from:date))日"
            return [film.kind, day].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return [film.year, film.kind].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        Button {
            app.playing = film
        } label: {
            let position = app.profile.position(film)
            HStack(spacing: editing ? 9 : 14) {
                Artwork(film: film, wide: true).aspectRatio(16 / 9, contentMode: .fit).frame(
                    width: min(190, width * (editing ? 0.29 : 0.36))
                )
                .overlay(alignment: .bottomLeading) {
                    if let fraction = ResumePoint(position)?.fraction {
                        GeometryReader { geo in
                            app.palette.gradient.frame(width: geo.size.width * fraction)
                        }.frame(height: 3).background(.white.opacity(0.28))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 8) {
                    Text(film.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                    if ResumePoint(position) != nil {
                        Text(progressText(position, film)).font(.system(size: 12, weight: .medium)).foregroundStyle(
                            app.palette.light)
                    }
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 6).contentShape(Rectangle())

        }.accessibilityHint("播放影片").contextMenu { Button("详情") { app.details = film } }
    }
}

struct SearchBarBounds: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

struct Search: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            Text("推荐搜索").font(.system(size: 23, weight: .semibold, design: .serif))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 3) {
                let words = ["霸王别姬", "琅琊榜", "无间道", "漫长的季节", "花样年华", "大明王朝1566"]
                ForEach(words.indices, id: \.self) { i in
                    let word = words[i]
                    Button {
                        input = word
                        focus = false
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.up.left").font(.system(size: 12)).foregroundStyle(app.palette.light)
                                .accessibilityHidden(true)
                            Text(word).font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.78)
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }

                }
            }
        }
    }
    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 21, weight: .semibold, design: .serif)).frame(height: 36).padding(.bottom, 18)
    }
    private var field: some View {
        HStack(spacing: 10) {
            if focus {
                Button { focus = false } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 18)).foregroundStyle(app.palette.light)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("收起键盘").padding(.leading, -13).padding(.trailing, -10)
            } else {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.88)).font(.system(size: 17))
            }
            TextField("搜索电影或剧集", text: $input, prompt: Text("搜索电影或剧集").foregroundStyle(.white.opacity(0.63)))
                .font(.system(size: 16)).focused($focus).submitLabel(.search).onSubmit { focus = false }
            if !input.isEmpty {
                Button {
                    input = ""
                    focus = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(app.palette.light)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("清空搜索").padding(.horizontal, -5)
            }
            Button("取消") {
                focus = false
                input = ""
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    app.tab = app.previousTab
                }
            }.font(.system(size: 14)).foregroundStyle(app.palette.light).frame(width: 45, height: 45)
        }.padding(.leading, 17).padding(.trailing, 12).frame(height: 48)
            .glassPanel(26, interactive: false, tint: app.palette.accent.opacity(0.12))
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: SearchBarBounds.self, value: geometry.frame(in: .global))
                }
            }
            .padding(.trailing, 53).padding(.top, 18).padding(.bottom, 26)
    }
    var body: some View {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            Section {
                if term.isEmpty {
                    suggestions.padding(.bottom, 26)
                    Rail(title: "经典电影", items: Array(Film.classics.prefix(10))).padding(.horizontal, -width * 0.05)
                        .padding(.bottom, 28)
                    Rail(title: "经典剧集", items: Array(Film.classics.dropFirst(10))).padding(.horizontal, -width * 0.05)
                } else if !results.isEmpty || loading {
                    HStack {
                        heading(loading && results.isEmpty ? "正在搜索" : "搜索结果 · \(results.count) 部")
                        if loading {
                            ProgressView().controlSize(.small).tint(app.palette.light)
                                .frame(height: 36).padding(.bottom, 18)
                        }
                    }
                    ForEach(results) { film in ResultRow(film: film).padding(.bottom, 14) }
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(systemName: failed ? "wifi.exclamationmark" : "magnifyingglass")
                            .font(.system(size: 34, weight: .light)).foregroundStyle(app.palette.light)
                        Text(failed ? "搜索暂时不可用" : "未找到与「\(term)」相关的影片").font(.system(size: 20, weight: .bold)).frame(
                            minHeight: 31).lineLimit(3).truncationMode(.middle)
                        if failed {
                            Button { retry += 1 } label: { Label("重新搜索", systemImage: "arrow.clockwise").compactAction(app.palette.light) }
                        } else {
                            Text("请核对影片名称，或尝试用其他译名搜索。").font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(.top, 12).padding(.bottom, 38)
                    suggestions
                }
            } header: {
                field
            }
        }.padding(.horizontal, width * 0.05).onChange(of: focus) { _, v in typing = v }
            .onChange(of: typing) { _, value in if !value { focus = false } }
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
