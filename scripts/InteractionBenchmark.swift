import Foundation

@main struct InteractionBenchmark {
    @inline(never) static func report(_ name: String, _ work: (Int) -> Int) {
        var values = [Double]()
        var result = 0
        for i in 0...51 {
            let begin = DispatchTime.now().uptimeNanoseconds
            let value = work(i)
            let ns = DispatchTime.now().uptimeNanoseconds - begin
            result += value
            if i >= 2 { values.append(Double(ns) / 1000) }
        }
        values.sort()
        print(String(format: "%@ median %.3f µs, p95 %.3f µs, check %d", name, values[25], values[47], result))
    }
    static func main() {
        let cards: [Object] = (0..<600).map { i in
            ["name": "样本\(i)", "year": "2024", "kind": i % 3 == 0 ? "剧集" : "电影",
             "genre": i % 2 == 0 ? "动作 纪录" : "剧情", "backdrop": "art/demo", "rating": i % 10]
        }
        let library = Catalog(["picks": cards])
        let films = cards.map(Film.init)
        let rows: [[Any]] = (0..<1500).map { ["收藏\($0)", "2024", "fav", ["kind":"电影"], $0 + 1] }
        var profile = Profile(rows)
        report("600 titles, cold shelf build") { _ in ShelfIndex(films).list("电影").count }
        report("600 titles, select movie genre") { i in
            library.shelves.list("电影", filter: i % 2 == 0 ? "剧情" : "动作").count
        }
        report("1500 favorites, toggle one") { i in
            let item = films[1]
            let value: Any = i % 2 == 0 ? item.card as Any : NSNull()
            profile.set(item, "fav", value, 2000+i)
            return profile.favorites.count
        }
        #if BASELINE
        report("600 picks, 1500 favorites, home redraw") { _ in
            let recs = library.suggested(profile.recent + profile.favorites)
            let shown = Set(recs.map(\.id))
            return recs.count + library.picks.filter { $0.series && !shown.contains($0.id) }.count
        }
        #else
        let home = HomeSelection()
        report("600 picks, 1500 favorites, home redraw") { _ in
            let shelves = home.read(library, profile, personalized: true)
            return shelves.recommended.count + shelves.series.count
        }
        #endif
    }
}
