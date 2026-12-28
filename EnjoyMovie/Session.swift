import SwiftUI

@MainActor @Observable final class Session {
    var address =
        UserDefaults.standard.string(forKey: "server") ?? Bundle.main.object(forInfoDictionaryKey: "Server") as? String
        ?? ""
    {
        didSet { artworkBase = try? Endpoint(address).base }
    }
    // Resolve once per server, including when changing the login address.
    private(set) var artworkBase: URL?
    init() { artworkBase = try? Endpoint(address).base }
    var starting = true
    var api: Service?
    var catalog = Catalog()
    var profile = Profile()
    private(set) var avatar: UIImage?
    var user: Object = [:] {
        didSet {
            guard user.text("avatar") != oldValue.text("avatar") else { return }
            avatar = user.text("avatar").split(separator: ",").last
                .flatMap { Data(base64Encoded: String($0)) }.flatMap { UIImage(data: $0) }
        }
    }
    var prefs: Object = [:]
    var previewTheme: String?
    var theme = UserDefaults.standard.string(forKey: "theme") ?? "ember"
    var playing: Film?
    @ObservationIgnored let primer = PlaybackPrimer()
    var details: Film? {
        didSet { if oldValue?.id != details?.id { primer.discard(unless: details?.id) } }
    }
    var settings = false
    var message = ""
    var previousTab = 0
    var tab = 0 { didSet { if oldValue != 5 { previousTab = oldValue } } }
    var topOnly = false
    // Keep only the last completed search. Expiring stream URLs never go to disk.
    @ObservationIgnored private var found = [TitleKey: [Object]]()
    @ObservationIgnored private var foundUntil = Date.distantPast
    func rememberRoutes(_ rows: [Object]) {
        found = Dictionary(grouping: rows.prefix(450)) { Film($0).routeKey }
        foundUntil = Date().addingTimeInterval(300)
    }
    func cachedRoutes(_ item: Film) -> [Object] {
        Date() < foundUntil ? found[item.routeKey] ?? [] : []
    }
    private var offset = 0
    private var queueURL: URL?
    private var sending = false
    private var generation = UUID()
    private var lastCatalog = Date.distantPast
    var now: Int { Int(Date().timeIntervalSince1970 * 1000) + offset }

    func restore() async {
        defer { starting = false }
        guard let endpoint = try? Endpoint(address), let token = endpoint.restore() else { return }
        do { try await connect(Service(endpoint: endpoint, token: token)) } catch Failure.expired {
            endpoint.remember(nil)
        } catch { message = error.localizedDescription }
    }
    func login(_ fields: [String: String]) async throws {
        var service = Service(endpoint: try Endpoint(address))
        service.token = try await service.login(fields)
        try await connect(service)
    }
    private func connect(_ service: Service) async throws {
        let state = try await service.snapshot()
        var client = service
        client.viewer = state.viewer.text("id")
        generation = UUID()
        let server = client.endpoint.base.absoluteString
        let folder = URL.applicationSupportDirectory.appending(path: "Pending", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        var directory = folder
        try directory.setResourceValues(resource)
        let key = Data(server.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
        queueURL = folder.appendingPathComponent(key + "." + client.viewer)
        let saved = queueURL.flatMap { try? Data(contentsOf: $0) }
        let local = saved.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[Any]] } ?? []
        profile = Profile(state.rows, local: local)
        offset = state.now - Int(Date().timeIntervalSince1970 * 1000)
        catalog = state.catalog
        lastCatalog = .distantPast
        user = state.viewer
        apply(state.prefs)
        address = server
        UserDefaults.standard.set(server, forKey: "server")
        client.endpoint.remember(client.token)
        lastSessionCheck = .now
        api = client
        persist()
    }
    func apply(_ options: Object) {
        prefs = options
        theme = Palette.all.first { $0.id == options.text("theme") }?.id ?? "ember"
        UserDefaults.standard.set(theme, forKey: "theme")
        syncHomeIcon()
    }
    // Read only committed preferences. Previewing swatches must not trigger system dialogs.
    func syncHomeIcon() {
        let system = UIApplication.shared
        let icon: String? = theme == "ember" ? nil : theme
        guard api != nil || !prefs.isEmpty, system.applicationState == .active,
            system.supportsAlternateIcons, system.alternateIconName != icon
        else { return }
        system.setAlternateIconName(icon) { error in
            if error != nil { print("Could not apply the saved home screen icon.") }
        }
    }
    // The initial snapshot renews the same Keychain session. A warm resume
    // needs only a status check, without reloading the catalog or player.
    @ObservationIgnored private var lastSessionCheck = Date.distantPast
    func renewIfNeeded() {
        guard let api, Date().timeIntervalSince(lastSessionCheck) >= 3600 else { return }
        lastSessionCheck = .now
        Task {
            do {
                _ = try await api.fetch("session")
            } catch Failure.expired {
                handle(Failure.expired, api)
            } catch {
                // A temporary network failure must never erase the stored session.
                guard self.api?.token == api.token else { return }
                lastSessionCheck = .distantPast
            }
        }
    }
    func refresh() async {
        guard let api else { return }
        do {
            let data = try await api.snapshot()
            guard self.api?.token == api.token else { return }
            guard data.viewer.text("id") == api.viewer else { throw Failure.expired }
            profile.merge(data.rows)
            user = data.viewer
            apply(data.prefs)
            discovery?.cancel()
            discovery = nil
            catalog = data.catalog
            lastCatalog = .distantPast
            persist()
            if tab == 1 || tab == 2 { await discover() }
        } catch { handle(error, api) }
    }
    @ObservationIgnored private var discovery: Task<Void, Never>?
    func discover() async {
        guard let api, Date().timeIntervalSince(lastCatalog) > 300 else { return }
        if let discovery {
            await discovery.value
            return
        }
        let original = catalog
        let task = Task {
            defer { if !Task.isCancelled { self.discovery = nil } }
            do {
                let next = try await api.expandedCatalog(original)
                guard !Task.isCancelled, self.api?.token == api.token,
                    catalog.revision == original.revision
                else { return }
                catalog = next
                lastCatalog = Date()
            } catch { handle(error, api) }
        }
        discovery = task
        await task.value
    }
    func handle(_ error: Error, _ client: Service) {
        guard client.token == api?.token, !Task.isCancelled else { return }
        if case Failure.expired = error { logout() }
        message = error.localizedDescription
    }
    func logout() {
        guard let api else { return }
        generation = UUID()
        api.endpoint.remember(nil)
        playing = nil
        details = nil
        settings = false
        tab = 0
        topOnly = false
        discovery?.cancel()
        discovery = nil
        previewTheme = nil
        self.api = nil
        primer.reset()
        found.removeAll()
        queueURL = nil
        sending = false
        profile = Profile()
        catalog = Catalog()
        user = [:]
        prefs = [:]
        Task { _ = try? await api.fetch("logout", body: [:]) }
    }
    func change(_ film: Film, _ field: String, _ value: Any) {
        profile.set(film, field, value, now)
        persist()
    }
    func favorite(_ film: Film) {
        if profile.saved(film) { change(film, "fav", NSNull()) } else { change(film, "fav", film.card) }
    }
    func remove(_ film: Film?) {
        profile.removeHistory(film, now: now)
        persist()
    }
    private func save() {
        guard let queueURL else { return }
        do {
            let data = try JSONSerialization.data(withJSONObject: profile.unsent)
            try data.write(to: queueURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { message = "未能保存本地更改。" }
    }
    func persist() {
        save()
        guard let api, !sending, !profile.pending.isEmpty else { return }
        sending = true
        let owner = generation
        Task {
            defer {
                if generation == owner {
                    sending = false
                    save()
                }
            }
            do {
                while generation == owner, !profile.pending.isEmpty {
                    var batch = [[Any]]()
                    for row in profile.pending.values.prefix(32) {
                        if try JSONSerialization.data(withJSONObject: batch + [row], options: .withoutEscapingSlashes)
                            .count > 2048
                        {
                            break
                        }
                        batch.append(row)
                    }
                    guard !batch.isEmpty else { break }
                    _ = try await api.fetch("profile", body: batch)
                    guard generation == owner else { return }
                    for row in batch { profile.confirm(row) }
                }
            } catch Failure.expired { handle(Failure.expired, api) } catch
            { /* Keep the protected queue for foreground or the next edit. */  }
        }
    }
}
