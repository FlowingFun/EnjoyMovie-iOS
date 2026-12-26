import Foundation

@main struct LookupBenchmark {
    static func measure(_ body: () -> [Bool]) -> (Double, [Bool]) {
        let start = DispatchTime.now().uptimeNanoseconds
        let results = body()
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        return (Double(elapsed) / 1e6, results)
    }
    // Isolate the data work formerly performed by Shelf.body, excluding UI and networking.
    @inline(never) static func scan(_ films: [Film], _ kind: String) -> [Film] {
        films.filter { $0.kind == kind }
    }
    @inline(never) static func read(_ index: ShelfIndex, _ kind: String) -> [Film] {
        index.list(kind)
    }
    static func shelves(_ count: Int) {
        let films = (0..<count).map { n in
            Film(["name": "影片\(n)", "kind": n % 2 == 0 ? "电影" : "剧集", "genre": "剧情", "country": "中国大陆"])
        }
        var cold = [Double]()
        var before = [Double]()
        var after = [Double]()
        let kinds = ["电影", "剧集"]
        for iteration in 0...9 {
            let start = DispatchTime.now().uptimeNanoseconds
            let index = ShelfIndex(films)
            let cost = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            for kind in kinds {
                precondition(scan(films, kind).map(\.id) == read(index, kind).map(\.id))
            }
            let (linear, a) = measure { (0..<40).map { scan(films, kinds[$0 % 2]).first?.id == films[0].id } }
            let (cached, b) = measure { (0..<40).map { read(index, kinds[$0 % 2]).first?.id == films[0].id } }
            precondition(a == b && a.contains(true) && a.contains(false))
            if iteration > 0 {
                cold.append(cost)
                before.append(linear)
                after.append(cached)
            }
        }
        let a = before.sorted()[4]
        let b = after.sorted()[4]
        print(
            String(
                format:
                    "%d titles, median of 9: index build %.3f ms, 40 warm shelf selections %.4f -> %.4f ms (%.1fx), excludes UI",
                count, cold.sorted()[4], a, b, a / b))
    }
    static func main() {
        for size in [300, 3000, 10000] { shelves(size) }
        for count in [50, 500, 1500] {
            let records: [[Any]] = (0..<count).map { i in ["影片\(i)", "2024", "fav", ["kind": "电影"], i + 1] }
            let profile = Profile(records)
            let inputs = (0..<1000).map { i in Film(["name": "影片\(i*7919 % (count*2))", "year": "2024"]) }
            var baseline = [Double]()
            var indexed = [Double]()
            for round in 0..<10 {
                let (linear, expected) = measure { inputs.map { x in profile.favorites.contains { $0.id == x.id } } }
                let (lookup, actual) = measure { inputs.map(profile.saved) }
                precondition(expected == actual && actual.contains(true) && actual.contains(false))
                for (i, hit) in actual.enumerated() {
                    precondition(hit == ((i * 7919) % (count * 2) < count))
                }
                if round == 0 { continue }
                baseline.append(linear)
                indexed.append(lookup)
            }
            let a = baseline.sorted()[4]
            let b = indexed.sorted()[4]
            print(
                String(
                    format: "%d favorites, 1000 warm lookups (median of 9): linear %.3f ms, indexed %.3f ms, %.1fx",
                    count, a, b, a / b))
        }
    }
}
