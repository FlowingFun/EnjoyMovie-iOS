import Foundation

struct Stream: Identifiable {
    var id: URL { url }
    let source: String
    let episode: Int
    let label: String
    let url: URL
    let preference: String
    let health: Object
    var sampled: Bool { source == "cz" || source == "tvbox" }
    func eligible(_ now: Double) -> Bool {
        if health.text("review") == "ads" { return false }
        let verified =
            health.number("ok") == 1 && health.number("checked") > now - 28800 && health.number("inserts") == 0
        if sampled {
            return verified && !health.text("timeline").isEmpty && !health.text("audio").isEmpty
                && health.text("subtitles") == "zh" && health.number("width") >= 1280 && health.number("height") >= 520
        }
        return source != "zz" || verified
    }
    func score(_ now: Double) -> Int {
        let played = health.number("played")
        if health.number("failed") > max(played, now - 3600) { return -250 }
        let fresh = health.number("checked") > now - 28800
        let works = fresh && health.number("ok") == 1
        if fresh && !works && played < health.number("checked") { return -90 }
        if ["hh", "sb"].contains(source) && played < now - 21600 { return works ? 5 : 2 }
        var score = works || played > now - 21600 ? 100 : 10
        if health.number("width") >= 1280 && health.number("height") >= 540 {
            score += 15
            if ["clean", "sample"].contains(health.text("review")) { score += 80 }
            if health.number("width") >= 1920 { score += 6 }
        }
        return score
    }
}

struct Routes {
    private(set) var groups: [Int: [Stream]] = [:]
    var episodes: [Int] { groups.keys.sorted() }
    private static func index(_ label: String) -> Int? {
        let value = label.trimmingCharacters(in: .whitespaces)
        guard value.range(of: #"^(第|[Ee][Pp]?)?0*[0-9]{1,3}(集|话|期)?(完结)?$"#, options: .regularExpression) != nil,
            let n = Int(value.filter(\.isNumber)), (1...500).contains(n)
        else { return nil }
        return n - 1
    }
    mutating func add(_ batch: [Object], film: Film, now: Double, preferred: String, aliases: [TitleKey: String] = [:])
    {
        let target = film.routeKey
        for row in batch {
            let key = Film(row).routeKey
            let alias = aliases[target] != nil && aliases[target] == aliases[key]
            let first = film.series && [target.name + "第一季", target.name + "第1季"].contains(key.name)
            guard key.name == target.name || first || alias,
                key.year.isEmpty || target.year.isEmpty || key.year == target.year,
                let eps = row["eps"] as? [[String]]
            else { continue }
            let indices = eps.compactMap { $0.first.flatMap(Self.index) }
            let mapped =
                indices.count == eps.count && Set(indices).count == eps.count
                && (eps.count > 1 || eps.first?.first?.range(of: "^(第|E|e)", options: .regularExpression) != nil)
            let checks = row["health"] as? Object ?? [:]
            for (i, ep) in eps.prefix(500).enumerated() {
                guard ep.count >= 2, let url = URL(string: ep[1]), url.scheme == "https", url.host != nil else {
                    continue
                }
                let n = mapped ? indices[i] : i
                let item = Stream(
                    source: row.text("src"), episode: n, label: ep[0], url: url,
                    preference: row.text("src") + row.text("name"), health: checks[String(i)] as? Object ?? [:])
                guard item.eligible(now), groups[n]?.contains(where: { $0.url == url }) != true else { continue }
                groups[n, default: []].append(item)
                groups[n]?.sort {
                    let a = $0.score(now)
                    let b = $1.score(now)
                    return a == b ? $0.preference == preferred && $1.preference != preferred : a > b
                }
            }
        }
    }
}
