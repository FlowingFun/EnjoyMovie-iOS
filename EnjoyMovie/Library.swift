import Foundation

typealias Object = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String {
        self[key] as? String ?? (self[key] as? NSNumber)?.stringValue ?? ""
    }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func number(_ key: String) -> Double { (self[key] as? NSNumber)?.doubleValue ?? 0 }
    func items(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
}

struct ResumePoint {
    let seconds: Int
    let duration: Int
    init?(_ position: Object) {
        let time = position.number("time")
        let total = position.number("duration")
        guard time.isFinite, time >= 1, time < Double(Int.max) else { return nil }
        seconds = Int(time)
        duration = total.isFinite && total > 0 && total < Double(Int.max) ? Int(total) : 0
    }
    var fraction: Double? {
        duration > seconds ? Double(seconds) / Double(duration) : nil
    }
    var caption: String {
        if duration > seconds { return "剩余 \((duration - seconds - 1) / 60 + 1) 分钟" }
        return seconds < 60 ? "已看 \(seconds) 秒" : "已看 \(seconds / 60) 分钟"
    }
}

struct TitleKey: Hashable {
    let name: String
    let year: String
    // Reuse one process-local hash across catalog, favorites and progress.
    // Always compare both fields on a hash match. Never persist this value.
    private let cachedHash: Int
    init(name: String, year: String) {
        self.name = name
        self.year = year
        var hasher = Hasher()
        hasher.combine(name)
        hasher.combine(year)
        cachedHash = hasher.finalize()
    }
    func hash(into hasher: inout Hasher) { hasher.combine(cachedHash) }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.cachedHash == rhs.cachedHash && lhs.name == rhs.name && lhs.year == rhs.year
    }
}

struct Film: Identifiable {
    let id: TitleKey
    var data: Object
    var name: String { id.name }
    var year: String { id.year }
    var kind: String { data.text("kind") }
    var series: Bool { kind.contains("剧") && !kind.contains("片") }
    var category: String {
        if ["综艺", "晚会", "真人秀"].contains(where: kind.contains) { return "综艺" }
        if kind.contains("动漫") || kind.contains("动画剧") { return "动漫" }
        if series { return "剧集" }
        return kind.contains("电影") || kind.hasSuffix("片") ? "电影" : "其他"
    }
    var genre: String { data.text("genre") }
    var routeKey: TitleKey {
        TitleKey(name: name.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }, year: year)
    }
    init(_ row: Object) {
        var year = row.text("year").trimmingCharacters(in: .whitespaces)
        if year.count > 4, year.range(of: #"^\d{4}\s*[-–—~至]"#, options: .regularExpression) != nil {
            year = String(year.prefix(4))
        }
        id = TitleKey(name: row.text("name"), year: year)
        data = (row["meta"] as? Object ?? [:]).merging(row) { _, b in b }
    }
    var pictures: [String] {
        ((data["covers"] as? [String] ?? []) + [data.text("pic"), data.text("alternate")]).filter { !$0.isEmpty }
    }
    var portrait: String {
        guard backdrop.hasPrefix("art/"), let id = Int(backdrop.dropFirst(4).prefix(while: { $0.isNumber })),
            [1, 2, 3, 21, 22].contains(id)
        else { return backdrop }
        return "art/\(100+id).webp?v=1"
    }
    var backdrop: String {
        let path = data.text("backdrop")
        if path.isEmpty || path.hasPrefix("art/") || path.hasPrefix("https://") { return path }
        return "https://image.tmdb.org/t/p/w780/" + path
    }
    var card: Object { ["kind": kind, "pic": String(data.text("pic").prefix(512))] }

    static let classics: [Film] = {
        let names = "星际穿越 沙丘2 盗梦空间 蝙蝠侠：黑暗骑士 奥本海默 楚门的世界 千与千寻 寄生虫 肖申克的救赎 机器人总动员 绝命毒师 权力的游戏 怪奇物语 老友记 风骚律师 最后生还者 黑镜"
            .components(separatedBy: " ")
        let years = "2014 2024 2010 2008 2023 1998 2001 2019 1994 2008 2008 2011 2016 1994 2015 2023 2011".components(
            separatedBy: " ")
        let art = [1, 3, 2, 21, 22]
        let english = ["INTERSTELLAR", "DUNE · PART TWO", "INCEPTION", "THE DARK KNIGHT", "OPPENHEIMER"]
        let genres = ["科幻 · 冒险", "科幻 · 冒险", "科幻 · 悬疑", "动作 · 犯罪", "剧情 · 传记"]
        let times = ["2 小时 49 分", "2 小时 46 分", "2 小时 28 分", "2 小时 32 分", "3 小时"]
        let summaries = [
            "地球日渐荒芜，库珀穿越虫洞寻找新家园，留在地球的女儿也在寻找拯救人类的答案。",
            "在沙漠星球厄拉科斯，保罗与弗雷曼人并肩作战，必须在挚爱与族人的未来之间做出选择。",
            "一支能够潜入梦境的队伍接下委托，要将一个念头植入目标的潜意识深处。",
            "蝙蝠侠与检察官携手整顿哥谭市的犯罪势力，小丑的出现却打破了他们的计划。",
            "物理学家奥本海默带领团队研制原子弹，并在战后面对这项发明带来的深远影响。",
        ]
        return names.indices.map { i in
            var row: Object = [
                "name": names[i], "year": years[i], "kind": i < 10 ? "电影" : "剧集", "pic": "art/\(i+4).webp?v=1",
            ]
            if i < 5 {
                row["backdrop"] = "art/\(art[i]).webp?v=1"
                row["english"] = english[i]
                row["genre"] = genres[i]
                row["duration"] = times[i]
                row["description"] = summaries[i]
            }
            if i >= 10 { row["country"] = "欧美" }
            return Film(row)
        }
    }()
    static let features = [1, 0, 3, 4, 2].map { classics[$0] }
}

struct Snapshot {
    let catalog: Catalog
    let viewer: Object
    let prefs: Object
    let rows: [[Any]]
    let now: Int
    init(_ data: Data) throws {
        let header = Data("'use strict';const initial=".utf8)
        guard data.starts(with: header), let end = data.lastIndex(of: 125),
            end > header.count,
            let json = try JSONSerialization.jsonObject(with: data[header.count...end]) as? Object,
            let user = json["viewer"] as? Object, user["id"] is Int,
            let options = json["prefs"] as? Object, let clock = json["now"] as? Int,
            let profile = json["rows"] as? [[Any]]
        else { throw URLError(.cannotParseResponse) }
        viewer = user
        prefs = options
        now = clock
        rows = profile
        catalog = Catalog(json)
    }
}

struct Catalog {
    var aliases = [TitleKey: String]()
    var picks: [Film]
    var top: [Film]
    private(set) var all = [Film]()
    private var index = [TitleKey: Int]()
    private(set) var shelves = ShelfIndex()
    private(set) var revision = UUID()
    init(_ data: Object = [:]) {
        for row in data["ids"] as? [[Any]] ?? [] where row.count == 3 {
            let key = Film(["name": row[0], "year": row[1]]).routeKey
            aliases[key] = String(describing: row[2])
        }
        picks = data.items("picks").map(Film.init)
        top = data.items("top").map(Film.init)
        add(Film.classics + top + picks)
    }
    mutating func add(_ list: [Film]) {
        for film in list where !film.name.isEmpty {
            if let i = index[film.id] {
                var current = all[i]
                let covers = current.pictures + film.pictures
                current.data.merge(film.data) { old, _ in old }
                current.data["covers"] = covers
                all[i] = current
            } else {
                index[film.id] = all.count
                all.append(film)
            }
        }
        shelves = ShelfIndex(all)
        revision = UUID()
    }
    func lookup(_ film: Film) -> Film { index[film.id].map { all[$0] } ?? film }
    func related(_ film: Film) -> [Film] {
        // Provider labels such as 动作片 and 国产剧 are narrower than shelf categories.
        let category = film.category
        var used: Set<TitleKey> = [film.routeKey]
        var list = [Film]()
        func append(_ candidates: [Film]) {
            for candidate in candidates {
                if list.count == 12 { return }
                let key = candidate.routeKey
                if let alias = aliases[film.routeKey], aliases[key] == alias { continue }
                if used.insert(key).inserted { list.append(candidate) }
            }
        }
        append(suggested([film], kind: category))
        append(Film.classics.filter { $0.category == category })
        if list.isEmpty {
            append(suggested([film]))
            append(Film.classics)
        }
        return list
    }
    func suggested(_ seeds: [Film], kind: String? = nil) -> [Film] {
        let seen = Set(seeds.map(\.id))
        var weights: [String: Int] = [:]
        func tags(_ film: Film) -> [String] {
            [film.kind]
                + film.genre.components(separatedBy: CharacterSet(charactersIn: " ·,，/、")).filter { !$0.isEmpty }
        }
        for seed in seeds.prefix(30) {
            for tag in tags(lookup(seed)) { weights[tag, default: 0] += 1 }
        }
        let pool = picks.filter { !seen.contains($0.id) && (kind == nil ? !$0.backdrop.isEmpty : $0.category == kind) }
        let ranked = pool.map { film in
            (film, tags(film).reduce(0) { $0 + (weights[$1] ?? 0) })
        }.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            let first = a.0.data.number("rating")
            let second = b.0.data.number("rating")
            return first == second ? a.0.data.number("votes") > b.0.data.number("votes") : first > second
        }
        return ranked.prefix(12).map { $0.0 }
    }
}

// Built once with the catalog, outside the SwiftUI update cycle. Arrays share
// their storage until a user explicitly requests a different sort order.
struct ShelfIndex {
    private static let regions = [
        ("国产", ["国产", "内地", "大陆"]), ("欧美", ["欧美", "美国", "英国", "美剧", "英剧"]),
        ("日韩", ["日韩", "韩国", "日本", "韩剧", "日剧"]), ("港台", ["港澳", "香港", "台湾"]), ("动漫", ["动漫"]),
    ]
    // A new index owns its own cache. Only requested genres keep a filtered array.
    private final class Matches {
        let items: [Film]
        init(_ items: [Film]) { self.items = items }
    }
    private let genres = NSCache<NSString, Matches>()
    private var movies = [Film]()
    private var series = [Film]()
    private var tags = [String: [Film]]()
    var regions: [String] { Self.regions.map { $0.0 }.filter { tags[$0] != nil } }
    init(_ all: [Film] = []) {
        genres.countLimit = 9
        for film in all {
            if film.kind == "电影" {
                movies.append(film)
            } else if film.kind == "剧集" {
                series.append(film)
                let labels = film.genre + film.data.text("country")
                for (tag, words) in Self.regions where words.contains(where: labels.contains) {
                    tags[tag, default: []].append(film)
                }
            }
        }
    }
    func list(_ kind: String, filter: String = "全部") -> [Film] {
        if kind == "剧集" { return filter == "全部" ? series : tags[filter] ?? [] }
        if filter == "全部" { return movies }
        if let hit = genres.object(forKey: filter as NSString) { return hit.items }
        let words = filter == "纪录" ? ["纪录", "记录"] : [filter]
        let result = movies.filter { film in
            let labels = film.genre + film.data.text("country")
            return words.contains(where: labels.contains)
        }
        genres.setObject(Matches(result), forKey: filter as NSString)
        return result
    }
}

// One entry per session. Progress writes and sync acknowledgements do not
// change recommendation inputs. A new catalog or profile always gets a new key.
final class HomeSelection {
    struct Rails {
        let recommended: [Film]
        let series: [Film]
        let personalized: Bool
    }
    private struct Key: Equatable {
        let catalog: UUID
        let seeds: UUID?
    }
    private var last: (Key, Rails)?
    func read(_ catalog: Catalog, _ profile: Profile, personalized: Bool) -> Rails {
        let key = Key(catalog: catalog.revision, seeds: personalized ? profile.listRevision : nil)
        if let (saved, rails) = last, saved == key { return rails }
        let seeds = personalized ? profile.recent + profile.favorites : []
        let recommended = catalog.suggested(seeds)
        let shown = Set(recommended.map(\.id))
        let series = catalog.picks.filter { $0.series && !shown.contains($0.id) }
        let rails = Rails(recommended: recommended, series: series, personalized: !seeds.isEmpty)
        last = (key, rails)
        return rails
    }
}

struct Profile {
    struct Field: Hashable {
        let id: TitleKey
        let name: String
    }
    private var rows = [Field: [Any]]()
    private(set) var pending = [Field: [Any]]()
    private(set) var favorites = [Film]()
    private(set) var recent = [Film]()
    private(set) var listRevision = UUID()
    private var favoriteIDs = Set<TitleKey>()
    private var clock = 0
    var unsent: [[Any]] { Array(pending.values) }
    init(_ server: [[Any]] = [], local: [[Any]] = []) {
        merge(server)
        merge(local, queue: true)
    }
    private func key(_ row: [Any]) -> Field? {
        guard row.count == 5, let name = row[0] as? String, let year = row[1] as? String,
            let field = row[2] as? String
        else { return nil }
        return Field(id: TitleKey(name: name, year: year), name: field)
    }
    mutating func merge(_ changes: [[Any]], queue: Bool = false) {
        var dirty = Set<String>()
        for row in changes {
            guard let k = key(row), let stamp = row[4] as? Int, stamp > (rows[k]?[4] as? Int ?? 0) else { continue }
            clock = max(clock, stamp)
            rows[k] = row
            pending[k] = queue ? row : nil
            dirty.insert(k.name)
            if k.name == "fav" {
                if row[3] is Object { favoriteIDs.insert(k.id) } else { favoriteIDs.remove(k.id) }
            }
        }
        if !dirty.isDisjoint(with: ["fav", "recent"]) { listRevision = UUID() }
        if dirty.contains("fav") { favorites = list("fav") }
        if dirty.contains("recent") { recent = list("recent") }
    }
    private func list(_ name: String) -> [Film] {
        rows.filter { $0.key.name == name && $0.value[3] is Object }
            .sorted { ($0.value[4] as? Int ?? 0) > ($1.value[4] as? Int ?? 0) }.map { k, row in
                var card = row[3] as? Object ?? [:]
                card["name"] = k.id.name
                card["year"] = k.id.year
                return Film(card)
            }
    }
    func value(_ film: Film, _ field: String) -> Any? {
        rows[Field(id: film.id, name: field)]?[3]
            ?? rows[Field(id: TitleKey(name: film.name, year: ""), name: field)]?[3]
    }
    func stamp(_ film: Film, _ field: String) -> Int { rows[Field(id: film.id, name: field)]?[4] as? Int ?? 0 }
    func saved(_ film: Film) -> Bool { favoriteIDs.contains(film.id) }
    func position(_ film: Film) -> Object { value(film, "pos") as? Object ?? [:] }
    mutating func set(_ film: Film, _ field: String, _ value: Any, _ now: Int) {
        guard !film.name.isEmpty, film.name.count <= 160, film.year.count <= 20 else { return }
        if field == "line", let line = value as? String, line.count > 200 { return }
        var row: [Any] = [film.name, film.year, field, value, max(now, clock + 1)]
        if let card = value as? Object, ["fav", "recent"].contains(field),
            (try? JSONSerialization.data(withJSONObject: [row]).count) ?? 0 > 2000
        {
            row[3] = ["kind": card.text("kind"), "pic": ""]
        }
        guard field == "fav" || field == "recent", let stamp = row[4] as? Int, stamp > clock else {
            merge([row], queue: true)
            return
        }
        // Local stamps advance beyond every merged row, so the only possible
        // insertion point is the front. Remote batches still use timestamp order.
        let k = Field(id: film.id, name: field)
        let replacing = rows[k]?[3] is Object
        clock = stamp
        rows[k] = row
        pending[k] = row
        listRevision = UUID()
        var replacement: Film?
        if var card = row[3] as? Object {
            card["name"] = film.name
            card["year"] = film.year
            replacement = Film(card)
        }
        func update(_ list: inout [Film]) {
            if replacing, let i = list.firstIndex(where: { $0.id == film.id }) { list.remove(at: i) }
            if let replacement { list.insert(replacement, at: 0) }
        }
        if field == "fav" {
            update(&favorites)
            if replacement == nil { favoriteIDs.remove(k.id) } else { favoriteIDs.insert(k.id) }
        } else {
            update(&recent)
        }
    }
    mutating func removeHistory(_ film: Film?, now: Int) {
        let changes: [[Any]] = rows.compactMap { k, row in
            guard ["pos", "recent"].contains(k.name), !(row[3] is NSNull) else { return nil }
            if let film, k.id != film.id {
                guard k.name == "pos", k.id.name == film.name, k.id.year.isEmpty,
                    rows[Field(id: film.id, name: "pos")] == nil
                else { return nil }
            }
            return [k.id.name, k.id.year, k.name, NSNull(), max(now, clock + 1)]
        }
        merge(changes, queue: true)
    }
    mutating func confirm(_ sent: [Any]) {
        if let k = key(sent), pending[k]?[4] as? Int == sent[4] as? Int { pending[k] = nil }
    }
}

enum PictureMode: String, CaseIterable {
    case auto = "智能适配", original = "完整画面", cover = "铺满屏幕"
}

// Measure symmetric encoded bars, not the margins added by the display.
// Keep a sample of safety at the image boundary. Ignore fades and title cards.
struct PictureBounds: Equatable {
    var x = 0
    var y = 0
    static func measure(_ light: (Int, Int) -> Int) -> Self? {
        var rows = [Int](repeating: 0, count: 96)
        var cols = rows
        var bright = 0
        for y in 0..<96 {
            for x in 0..<96 {
                let l = light(x,y)
                if l > 12 { rows[y] += 1; cols[x] += 1 }
                if l > 45 { bright += 1 }
            }
        }
        guard bright > 920 else { return nil }
        func inset(_ lines: [Int]) -> Int {
            let a = lines.prefix { $0 <= 1 }.count
            let b = lines.reversed().prefix { $0 <= 1 }.count
            guard (4...21).contains(a), abs(a-b) <= 1,
                  lines[a] >= 12, lines[95-b] >= 12 else { return 0 }
            return min(a,b)-1
        }
        return Self(x: inset(cols), y: inset(rows))
    }
    func zoom(source: Double, screen: Double, cover: Bool) -> Double {
        guard source > 0, screen > 0 else { return 1 }
        let horizontal = max(1,screen/source) * 48 / Double(48-x)
        let vertical = max(1,source/screen) * 48 / Double(48-y)
        return cover ? max(horizontal,vertical) : min(horizontal,vertical)
    }
}

struct PictureTracker {
    private var candidate = PictureBounds()
    private var count = 0
    private(set) var bounds = PictureBounds()
    mutating func observe(_ frame: PictureBounds?) {
        guard let frame else { count = 0; return }
        if frame != candidate { candidate = frame; count = 0 }
        count += 1
        if count >= 3 { bounds = frame }
    }
}
