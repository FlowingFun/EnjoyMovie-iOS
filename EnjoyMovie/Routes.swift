import Foundation

struct Stream: Identifiable {
    var id: URL { url }
    let source: String
    let episode: Int
    let label: String
    let url: URL
    let preference: String
    let health: Object
    func matchesPrepared(_ other: Stream, now: Double) -> Bool {
        episode == other.episode && source == other.source && url == other.url
            && health.text("timeline") == other.health.text("timeline") && eligible(now) && other.eligible(now)
    }
    var sampled: Bool { source == "cz" || source == "tvbox" }
    func eligible(_ now: Double) -> Bool {
        if health.text("review") == "ads" { return false }
        let verified =
            health.number("ok") == 1 && health.number("checked") > now - 28800 && health.number("inserts") == 0
        if source == "wsy" {
            let ttl = health.text("review") == "domestic" ? 43200.0 : 1800.0
            return health.number("ok") == 1 && health.number("checked") > now - ttl
                && health.number("failed") <= max(health.number("played"), now - 3600)
        }
        if sampled {
            return verified && !health.text("timeline").isEmpty && !health.text("audio").isEmpty
                && health.text("subtitles") == "zh" && health.number("width") >= 1280 && health.number("height") >= 520
        }
        return source != "zz" || verified
    }
    // A failed route must not beat a working fallback on picture quality alone.
    func priority(_ now: Double) -> (Double, Int) {
        let reliability = score(now)
        let tier = health.number("movieTier")
        let quality = (1.0...5.0).contains(tier) ? tier : 2
        return (reliability < 0 ? 0 : quality, reliability)
    }
    func score(_ now: Double) -> Int {
        let played = health.number("played")
        if health.number("failed") > max(played, now - 3600) { return -250 }
        if source == "wsy" && eligible(now) { return 350 }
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
    private var issueSlots = [Issue: Int]()
    private(set) var issues = [Int: Issue]()
    func candidate(_ episode: Int, excluding tried: Set<URL>, now: Double) -> Stream? {
        groups[episode]?.first { !tried.contains($0.url) && $0.eligible(now) }
    }
    var episodes: [Int] {
        groups.keys.sorted { a, b in
            guard let lhs = issues[a], let rhs = issues[b] else { return a < b }
            return (lhs.number, lhs.part, a) < (rhs.number, rhs.part, b)
        }
    }
    var editions: [String] {
        var result = Set(issues.values.map(\.edition)).sorted()
        if let index = result.firstIndex(of: "正片") {
            result.remove(at: index)
            result.insert("正片", at: 0)
        }
        return result
    }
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
                var n = mapped ? indices[i] : i
                if film.category == "综艺" {
                    let part = Issue(ep[0])
                    n = issueSlots[part] ?? issues.count
                    guard n < 500 else { continue }
                    if part.number > 0 { issueSlots[part] = n }
                    issues[n] = part
                }
                let item = Stream(
                    source: row.text("src"), episode: n, label: ep[0], url: url,
                    preference: row.text("src") + row.text("name"), health: checks[String(i)] as? Object ?? [:])
                guard item.eligible(now), groups[n]?.contains(where: { $0.url == url }) != true else { continue }
                groups[n, default: []].append(item)
                groups[n]?.sort {
                    let a = $0.priority(now)
                    let b = $1.priority(now)
                    return a == b ? $0.preference == preferred && $1.preference != preferred : a > b
                }
            }
        }
    }
}

// A provider can list different cuts of an issue in a different order.
struct Issue: Hashable {
    let edition: String
    let name: String
    let number: Int
    let part: Int
    init(_ title: String) {
        let labels = ["沉浸版", "加更版", "抢鲜版", "抢先版", "超前版", "纯享版", "精编版", "会员版", "真心话", "花絮", "番外", "预告", "彩蛋", "特别篇"]
        let clean = title.filter { !$0.isWhitespace && !"()（）".contains($0) }
        let cut = labels.first { clean.contains($0) } ?? "正片"
        edition = cut
        var text = clean.replacingOccurrences(of: cut, with: "")
        if let issue = text.range(of: #"第[0-9]{1,3}期"#, options: .regularExpression) {
            text = String(text[issue.lowerBound...])
        }
        name = text
        let digits = text.drop(while: { !$0.isNumber }).prefix(8).prefix(while: \.isNumber)
        number = Int(digits) ?? 0
        part = ["上", "中", "下"].firstIndex { text.contains($0) } ?? -1
    }
}

// Only a newly opened title may treat the last few seconds as already watched.
func playbackOffset(_ seconds: Double, duration: Double, recovering: Bool) -> Double {
    guard seconds.isFinite, seconds > 0 else { return 0 }
    guard duration.isFinite, duration > 0 else { return seconds }
    if recovering { return min(seconds, max(0, duration - 0.25)) }
    return seconds < duration - 10 ? seconds : 0
}

// One tick per half-second. Ignore pauses, interruptions and time spent in the background.
struct PlaybackWait {
    private var ticks = 0
    mutating func expired(waiting: Bool, alternative: Bool) -> Bool {
        ticks = waiting ? ticks + 1 : 0
        return ticks >= (alternative ? 16 : 32)
    }
}

func playbackClock(_ seconds: Double, showHours: Bool = false) -> String {
    guard seconds.isFinite, seconds > 0, seconds < Double(Int.max) else { return showHours ? "00:00:00" : "00:00" }
    let value = Int(seconds)
    let minutes = String(format: "%02d:%02d", value / 60 % 60, value % 60)
    return !showHours && value < 3600 ? minutes : String(format: "%02d:", value / 3600) + minutes
}

func scrubOffset(from origin: Double, to target: Double) -> String {
    let delta = target - origin
    guard delta.isFinite, abs(delta) >= 1 else { return "" }
    return (delta < 0 ? "−" : "+") + playbackClock(abs(delta))
}

func playbackTarget(_ fraction: Double, duration: Double) -> Double {
    guard fraction.isFinite, duration.isFinite, duration > 0 else { return 0 }
    return min(1, max(0, fraction)) * duration
}

func preparationOrder(_ visible: Set<Int>, current: Int, queued: Int?) -> [Int] {
    let choices = visible.filter { $0 != current && $0 != queued }
    return Array(choices.sorted { (abs($0 - current), $0) < (abs($1 - current), $1) }.prefix(8))
}
