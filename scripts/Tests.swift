import Foundation

@main struct Tests {
    static func main() throws {
        let bars = PictureBounds.measure { _, y in (12..<84).contains(y) ? 120 : 0 }
        precondition(bars == PictureBounds(x: 0, y: 11))
        precondition(PictureBounds.measure { x, _ in (10..<86).contains(x) ? 80 : 2 } == PictureBounds(x: 9))
        precondition(PictureBounds.measure { _, _ in 6 } == nil)
        precondition(PictureBounds.measure { _, y in y > 16 ? 120 : 0 } == PictureBounds())
        var tracker = PictureTracker()
        tracker.observe(bars)
        tracker.observe(bars)
        precondition(tracker.bounds == PictureBounds())
        tracker.observe(bars)
        tracker.observe(nil)
        precondition(tracker.bounds.zoom(source: 16.0/9, screen: 2.16, cover: false) > 1.21)
        precondition(tracker.bounds.zoom(source: 16.0/9, screen: 1.5, cover: false) == 1)
        for _ in 0..<3 { tracker.observe(PictureBounds()) }
        precondition(tracker.bounds.zoom(source: 2.4, screen: 2.16, cover: false) == 1)
        precondition(tracker.bounds.zoom(source: 2.4, screen: 2.16, cover: true) > 1.1)
        precondition(ResumePoint([:]) == nil)
        precondition(ResumePoint(["time": -4]) == nil)
        precondition(ResumePoint(["time": Double.infinity]) == nil)
        precondition(ResumePoint(["time": 45])?.caption == "已看 45 秒")
        precondition(ResumePoint(["time": 60, "duration": 60])?.fraction == nil)
        precondition(ResumePoint(["time": 30, "duration": 120])?.fraction == 0.25)
        precondition(ResumePoint(["time": 61, "duration": 122])?.caption == "剩余 2 分钟")
        precondition(ResumePoint(["time": 61, "duration": 121])?.caption == "剩余 1 分钟")
        let film = Film(["name": "测试剧", "year": 2024, "kind": "剧集"])
        let data = Data(
            #"'use strict';const initial={"viewer":{"id":1},"prefs":{"theme":"ember"},"now":1700000000000,"rows":[],"picks":[],"top":[]};"#
                .utf8)
        let snapshot = try Snapshot(data)
        precondition(snapshot.viewer.text("id") == "1")
        precondition((try? Snapshot(Data("<html>".utf8))) == nil)
        var account = Profile()
        account.set(film, "fav", film.card, 10)
        let sent = account.unsent[0]
        account.set(film, "fav", NSNull(), 11)
        account.confirm(sent)
        precondition(account.unsent.count == 1 && !account.saved(film))
        account.set(film, "recent", film.card, 12)
        account.set(film, "pos", ["time": 50, "ep": 2], 13)
        account.set(film, "fav", film.card, 14)
        var restored = Profile([sent], local: account.unsent)
        precondition(restored.saved(film) && restored.position(film).number("time") == 50)
        precondition(Profile().position(film).isEmpty && !Profile().saved(film))
        restored.removeHistory(film, now: 15)
        precondition(restored.recent.isEmpty && restored.position(film).isEmpty && restored.saved(film))
        precondition(preparationOrder([1, 3, 4, 5, 17, 41], current: 3, queued: 4) == [1, 5, 17, 41])
        precondition(preparationOrder(Set(0..<500), current: 400, queued: 401).count == 8)
        precondition(preparationOrder([20, 27, 48], current: 1, queued: 2) == [20, 27, 48])
        var routes = Routes()
        var row = film.data
        row["eps"] = [["第01集", "https://example.invalid/1.m3u8"], ["第03集", "https://example.invalid/3.m3u8"]]
        row["src"] = "test"
        routes.add([row, row], film: film, now: 100000, preferred: "")
        precondition(routes.episodes == [0, 2] && routes.groups[2]?.count == 1)
        let queued = routes.groups[2]!.first!
        precondition(queued.matchesPrepared(queued, now: 100000))
        precondition(!queued.matchesPrepared(routes.groups[0]!.first!, now: 100000))
        func replacement(_ episode: Int, _ health: Object) -> Stream {
            Stream(source: queued.source, episode: episode, label: queued.label, url: queued.url,
                preference: queued.preference, health: health)
        }
        precondition(!queued.matchesPrepared(replacement(0, [:]), now: 100000))
        precondition(!queued.matchesPrepared(replacement(2, ["timeline": "updated"]), now: 100000))
        precondition(!queued.matchesPrepared(replacement(2, ["review": "ads"]), now: 100000))
        row["year"] = 2023
        row["eps"] = [["第02集", "https://example.invalid/2.m3u8"]]
        routes.add([row], film: film, now: 100000, preferred: "")
        precondition(routes.groups[1] == nil)
        row["year"] = 2024
        row["health"] = ["0": ["review": "ads"]]
        routes.add([row], film: film, now: 100000, preferred: "")
        precondition(routes.groups[1] == nil)
        var failover = Routes()
        row["health"] = nil
        row["eps"] = [["第01集", "https://example.invalid/start.m3u8"]]
        var backup = row
        backup["eps"] = [["第01集", "https://example.invalid/backup.m3u8"]]
        failover.add([row, row, backup], film: film, now: 100000, preferred: "")
        let primary = failover.candidate(0, excluding: [], now: 100000)!
        let second = failover.candidate(0, excluding: [primary.url], now: 100000)!
        precondition(primary.url != second.url && second.episode == 0)
        precondition(failover.candidate(0, excluding: [primary.url, second.url], now: 100000) == nil)
        precondition(playbackOffset(116, duration: 120, recovering: false) == 0)
        precondition(playbackOffset(116, duration: 120, recovering: true) == 116)
        precondition(playbackOffset(3.936, duration: 12, recovering: true) == 3.936)
        precondition(playbackOffset(122, duration: 120, recovering: true) == 119.75)
        precondition(playbackOffset(24, duration: .nan, recovering: true) == 24)
        precondition(playbackOffset(.nan, duration: 120, recovering: true) == 0)
        precondition(playbackClock(0, showHours: true) == "00:00:00")
        precondition(playbackClock(3599.9, showHours: true) == "00:59:59")
        precondition(playbackClock(3599.9) == "59:59")
        precondition(playbackClock(3600.2) == "01:00:00")
        precondition(playbackClock(.infinity) == "00:00")
        precondition(scrubOffset(from: 12, to: 12.6).isEmpty)
        precondition(scrubOffset(from: 60, to: 0) == "−01:00")
        precondition(scrubOffset(from: 5, to: 3606) == "+01:00:01")
        precondition(playbackTarget(0.5, duration: 90) == 45)
        precondition(playbackTarget(-1, duration: 10) == 0)
        precondition(playbackTarget(1.1, duration: 10) == 10)
        precondition(playbackTarget(.nan, duration: 90) == 0)
        let movie = Film(["name": "样片", "kind": "电影", "year": "2026"])
        func option(_ source: String, _ tier: Int, _ extra: Object = [:]) -> Object {
            var data = movie.data
            data["src"] = source
            data["eps"] = [["正片", "https://example.invalid/\(source).m3u8"]]
            var health = extra
            health["movieTier"] = tier
            data["health"] = ["0": health]
            return data
        }
        var movies = Routes()
        movies.add([option("low", 1, ["played": 99998]), option("hd", 4),
                    option("original", 5), option("failed", 5, ["failed": 99999]),
                    option("blocked", 5, ["review": "ads"])],
                   film: movie, now: 100000, preferred: "low样片")
        precondition(movies.groups[0]?.map { $0.source } == ["original", "hd", "low", "failed"])
        let used = Set(movies.groups[0]!.prefix(2).map { $0.url })
        precondition(movies.candidate(0, excluding: used, now: 100000)?.source == "low")
        var wait = PlaybackWait()
        for _ in 1...15 { precondition(!wait.expired(waiting: true, alternative: true)) }
        precondition(!wait.expired(waiting: false, alternative: true))
        for _ in 1...15 { precondition(!wait.expired(waiting: true, alternative: true)) }
        precondition(wait.expired(waiting: true, alternative: true))
        var variety = Routes()
        let show = Film(["name": "节目", "kind": "综艺", "year": "2025"])
        var first = show.data
        first["eps"] = [
            ["第2期下", "https://example.invalid/down.m3u8"],
            ["第2期上", "https://example.invalid/up.m3u8"],
            ["加更版第2期上", "https://example.invalid/bonus.m3u8"],
        ]
        var mirror = show.data
        mirror["eps"] = [["第2期（上）", "https://example.invalid/mirror.m3u8"]]
        variety.add([first, mirror], film: show, now: 100000, preferred: "")
        precondition(variety.editions == ["正片", "加更版"])
        precondition(variety.groups[1]?.count == 2 && variety.groups[2]?.count == 1)
        var checked = Routes()
        row["src"] = "cz"
        row["health"] = [
            "0": ["checked": 99999, "ok": 1, "width": 1920, "height": 1080, "audio": "en", "subtitles": "zh"]
        ]
        checked.add([row], film: film, now: 100000, preferred: "")
        precondition(checked.episodes.isEmpty)
        var older = Profile()
        older.set(film, "fav", film.card, 21)
        older.merge([[film.name, film.year, "fav", NSNull(), 22]])
        precondition(!older.saved(film) && older.unsent.isEmpty)
        let catalog = Catalog(["picks": [film.data]])
        precondition(catalog.lookup(film).year == "2024")
        var library = Catalog()
        let relatedCatalog = Catalog(["picks": [
            ["name": "甲", "kind": "电影"], ["name": "乙", "kind": "剧集"]
        ]])
        for subkind in ["动作片", "喜剧片", "科幻片", "剧情片"] {
            let rows = relatedCatalog.related(Film(["name": "新片", "kind": subkind]))
            precondition(rows.first?.name == "甲" && rows.allSatisfy { $0.category == "电影" })
        }
        precondition(relatedCatalog.related(Film(["name": "新剧", "kind": "国产剧"])).first?.name == "乙")
        for subkind in ["综艺", "动漫", "", "动作片"] {
            let rows = relatedCatalog.related(Film(["name": "甲", "kind": subkind]))
            precondition(!rows.isEmpty && rows.count <= 12 && !rows.contains { $0.name == "甲" })
            precondition(Set(rows.map(\.routeKey)).count == rows.count)
        }
        let previous = library.revision
        let domestic = Film(["name": "国产片单", "kind": "剧集", "country": "中国大陆"])
        let doc = Film(["name": "纪实", "kind": "电影", "genre": "记录片"])
        library.add([domestic, doc, domestic])
        precondition(previous != library.revision)
        precondition(library.shelves.list("剧集", filter: "国产").map(\.id) == [domestic.id])
        precondition(library.shelves.list("电影", filter: "纪录").map(\.id) == [doc.id])
        for kind in ["剧集", "电影"] {
            precondition(library.shelves.list(kind).map(\.id) == library.all.filter { $0.kind == kind }.map(\.id))
        }
        precondition(Film.features[0].portrait == "art/103.webp?v=1")
        precondition(doc.portrait.isEmpty)
        var sample = Profile()
        var reference = Profile()
        let titles = [film, doc, domestic]
        for i in 0..<120 {
            let item = titles[i % titles.count]
            let field = i % 2 == 0 ? "fav" : "recent"
            let update: Any = i % 5 == 0 ? NSNull() : item.card as Any
            sample.set(item, field, update, i + 1)
            reference.merge([[item.name, item.year, field, update, i + 1]], queue: true)
            precondition(sample.favorites.map(\.id) == reference.favorites.map(\.id))
            precondition(sample.recent.map(\.id) == reference.recent.map(\.id))
            precondition(sample.saved(item) == reference.saved(item))
            precondition(sample.unsent.count == reference.unsent.count)
        }
        let oldIndex = library.shelves
        library.add([Film(["name": "新片", "genre":"纪录", "kind":"电影"])])
        precondition(oldIndex.list("电影", filter:"纪录").count == 1)
        precondition(library.shelves.list("电影", filter:"纪录").count == 2)
        let selection = HomeSelection()
        var viewer = Profile()
        let featured = Film.features[0]
        let picks = Catalog(["picks": [featured.data, domestic.data]])
        precondition(selection.read(picks, viewer, personalized: true).recommended.first?.id == featured.id)
        viewer.set(featured, "fav", featured.card, 5)
        precondition(selection.read(picks, viewer, personalized: true).recommended.isEmpty)
        let revision = viewer.listRevision
        viewer.set(featured, "pos", ["time": 1], 6)
        precondition(viewer.listRevision == revision)
        precondition(selection.read(picks, viewer, personalized: false).recommended.count == 1)
        precondition(selection.read(picks, viewer, personalized: true).recommended.isEmpty)
        viewer.merge([[featured.name, featured.year, "fav", NSNull(), 7]])
        precondition(selection.read(picks, viewer, personalized: true).recommended.count == 1)
        precondition(selection.read(Catalog(), viewer, personalized: true).series.isEmpty)
        print("Profile, bootstrap, episode, edition and route checks passed")
    }
}
