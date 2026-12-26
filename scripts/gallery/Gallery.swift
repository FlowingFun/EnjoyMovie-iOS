import SwiftUI

// This file is added only to the temporary simulator project.
@MainActor enum Gallery {
    static var started = false
    static var screen = "startup"
    static let pages = ["invite-created":"邀请码管理","invite-list":"邀请码管理","reset-filled":"重置成员密码","account":"我的账号","edit":"编辑资料","password":"修改密码","invites":"邀请码管理","reset":"重置成员密码","logout":"我的账号"]
    static let selectedTab = ["movies":1,"series":2,"favorites":3,"favorites-empty":3,"history":4,"history-edit":4,"history-empty":4,"search":5,"results":5,"no-results":5]
    static let settingsTabs = ["themes":0,"options":1,"admin":2]
    static var records: [Object] {
        let active: Object = ["id":4,"suffix":"DEMO","expires":1810029600,"status":"active"]
        switch screen {
        case "reset-filled": return [["id":2,"username":"guest"]]
        case "invite-created": return [active]
        case "invite-list":
            return [active, ["id":3,"suffix":"TEST","status":"used","used_at":1809360000,"member":"guest"],
                    ["id":2,"suffix":"PAST","status":"expired","expires":1809192600],
                    ["id":1,"suffix":"VOID","status":"revoked"]]
        default: return []
        }
    }
    static func make(_ page:String) -> Session {
        screen = page
        let app = Session()
        app.address = "https://example.invalid"
        app.theme = page.hasSuffix("-tide") ? "tide" : "ember"
        app.starting = page.hasPrefix("startup")
        if app.starting || ["login","login-tide","press","register","recover"].contains(page) { return app }
        app.api = Service(endpoint:try! Endpoint(app.address))
        app.user = ["username":"enjoy","admin":true]
        app.prefs = ["theme":app.theme,"autoplay":true,"personalized":true,"show_resume":true]
        app.catalog = Catalog(["picks": Film.features.map { $0.data }])
        app.tab = selectedTab[page] ?? 0
        let titles = Film.classics
        if page == "favorites" || ["history","history-edit","resume"].contains(page) {
            let field = page == "favorites" ? "fav":"recent"
            for i in [0,1,2,3,4,5,6,7].reversed() {
                app.profile.set(titles[i],field,titles[i].card,app.now)
                if field == "recent" {
                    app.profile.set(titles[i],"pos",["time":1200+i*120,"duration":9000,"ep":0],app.now)
                }
            }
        }
        if page == "details" { app.details = titles[1] }
        if ["watch", "cinema", "paused"].contains(page) { app.playing = titles[1] }
        if page == "episodes" { app.playing = titles[10] }
        return app
    }
    static func simulate(_ model: Playback, _ film: Film) {
        model.film = film
        model.info = film.data
        var row = film.data
        row["src"] = "test"
        let count = film.series ? 12:1
        row["eps"] = (1...count).map { ["第\($0)集","https://example.invalid/\($0).m3u8"] }
        model.routes.add([row],film:film,now:0,preferred:"")
        model.active = model.choices.first
        model.busy = screen != "paused"
    }
}
