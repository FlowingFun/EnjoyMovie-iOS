import PhotosUI
import SwiftUI

struct Settings: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Session.self) var app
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
    @State private var copied = false
    @Environment(\.scenePhase) private var phase
    @State private var inviteLoadFailed = false
    @State private var revoking: Int?
    @State private var secret = ""
    @State private var member = ""
    @State private var reset = false
    @GestureState private var pull: CGFloat = 0
    private var role: String { app.user.flag("admin") ? "管理员" : "成员" }
    private var isEditor: Bool { page == "修改密码" || page == "编辑资料" }

    var body: some View {
        GeometryReader { geo in
            // Only the viewport sets the sheet height. Never offset the panel into the keyboard.
            let inset = geo.safeAreaInsets.bottom > 60 ? 0 : geo.safeAreaInsets.bottom
            let screen = geo.size.height + geo.safeAreaInsets.top + inset
            let height = min(max(640, screen * 0.9), geo.size.height + inset - 16, 900)
            let bottom = max(22, inset - 6)
            let showPreferencesFooter = page.isEmpty && tab != 2
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.31).background(.ultraThinMaterial).ignoresSafeArea().onTapGesture { close() }
                VStack(spacing: 0) {
                    if page.isEmpty {
                        Text("个人设置").font(.system(size: 20, weight: .semibold, design: .serif))
                            .frame(maxWidth: .infinity, minHeight: 44).padding(.top, 23)
                    } else {
                        subheading.padding(.horizontal, 21)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if !issue.isEmpty { Text(issue).foregroundStyle(app.palette.light).padding(.vertical, 10) }
                            if busy && page != "邀请码管理" { ProgressView() }
                            switch page {
                            case "我的账号": account
                            case "编辑资料": edit
                            case "修改密码": changePassword
                            case "邀请码管理": invitations
                            case "重置成员密码": members
                            default: preferences(screen)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 21).padding(.bottom, showPreferencesFooter ? 8 : bottom).padding(.top, 1)
                    }
                    .id(page).transition(.opacity).scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                    .frame(maxHeight: .infinity)
                    if showPreferencesFooter {
                        preferenceActions.padding(.horizontal, 21).padding(.top, 8).padding(.bottom, bottom)
                    }
                }
                .frame(maxWidth: 620).frame(height: max(1, height))
                .overlay(alignment: .top) { grip }
                .overlay(alignment: .topTrailing) {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34).background(.white.opacity(0.095), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }.accessibilityLabel("关闭设置").padding(.trailing, 14).padding(.top, 23)
                }
                .glassPanel(36, interactive: false, tint: app.palette.accent.opacity(0.12))
                .background { backdrop.clipShape(RoundedRectangle(cornerRadius: 36)) }
                .padding(.horizontal, 9)
                .offset(y: max(0, inset - 12) + pull)
                .disabled(busy)
            }
        }
        .font(.system(size: 14)).foregroundStyle(.white)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: page)
        .onAppear { draft = app.prefs }
        .onDisappear { app.previewTheme = nil }
        .accessibilityAction(.escape) { close() }
    }
    private func close() { if !busy { app.settings = false } }
    private var grip: some View {
        Button(action: close) {
            Capsule().fill(.white.opacity(0.35)).frame(width: 36, height: 4)
                .frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
        }.accessibilityLabel("关闭设置")
            .simultaneousGesture(
                DragGesture().updating($pull) { v, dy, _ in dy = max(0, v.translation.height) }
                    .onEnded { value in if value.predictedEndTranslation.height > 120 { close() } })
    }
    private var backdrop: some View {
        ZStack(alignment: .top) {
            Color.base.opacity(0.77)
            RadialGradient(
                colors: [app.palette.accent.opacity(0.22), .clear],
                center: .topTrailing, startRadius: 0, endRadius: 400)
        }.allowsHitTesting(false)
    }
    private var subheading: some View {
        Text(page).font(.system(size: 20, weight: .semibold, design: .serif)).frame(maxWidth: .infinity).frame(
            height: 44
        )
        .overlay(alignment: .leading) {
            Button {
                open(isEditor ? "我的账号" : "")
            } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .medium))
                    .frame(width: 34, height: 34).background(.white.opacity(0.095), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Circle())
            }.accessibilityLabel("返回")
        }.padding(.top, 23).padding(.bottom, 14)
    }
    func open(_ destination: String) {
        logout = false
        page = destination
        records = []
        inviteLoadFailed = false
        issue = ""
        secret = ""
        copied = false
        revoking = nil
        current = ""
        password = ""
        repeatPassword = ""
        member = ""
        username = app.user.text("username")
        selection = nil
        photo = nil
        removeAvatar = false
        if destination == "邀请码管理" {
            perform { api in try await reloadInvites(api) }
        } else if destination == "重置成员密码" {
            perform { api in records = try await api.list("members") }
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
    @ViewBuilder private func preferences(_ screen: CGFloat) -> some View {
        // Use the extra height on taller phones for the preview and controls.
        let room = min(1, max(0, (screen - 710) / 150))
        let previewHeight = min(158, max(94, 94 + (screen - 710) * 0.43))
        let swatchHeight = min(60, max(44, screen * 0.059 + 6 * room))
        Button {
            open("我的账号")
        } label: {
            HStack(spacing: 12) {
                Avatar(size: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.user.text("username")).font(.system(size: 23, weight: .semibold, design: .serif))
                        .lineLimit(1)
                    Text(role).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()

                Image(systemName: "chevron.right").font(.caption2)
            }.contentShape(Rectangle())
        }.accessibilityHint("打开我的账号").padding(.top, 9 + 6 * room).padding(.bottom, 20 + 6 * room)
        let labels = ["影院主题", "观影偏好"] + (app.user.flag("admin") ? ["用户管理"] : [])
        HStack(spacing: 4) {
            ForEach(labels.indices, id: \.self) { i in
                Button {
                    tab = i
                } label: {
                    Text(labels[i]).font(.system(size: 13, weight: tab == i ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(tab == i ? Color.white : Color.white.opacity(0.70))
                        .background(
                            tab == i ? app.palette.accent.opacity(0.26) : .clear, in: Capsule()
                        ).frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityAddTraits(tab == i ? .isSelected : [])
            }
        }.padding(.horizontal, 4).background(.black.opacity(0.23), in: Capsule()).padding(.bottom, 20 + 6 * room)
        if tab == 0 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(app.palette.name).font(.system(size: 24, weight: .medium, design: .serif))
                    Spacer()
                    BrandMark().frame(width: 29, height: 27).padding(.leading, 2)
                        .frame(width: 54, height: 54).glassPanel(27, interactive: false)
                        .accessibilityHidden(true)
                }
                .padding(18).frame(height: previewHeight)
                .background {
                    Artwork(film: app.palette.art, large: true).overlay(
                        LinearGradient(
                            colors: [Color.black.opacity(0.8), app.palette.accent.opacity(0.31)], startPoint: .leading,
                            endPoint: .trailing))
                }.clipShape(RoundedRectangle(cornerRadius: 21))
            }.padding(.bottom, 15 + 5 * room)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 8 + 4 * room) {
                ForEach(Palette.all) { palette in
                    Button {
                        app.previewTheme = palette.id
                        draft["theme"] = palette.id
                    } label: {
                        swatch(palette, height: swatchHeight)
                    }.accessibilityAddTraits(app.palette.id == palette.id ? .isSelected : [])
                }
            }
        } else if tab == 1 {
            VStack(spacing: 10 * room) {
                preference("自动连播", "本集结束后自动播放下一集", "autoplay")
                Divider().padding(.leading, 16)
                preference("个性化推荐", "根据收藏与观看记录为你推荐", "personalized")
                Divider().padding(.leading, 16)
                preference("首页显示「继续观看」", "隐藏后仍会保留播放进度", "show_resume")
            }.padding(.vertical, 10 * room).panel()
        } else {
            VStack(spacing: 12 * room) {
                action("邀请码管理", "ticket")
                Divider().padding(.leading, 48)
                action("重置成员密码", "key")
            }.padding(.horizontal, 15).padding(.vertical, 12 * room).panel()
        }
    }
    private var preferenceActions: some View {
        footer(
            "恢复默认", "保存设置",
            cancel: {
                draft["theme"] = "ember"
                app.previewTheme = "ember"
                for key in ["autoplay", "personalized", "show_resume"] { draft[key] = true }
            }
        ) {
            perform { api in
                let saved = try await api.object("preferences", body: draft)
                guard app.api?.token == api.token else { return }
                app.apply(saved)
                app.previewTheme = nil
                app.settings = false
            }
        }
    }
    private func swatch(_ palette: Palette, height: CGFloat) -> some View {
        let selected = app.palette.id == palette.id
        return HStack(spacing: 9) {
            Circle().fill(palette.gradient).frame(width: 23, height: 23)
                .overlay(Circle().strokeBorder(.white.opacity(0.44), lineWidth: 0.65))
            Text(palette.name).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if selected { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(palette.light) }
        }.padding(.horizontal, 12).frame(height: height)
            .background(selected ? palette.accent.opacity(0.13) : Color.white.opacity(0.05), in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? palette.light.opacity(0.8) : .white.opacity(0.09)))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func preference(_ title: String, _ hint: String, _ key: String) -> some View {
        Toggle(isOn: toggle(key)) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 15))
                Text(hint).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }.tint(app.palette.accent).padding(.horizontal, 16).frame(minHeight: 78)
    }
    private func action(_ title: String, _ icon: String) -> some View {
        Button {
            open(title)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(app.palette.light).frame(
                    width: 36, height: 36
                ).background(app.palette.accent.opacity(0.12), in: Circle())
                Text(title).font(.system(size: 15, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.frame(minHeight: 60).contentShape(Rectangle())
        }
    }
    private func footer(
        _ left: String = "取消", _ right: String, enabled: Bool = true, cancel: (() -> Void)? = nil,
        submit: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Button {
                if let cancel { cancel() } else { open(isEditor ? "我的账号" : "") }
            } label: {
                Text(left).compactAction(.white.opacity(0.82), height: 36)
            }
            Spacer(minLength: 0)
            Button(action: submit) { Text(right).sheetButton(app.palette, danger: logout) }.frame(maxWidth: 185).disabled(
                !enabled
            ).opacity(
                enabled ? 1 : 0.45)
        }
    }
    @ViewBuilder var account: some View {
        VStack(spacing: 4) {
            Avatar(size: 82)
            Text(app.user.text("username")).font(.system(size: 18, weight: .bold)).padding(.top, 5)
            Text(role).font(.system(size: 12)).foregroundStyle(app.palette.light)
        }.frame(maxWidth: .infinity).padding(.bottom, 20)
        VStack(spacing: 0) {
            action("编辑资料", "square.and.pencil")
            Divider()
            action("修改密码", "lock")
        }.padding(.horizontal, 15).panel().padding(.bottom, 14)
        if logout {
            VStack(alignment: .leading, spacing: 12) {
                Text("要在这台设备上退出登录吗？")
                footer("取消", "确认退出", cancel: { logout = false }) { app.logout() }
            }.padding(15).panel()
        } else {
            Button {
                logout = true
            } label: {
                Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .font(.system(size: 13)).foregroundStyle(Color(rgb: 0xff9898)).frame(maxWidth: .infinity, minHeight: 45)
        }
    }
    func field<V: View>(_ name: String, @ViewBuilder input: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).frame(height: 19)
            input().font(.system(size: 16)).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 52)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))
        }
    }
    @ViewBuilder var edit: some View {
        let accent = app.palette.light
        HStack(spacing: 12) {
            PhotosPicker(selection: $selection, matching: .images) {
                HStack(spacing: 12) {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(
                            Circle()).allowsHitTesting(false)
                    } else {
                        Avatar(size: 64, defaultOnly: removeAvatar)
                    }
                    Text("更换头像").compactAction(accent)
                }.contentShape(Rectangle())
            }.task(id: selection) {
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
            if photo != nil || (!removeAvatar && !app.user.text("avatar").isEmpty) {
                Button {
                    removeAvatar = true
                    selection = nil
                    photo = nil
                } label: { Text("恢复默认").compactAction(app.palette.light) }
            }
        }.font(.system(size: 13)).foregroundStyle(app.palette.light).padding(.top, 6).padding(.bottom, 20)
        field("用户名") { TextField("", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled() }
        Text("3–32 位，支持中文、字母、数字及 -、_").font(.caption).foregroundStyle(.secondary).padding(.top, 8)
        if username != app.user.text("username") { Text("下次登录请使用新用户名，密码不变。").font(.caption) }
        footer("取消", "保存资料") {
            perform { api in
                var data: Object = ["username": username, "revision": Int(app.user.number("revision"))]
                if removeAvatar { data["pixels"] = NSNull() }
                if let photo { data["pixels"] = try rgb(photo) }
                let user = try await api.object("identity", body: data)
                app.user.merge(user) { _, new in new }
                open("我的账号")
            }
        }.padding(.top, 22)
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
        VStack(alignment: .leading, spacing: 20) {
            Label("修改后，其他设备需重新登录。", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
            field("当前密码") { SecureField("", text: $current).textContentType(.password) }
            field("新密码") { SecureField("10–128 位", text: $password).textContentType(.newPassword) }
            field("确认新密码") { SecureField("", text: $repeatPassword).textContentType(.newPassword) }
            footer("取消", "确认修改") {
                guard password == repeatPassword else {
                    issue = "两次密码不一致"
                    return
                }
                perform { api in
                    _ = try await api.object(
                        "identity", body: ["action": "password", "current": current, "new": password])
                    open("我的账号")
                    issue = "密码已修改"
                }
            }
        }
    }
    private func copySecret() {
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": secret]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
        copied = true
    }
    private var code: some View {
        HStack(spacing: 8) {
            Text(secret).font(.system(size: 15, weight: .medium, design: .monospaced)).minimumScaleFactor(0.8)
                .textSelection(.enabled).privacySensitive().fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: copySecret) {
                Text(copied ? "已复制" : "复制").compactAction(app.palette.light)
            }.fixedSize()
        }.padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 5).panel()
    }
    private func reloadInvites(_ api: Service) async throws {
        let rows: [Object]
        do {
            rows = try await api.list("invitations")
        } catch Failure.expired {
            throw Failure.expired
        } catch {
            if !Task.isCancelled && page == "邀请码管理" && app.api?.token == api.token {
                inviteLoadFailed = true
            }
            return
        }
        guard !Task.isCancelled, page == "邀请码管理", app.api?.token == api.token else { return }
        inviteLoadFailed = false
        if !(records as NSArray).isEqual(to: rows) { records = rows }
        if !secret.isEmpty
            && !rows.contains(where: {
                $0.text("status") == "active" && $0.text("suffix") == String(secret.suffix(4))
            })
        {
            secret = ""
        }
    }
    private func generate() {
        perform { api in
            let result = try await api.object("invitations", body: ["action": "issue", "days": 7])
            secret = result.text("code")
            copied = false
            try await reloadInvites(api)
        }
    }
    @ViewBuilder private var invitations: some View {
        if secret.isEmpty {
            HStack(spacing: 8) {
                Text("限一人使用 · 7 天有效").lineLimit(2).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
                Button(action: generate) { Text("生成邀请码").sheetButton(app.palette) }.fixedSize(horizontal: true, vertical: false)
            }
        } else {
            code
            HStack {
                Text("仅显示一次，请及时复制").foregroundStyle(.secondary)
                Spacer()
                Button(action: generate) { Text("再生成").compactAction(app.palette.light) }
            }.font(.system(size: 13))
        }
        HStack(spacing: 10) {
            Text("邀请记录").font(.system(size: 15, weight: .semibold))
            if busy { ProgressView().controlSize(.small) }
        }.frame(minHeight: 32).padding(.top, secret.isEmpty ? 20 : 4)
            .task(id: phase == .active && !busy && revoking == nil) {
                // The task lives with this page and is cancelled on edits, dismissal or backgrounding.
                guard phase == .active, !busy, revoking == nil, let api = app.api else { return }
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(10))
                        try await reloadInvites(api)
                    } catch Failure.expired {
                        if !Task.isCancelled { app.handle(Failure.expired, api) }
                        return
                    } catch {
                        return
                    }
                }
            }
        if inviteLoadFailed {
            HStack {
                Text("暂时无法更新记录").foregroundStyle(.secondary)
                Spacer()
                Button {
                    perform { api in try await reloadInvites(api) }
                } label: {
                    Text("重试").compactAction(app.palette.light)
                }.foregroundStyle(app.palette.light)
            }
        } else if records.isEmpty && !busy && issue.isEmpty {
            Text("暂无邀请记录").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 64)
        }
        ForEach(records.indices, id: \.self) { i in
            if i > 0 { Divider() }
            invitationRow(records[i])
        }
    }
    private func invitationRow(_ row: Object) -> some View {
        let id = Int(row.number("id"))
        let status = row.text("status")
        let suffix = row.text("suffix")
        let label = row.text("label")
        let state = ["used": "已使用", "active": "未使用", "expired": "已过期", "revoked": "已撤销"][status] ?? status
        let time = Date(timeIntervalSince1970: row.number(status == "used" ? "used_at" : "expires"))
        let date = time.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if !label.isEmpty { Text(label).lineLimit(1) }
                    Text("•••• " + suffix).monospaced().fixedSize().layoutPriority(1)
                    Text(state).font(.system(size: 12))
                        .foregroundStyle(status == "active" ? app.palette.light : Color.white.opacity(0.63)).fixedSize()
                }
                if status == "used" {
                    Text(row.text("member") + " · " + date + " 注册").font(.caption).foregroundStyle(.secondary)
                } else if status != "revoked" {
                    Text(date + " 到期").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if status == "active" {
                Button {
                    revoking = id
                } label: {
                    Text("撤销").compactAction(Color(rgb: 0xffb0ab), height: 30, inset: 8)
                }
                .accessibilityLabel("撤销尾号 " + suffix + " 的邀请码")
                .confirmationDialog(
                    "撤销后，尾号 " + suffix + " 的邀请码将立即失效。",
                    isPresented: Binding(get: { revoking == id }, set: { if !$0 { revoking = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("确认撤销", role: .destructive) {
                        perform { api in
                            _ = try await api.object("invitations", body: ["action": "revoke", "id": id])
                            if secret.hasSuffix(suffix) { secret = "" }
                            try await reloadInvites(api)
                        }
                    }
                    Button("取消", role: .cancel) {}
                }
            }
        }.frame(minHeight: 44).padding(.vertical, 8)
    }
    @ViewBuilder var members: some View {
        if secret.isEmpty && records.isEmpty {
            if !busy && issue.isEmpty {
                Text("暂无可重置的成员账号").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
        } else if secret.isEmpty {
            field("成员账号") {
                Menu {
                    ForEach(records.indices, id: \.self) { i in
                        Button(records[i].text("username")) { member = records[i].text("id") }
                    }
                } label: {
                    HStack {
                        Text(records.first(where: { $0.text("id") == member })?.text("username") ?? "请选择成员")
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption)
                    }
                }
            }.padding(.bottom, 20)
            field("管理员密码") { SecureField("", text: $current) }
            Label("重置后，原密码立即失效，该成员将从所有设备退出登录。", systemImage: "exclamationmark.shield").font(.system(size: 12))
                .foregroundStyle(.secondary).padding(.top, 5)

            footer("取消", "确认重置", enabled: !member.isEmpty && !current.isEmpty) { reset = true }
                .padding(.top, 18)
                .confirmationDialog("重置后该成员的原密码和所有会话将失效。临时密码 24 小时内有效。", isPresented: $reset, titleVisibility: .visible)
            {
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
        } else {
            code
            Text("临时密码仅显示一次，24 小时内有效。请私下交给成员本人。").font(.caption).foregroundStyle(.secondary).padding(.top, 10)
        }
    }
}

extension View {
    fileprivate func panel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        return background(.white.opacity(0.067), in: shape).overlay(
            shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.65).allowsHitTesting(false))
    }
    fileprivate func sheetButton(_ palette: Palette, danger: Bool = false) -> some View {
        self.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(Color.ink)
            .background(
                LinearGradient(
                    colors: [.white, danger ? Color(rgb: 0xffaaa4) : palette.light], startPoint: .topLeading,
                    endPoint: .bottomTrailing), in: Capsule()
            )
            .contentShape(Capsule())
    }
}
