import PhotosUI
import SwiftUI

struct Settings: View {
    @Environment(Session.self) var app
    @Environment(\.dismiss) var dismiss
    @State private var tab = 0
    @State private var draft: Object = [:]
    @State private var page = ""
    @State private var issue = ""
    @State private var busy = false
    @State private var logout = false
    @State private var username = ""
    @State private var current = ""
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var selection: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var removeAvatar = false
    @State private var records: [Object] = []
    @State private var days = 7
    @State private var label = ""
    @State private var secret = ""
    @State private var member = ""
    @State private var reset = false
    var body: some View {
        NavigationStack {
            Form {
                if !issue.isEmpty { Text(issue).foregroundStyle(app.palette.light) }
                if busy { ProgressView() }
                switch page {
                case "我的账号": account
                case "编辑资料": edit
                case "修改密码": changePassword
                case "邀请码管理": invitations
                case "重置成员密码": members
                default: preferences
                }
            }.scrollContentBackground(.hidden).disabled(busy)
                .navigationTitle(page.isEmpty ? "个人设置" : page)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if !page.isEmpty {
                            Button("返回") { open(["修改密码", "编辑资料"].contains(page) ? "我的账号" : "") }.disabled(busy)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() }.disabled(busy) }
                }
        }.presentationDragIndicator(.visible).interactiveDismissDisabled(busy)
            .onAppear { draft = app.prefs }
            .onDisappear { app.theme = app.prefs.text("theme") }
    }
    func open(_ destination: String) {
        page = destination
        records = []
        issue = ""
        secret = ""
        current = ""
        password = ""
        repeatPassword = ""
        member = ""
        username = app.user.text("username")
        selection = nil
        photo = nil
        removeAvatar = false
        if page == "邀请码管理" || page == "重置成员密码" {
            perform { api in records = try await api.list(destination == "邀请码管理" ? "invitations" : "members") }
        }
    }
    func perform(_ body: @escaping @MainActor (Service) async throws -> Void) {
        guard !busy, let api = app.api else { return }
        issue = ""
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { try await body(api) } catch Failure.expired { app.handle(Failure.expired, api) } catch {
                issue = error.localizedDescription
            }
        }
    }
    func toggle(_ key: String) -> Binding<Bool> {
        Binding(get: { draft.flag(key) }, set: { draft[key] = $0 })
    }
    @ViewBuilder var preferences: some View {
        Button {
            open("我的账号")
        } label: {
            HStack {
                Avatar()
                Text(app.user.text("username"))
                Spacer()
                Text("我的账号 ›").font(.footnote)
            }
        }.foregroundStyle(.white)
        Picker("设置", selection: $tab) {
            Text("影院主题").tag(0)
            Text("观影偏好").tag(1)
            if app.user.flag("admin") { Text("用户管理").tag(2) }
        }.pickerStyle(.segmented)
        if tab == 0 {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                ForEach(Palette.all) { palette in
                    Button {
                        app.theme = palette.id
                        draft["theme"] = palette.id
                    } label: {
                        HStack {
                            Circle().fill(palette.gradient).frame(width: 24, height: 24)
                            Text(palette.name).font(.footnote)
                            if app.theme == palette.id { Image(systemName: "checkmark") }
                        }.frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.plain)
                }
            }
        } else if tab == 1 {
            Toggle("自动连播", isOn: toggle("autoplay"))
            Toggle("个性化推荐", isOn: toggle("personalized"))
            Toggle("首页续看", isOn: toggle("show_resume"))
        } else {
            Button("邀请码管理") { open("邀请码管理") }
            Button("重置成员密码") { open("重置成员密码") }
        }
        if tab != 2 {
            Button("恢复默认") {
                draft["theme"] = "ember"
                app.theme = "ember"
                for key in ["autoplay", "personalized", "show_resume"] { draft[key] = true }
            }
            Button("保存设置") {
                perform { api in
                    let saved = try await api.object("preferences", body: draft)
                    app.apply(saved)
                    dismiss()
                }
            }
        }
    }
    @ViewBuilder var account: some View {
        HStack {
            Avatar()
            Text(app.user.text("username"))
        }
        Button("编辑资料") { open("编辑资料") }
        Button("修改密码") { open("修改密码") }
        Button("退出登录", role: .destructive) { logout = true }
            .confirmationDialog("确认退出登录？", isPresented: $logout, titleVisibility: .visible) {
                Button("确认退出", role: .destructive) { app.logout() }
            }
    }
    @ViewBuilder var edit: some View {
        if let photo {
            Image(uiImage: photo).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(Circle())
        } else if !removeAvatar {
            Avatar()
        }
        PhotosPicker("更换头像", selection: $selection, matching: .images)
            .task(id: selection) {
                guard let selection else { return }
                guard let data = try? await selection.loadTransferable(type: Data.self), data.count <= 10 * 1024 * 1024,
                    let image = UIImage(data: data)
                else {
                    issue = "请使用 10 MB 以内的图片。"
                    return
                }
                if !Task.isCancelled {
                    photo = image
                    removeAvatar = false
                }
            }
        Button("恢复默认") {
            removeAvatar = true
            selection = nil
            photo = nil
        }
        TextField("用户名", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
        Button("保存资料") {
            perform { api in
                var data: Object = ["username": username, "revision": Int(app.user.number("revision"))]
                if removeAvatar { data["pixels"] = NSNull() }
                if let photo { data["pixels"] = try rgb(photo) }
                let user = try await api.object("identity", body: data)
                app.user.merge(user) { _, new in new }
                open("我的账号")
            }
        }
    }
    func rgb(_ image: UIImage) throws -> String {
        let edge = 112
        let space = CGColorSpaceCreateDeviceRGB()
        guard
            let context = CGContext(
                data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let buffer = context.data
        else { throw Failure.message("无法读取图片") }
        let size = image.size
        let scale = CGFloat(edge) / min(size.width, size.height)
        let w = size.width * scale
        let h = size.height * scale
        UIGraphicsPushContext(context)
        context.translateBy(x: 0, y: 112)
        context.scaleBy(x: 1, y: -1)
        image.draw(in: CGRect(x: (112 - w) / 2, y: (112 - h) / 2, width: w, height: h))
        UIGraphicsPopContext()
        var pixels = Data()
        for i in 0..<(edge * edge) {
            pixels.append(buffer.advanced(by: i * 4).assumingMemoryBound(to: UInt8.self), count: 3)
        }
        return pixels.base64EncodedString()
    }
    @ViewBuilder var changePassword: some View {
        SecureField("当前密码", text: $current)
        SecureField("新密码（10–128 位）", text: $password).textContentType(.newPassword)
        SecureField("确认新密码", text: $repeatPassword).textContentType(.newPassword)
        Button("确认修改") {
            guard password == repeatPassword else {
                issue = "两次密码不一致"
                return
            }
            perform { api in
                _ = try await api.object("identity", body: ["action": "password", "current": current, "new": password])
                open("我的账号")
                issue = "密码已修改"
            }
        }
    }
    @ViewBuilder var code: some View {
        if !secret.isEmpty {
            Section("仅显示一次，请及时复制") {
                Text(secret).monospaced().textSelection(.enabled)
                Button("复制") {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": secret]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                }
            }
        }
    }
    @ViewBuilder var invitations: some View {
        TextField("备注（可选）", text: $label)
        Picker("有效期", selection: $days) { ForEach([1, 7, 30], id: \.self) { Text("\($0) 天") } }
        Button("生成邀请码") {
            perform { api in
                secret = try await api.object("invitations", body: ["action": "issue", "days": days, "label": label])
                    .text("code")
                records = try await api.list("invitations")
            }
        }
        code
        Section("邀请记录") {
            Button("刷新") { perform { api in records = try await api.list("invitations") } }
            ForEach(records.indices, id: \.self) { i in
                let row = records[i]
                let status = row.text("status")
                VStack(alignment: .leading) {
                    Text(row.text("label") + " ··· " + row.text("suffix"))
                    Text(
                        (["used": "已使用", "active": "有效", "expired": "已过期", "revoked": "已撤销"][status] ?? status) + " "
                            + row.text("member"))
                    Text("到期 " + Date(timeIntervalSince1970: row.number("expires")).formatted()).font(.caption)
                    if status == "active" {
                        Button("撤销", role: .destructive) {
                            perform { api in
                                _ = try await api.object(
                                    "invitations", body: ["action": "revoke", "id": Int(row.number("id"))])
                                records = try await api.list("invitations")
                            }
                        }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }
    @ViewBuilder var members: some View {
        Picker("选择成员", selection: $member) {
            Text("请选择").tag("")
            ForEach(records.indices, id: \.self) { i in Text(records[i].text("username")).tag(records[i].text("id")) }
        }
        SecureField("管理员密码", text: $current)
        Button("确认重置", role: .destructive) { reset = true }.disabled(member.isEmpty || current.isEmpty)
            .confirmationDialog("重置后该成员的原密码和所有会话将失效。临时密码 24 小时内有效。", isPresented: $reset, titleVisibility: .visible) {
                Button("确认重置", role: .destructive) {
                    guard let user = records.first(where: { $0.text("id") == member }) else { return }
                    perform { api in
                        let data: Object = [
                            "action": "resetPassword", "current": current, "id": Int(user.number("id")),
                            "username": user.text("username"),
                        ]
                        secret = try await api.object("identity", body: data).text("temporary")
                        current = ""
                    }
                }
            }
        code
    }
}
