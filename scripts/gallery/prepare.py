from pathlib import Path
import shutil,sys
root = Path(sys.argv[1])/'EnjoyMovie'
shutil.copy(Path(__file__).with_name("Gallery.swift"),root)
def edit(name,old,new):
    file=root/(name+".swift")
    s=file.read_text()
    assert old in s,(name,old)
    file.write_text(s.replace(old,new,1))

entry = "EnjoyMovieApp"
edit(entry, '            .environment(app)', '            .id(ObjectIdentifier(app)).environment(app)')
edit(entry, 'await app.restore()', '''
    if Gallery.started { return }; Gallery.started = true
    let folder = URL.documentsDirectory
    let manifest = Bundle.main.url(forResource:"pages",withExtension:"txt")!
    let pages = try! String(contentsOf:manifest,encoding:.utf8).split(separator:"\\n")
    for page in pages.map(String.init) {
        app = Gallery.make(page)
        try? await Task.sleep(for:.milliseconds(350))
        app.settings = Gallery.settingsTabs[page] != nil || Gallery.pages[page] != nil
        try? await Task.sleep(for:.milliseconds(1300))
        try! Data().write(to:folder.appendingPathComponent("ready-"+page))
        while !FileManager.default.fileExists(atPath:folder.appendingPathComponent("done-"+page).path) {
            try? await Task.sleep(for:.milliseconds(120))
        }
        app.settings = false
        try? await Task.sleep(for:.milliseconds(390))
    }
''')
edit(entry,'var mode = "login"','var mode = ["register","recover"].contains(Gallery.screen) ? Gallery.screen : "login"')
edit("Cinema",'var paused = false','var paused = true')
edit("Settings",'var page = ""','var page = Gallery.pages[Gallery.screen] ?? ""')
edit("Settings",'var tab = 0','var tab = Gallery.settingsTabs[Gallery.screen] ?? 0')
edit("Settings",'var username = ""','var username = "enjoy"')
edit("Settings",'var records: [Object] = []','var records: [Object] = Gallery.records')
edit("Settings",'var secret = ""','var secret = Gallery.screen == "invite-created" ? "ExampleOnly000000000DEMO" : ""')
edit("Settings",'var logout = false','var logout = Gallery.screen == "logout"')
edit("Browse",'var editing = false','var editing = Gallery.screen == "history-edit"')
edit("Browse",'var input = ""','var input = ["results":"星际穿越","no-results":"不存在的影片"][Gallery.screen] ?? ""')
edit("Browse",'guard let api = app.api, !term.isEmpty else { return }','''if Gallery.screen == "results" { results = [Film.classics[0]]; return }
                if Gallery.screen == "no-results" { return }
                guard let api = app.api, !term.isEmpty else { return }''')
edit("Session",'func discover() async {','func discover() async { if !Gallery.screen.isEmpty { return }')
edit("Watch","private var film: Film?","var film: Film?")
edit("Watch",'var cinema = false','var cinema = Gallery.screen == "cinema"')
edit("Watch",'await model.load(film, app: app, retry: retry > 0)','Gallery.simulate(model,film)')
edit("Service",'let data = try await fetch(path, query: query, body: body)','if path == "details" { return [:] }\n        let data = try await fetch(path, query: query, body: body)')
# Gallery-only paused frame for reviewing transport placement without media access.
edit("Watch", "if model.busy || !model.error.isEmpty", 'if Gallery.screen == "paused" || model.busy || !model.error.isEmpty')
edit("Transport", "model.paused || model.finished", 'Gallery.screen == "paused" || model.paused || model.finished')
edit("Transport", "buffered = 0\n            update()", """buffered = 0
            if Gallery.screen == "paused" {
                time = 3014
                duration = 9960
                buffered = 4300
            }
            update()""")
art=root/'Design.swift'
s=art.read_text()
art.write_text(s[:s.index('actor ArtworkCache')]+'''
actor ArtworkCache {
    static let shared = ArtworkCache()
    func load(_ url: URL, pixels: Int) async -> UIImage? {
        let n = Int(url.deletingPathExtension().lastPathComponent.split(separator:"-").first ?? "0") ?? 0
        return UIImage(named:"scene"+String(n))
    }
}
''' +s[s.index('struct Artwork:'):])

# Exercise the actual press rendering in a simulator-only held state.
edit("Design", "struct LiquidButtonStyle: ButtonStyle {", """struct LiquidButtonStyle: ButtonStyle {
    var held = false""")
edit("Design", "let pressed = configuration.isPressed && enabled",
     'let pressed = (configuration.isPressed || held) && enabled')
edit(entry, '}.padding(.top, 15)', '''}.buttonStyle(LiquidButtonStyle(held: Gallery.screen == "press",
                contact: GlassContact(target: nil, action: nil), tint: app.palette.accent)).padding(.top, 15)''')
