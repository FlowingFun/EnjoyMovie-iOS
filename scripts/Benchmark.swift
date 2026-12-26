import Foundation

@main struct LookupBenchmark {
    static func measure(_ body: () -> [Bool]) -> (Double, [Bool]) {
        let start = DispatchTime.now().uptimeNanoseconds
        let results = body()
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        return (Double(elapsed) / 1e6, results)
    }
    static func main() {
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
