import Foundation
import Security

enum Failure: LocalizedError {
    case expired, replacePassword
    case message(String)
    var errorDescription: String? {
        switch self {
        case .expired: return "登录已过期，请重新登录。"
        case .replacePassword: return "请设置新密码。"
        case .message(let text): return text
        }
    }
}

struct Endpoint {
    let base: URL
    let origin: String
    init(_ input: String) throws {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed), parts.scheme == "https", parts.host?.isEmpty == false,
            parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else {
            throw Failure.message("请输入 HTTPS 服务器地址。")
        }
        let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = ""
        guard let host = parts.string else { throw URLError(.badURL) }
        origin = host
        parts.path = "/" + (path.isEmpty ? "enjoy-movie" : path) + "/"
        guard let url = parts.url else { throw URLError(.badURL) }
        base = url
    }
    var key: Object {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.enjoymovie.session",
            kSecAttrAccount as String: base.absoluteString,
        ]
    }
    func restore() -> String? {
        var result: CFTypeRef?
        var query = key
        query[kSecReturnData as String] = true
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
    func remember(_ token: String?) {
        SecItemDelete(key as CFDictionary)
        if let token {
            var entry = key
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            entry[kSecValueData as String] = Data(token.utf8)
            SecItemAdd(entry as CFDictionary, nil)
        }
    }
}

// Never redirect authenticated requests or forward account headers to an artwork CDN.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct Service {
    let endpoint: Endpoint
    var token: String?
    var viewer = ""
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    func request(_ path: String, _ query: [String: String] = [:]) -> URLRequest {
        var url = endpoint.base.appendingPathComponent(path)
        if !query.isEmpty { url = url.appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var r = URLRequest(url: url)
        if let token { r.setValue("__Secure-ev=" + token, forHTTPHeaderField: "Cookie") }
        if !viewer.isEmpty { r.setValue(viewer, forHTTPHeaderField: "X-Viewer") }
        r.setValue(endpoint.origin, forHTTPHeaderField: "Origin")
        return r
    }
    func login(_ fields: [String: String]) async throws -> String {
        var r = request("login")
        r.httpMethod = "POST"
        r.setValue("inline", forHTTPHeaderField: "X-Login")
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var parts = URLComponents()
        parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpBody = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await Self.session.data(for: r)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 409 { throw Failure.replacePassword }
        if http.statusCode == 401 { throw Failure.message(String(decoding: data.prefix(300), as: UTF8.self)) }
        let headers = http.allHeaderFields as? [String: String] ?? [:]
        guard http.statusCode == 204,
            let cookie = HTTPCookie.cookies(withResponseHeaderFields: headers, for: endpoint.base).first(where: {
                $0.name == "__Secure-ev"
            }),
            !cookie.value.isEmpty
        else { throw Failure.message("登录失败，请检查服务器地址和账号。") }
        return cookie.value
    }
    func check(_ response: URLResponse, _ data: Data = Data()) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 412 { throw Failure.expired }
        if status == 409 { throw Failure.message("资料在其他设备上有更新，请刷新后重试。") }
        if !(200..<300).contains(status) {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? Object)?["error"] as? String
            throw Failure.message(detail ?? "请求失败（\(status)）")
        }
    }
    func fetch(_ path: String, query: [String: String] = [:], body: Any? = nil) async throws -> Data {
        var r = request(path, query)
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body, options: .withoutEscapingSlashes)
        }
        let (data, response) = try await Self.session.data(for: r)
        if path != "logout" { try check(response, data) }
        return data
    }
    func object(_ path: String, query: [String: String] = [:], body: Object? = nil) async throws -> Object {
        let data = try await fetch(path, query: query, body: body)
        if data.isEmpty { return [:] }
        return try JSONSerialization.jsonObject(with: data) as? Object ?? [:]
    }
    func list(_ path: String, query: [String: String] = [:]) async throws -> [Object] {
        let data = try await fetch(path, query: query)
        return try JSONSerialization.jsonObject(with: data) as? [Object] ?? []
    }
    func expandedCatalog(_ original: Catalog) async throws -> Catalog {
        let rows = try await list("discover")
        try Task.checkCancellation()
        var next = original
        next.add(rows.map(Film.init))
        return next
    }
    func snapshot() async throws -> Snapshot { try await Snapshot(fetch("app.js", query: ["state": "1"])) }
    func search(_ query: [String: String], receive: @MainActor (Object) -> Void) async throws {
        let (bytes, response) = try await Self.session.bytes(for: request("search", query))
        try check(response)
        for try await line in bytes.lines where !line.isEmpty {
            try Task.checkCancellation()
            if let batch = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object {
                await receive(batch)
            }
        }
    }
}
