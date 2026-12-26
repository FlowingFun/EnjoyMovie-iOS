import Foundation

@main struct Tests {
    static func main() throws {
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
        var routes = Routes()
        var row = film.data
        row["eps"] = [["第01集", "https://example.invalid/1.m3u8"], ["第03集", "https://example.invalid/3.m3u8"]]
        row["src"] = "test"
        routes.add([row, row], film: film, now: 100000, preferred: "")
        precondition(routes.episodes == [0, 2] && routes.groups[2]?.count == 1)
        row["year"] = 2023
        row["eps"] = [["第02集", "https://example.invalid/2.m3u8"]]
        routes.add([row], film: film, now: 100000, preferred: "")
        precondition(routes.groups[1] == nil)
        row["year"] = 2024
        row["health"] = ["0": ["review": "ads"]]
        routes.add([row], film: film, now: 100000, preferred: "")
        precondition(routes.groups[1] == nil)
        print("Profile, bootstrap and episode checks passed")
    }
}
