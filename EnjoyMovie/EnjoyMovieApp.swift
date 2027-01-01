import SwiftUI

@main struct EnjoyMovieApp: App {
    @State private var app = Session()
    @State private var contact = GlassContact(target: nil, action: nil)
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.base.ignoresSafeArea()
                if app.starting {
                    RadialGradient(
                        colors: [app.palette.accent.opacity(0.17), .clear], center: .center, startRadius: 0,
                        endRadius: 220)
                    VStack(spacing: 24) {
                        BrandMark().frame(width: 55, height: 51).padding(21)
                            .glassPanel(30, interactive: false, tint: app.palette.accent.opacity(0.24))
                        HStack(spacing: 0) {
                            Text("ENJOY").foregroundStyle(app.palette.light)
                            Text("MOVIE").foregroundStyle(app.palette.accent)
                        }.font(.system(size: 15, weight: .semibold)).tracking(2.6)
                    }.offset(y: -12)
                } else if app.api == nil {
                    Login()
                } else {
                    Cinema()
                }
            }
            .background { GlassContactReader(contact: contact) }
            .buttonStyle(LiquidButtonStyle(contact: contact, tint: app.palette.accent))
            .environment(app).preferredColorScheme(.dark).tint(app.palette.accent)
            .task { await app.restore() }
            .onChange(of: phase) { _, p in
                if p == .active {
                    app.persist()
                    app.renewIfNeeded()
                    app.syncHomeIcon()
                }
            }
            .alert(
                "Enjoy Movie", isPresented: Binding(get: { !app.message.isEmpty }, set: { if !$0 { app.message = "" } })
            ) {
                Button("好") { app.message = "" }
            } message: {
                Text(app.message)
            }
        }
    }
}

struct Login: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Session.self) var app
    @State private var mode = "login"
    @State private var username = ""
    @State private var password = ""
    @State private var invitation = ""
    @State private var replacement = ""
    @FocusState private var active: String?
    @State private var visible = false
    @State private var busy = false
    @State private var issue = ""
    @State private var configure = false
    @State private var address = ""
    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 790 || geo.size.width > geo.size.height
            ScrollView {
                Group {
                    if wide {
                        HStack(alignment: .bottom) {
                            Spotlight(login: true, wide: true, topInset: geo.safeAreaInsets.top + 24).frame(
                                maxWidth: .infinity)
                            form.frame(maxWidth: 390).padding(.trailing, 30)
                        }.padding(.vertical, 24)
                    } else {
                        VStack(spacing: 10) {
                            Spotlight(
                                login: true, wide: false, topInset: geo.safeAreaInsets.top
                            ).frame(
                                minHeight: max(
                                    210, geo.size.height - (configure ? 417 : 356) - (mode == "login" ? 0 : 59)))
                            form.padding(.horizontal, 12)
                        }.padding(.bottom, 10)
                    }
                }.frame(minHeight: geo.size.height, alignment: .bottom)
            }.scrollClipDisabled().scrollDismissesKeyboard(.interactively)
                .environment(\.cinemaWidth, geo.size.width)
        }.background { CinemaLight() }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: mode)
        .onAppear {
            address = app.address
            configure = app.address.isEmpty
        }
    }
    @ViewBuilder var form: some View {
        let prompt = mode == "register" ? "设置密码（至少 10 位）" : mode == "recover" ? "临时密码" : "密码"
        VStack(spacing: 0) {
            HStack {
                Text(mode == "login" ? "欢迎回来" : mode == "register" ? "创建账号" : "设置新密码")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                    .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading).padding(.bottom, 5)
                    .contentShape(Rectangle()).onLongPressGesture { configure.toggle() }
                    .accessibilityAction(named: "服务器设置") { configure.toggle() }
                Button {
                    configure.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(configure ? app.palette.light : .white).frame(width: 44, height: 44)
                        .glassPanel(23)
                }.accessibilityLabel("服务器设置")
            }.padding(.bottom, 14)
            VStack(spacing: 0) {
                if configure {
                    field("server.rack") {
                        TextField(
                            "HTTPS 服务器地址", text: $address,
                            prompt: Text("HTTPS 服务器地址").foregroundStyle(.white.opacity(0.66))
                        ).keyboardType(.URL).submitLabel(.next).focused($active, equals: "server.rack")
                    }
                    Divider().padding(.leading, 48)
                }
                field("person") {
                    let label = mode == "register" ? "用户名（3–32 位）" : "账号"
                    TextField(label, text: $username, prompt: Text(label).foregroundStyle(.white.opacity(0.66)))
                        .textContentType(.username).submitLabel(.next).focused($active, equals: "person")
                }
                Divider().padding(.leading, 48)
                field("lock") {
                    Group {
                        if visible {
                            TextField(
                                prompt, text: $password, prompt: Text(prompt).foregroundStyle(.white.opacity(0.66)))
                        } else {
                            SecureField(
                                prompt, text: $password, prompt: Text(prompt).foregroundStyle(.white.opacity(0.66))
                            )
                            .textContentType(mode == "register" ? .newPassword : .password)
                        }
                    }.submitLabel(mode == "login" ? .go : .next).focused($active, equals: "lock")
                    Button {
                        visible.toggle()
                    } label: {
                        Image(systemName: visible ? "eye.slash" : "eye").frame(width: 44, height: 44)
                    }.accessibilityLabel(visible ? "隐藏密码" : "显示密码")
                }
                if mode == "register" {
                    Divider().padding(.leading, 48)
                    field("ticket") {
                        TextField("邀请码", text: $invitation, prompt: Text("邀请码").foregroundStyle(.white.opacity(0.66)))
                            .focused($active, equals: "ticket")
                    }
                }
                if mode == "recover" {
                    Divider().padding(.leading, 48)
                    field("key") {
                        SecureField(
                            "设置新密码（至少 10 位）", text: $replacement,
                            prompt: Text("设置新密码（至少 10 位）").foregroundStyle(.white.opacity(0.66))
                        ).textContentType(.newPassword).focused($active, equals: "key")
                    }
                }
            }.background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 22))
                .overlay(
                    RoundedRectangle(cornerRadius: 22).strokeBorder(
                        active == nil ? Color.white.opacity(0.16) : app.palette.light.opacity(0.68), lineWidth: 1
                    ).allowsHitTesting(false))
            if !issue.isEmpty {
                Text(issue).font(.footnote).foregroundStyle(app.palette.light)
                if !configure { Button { configure = true } label: { Text("服务器设置").compactAction(app.palette.light) } }
            }
            Button(action: submit) {
                HStack {
                    if busy {
                        ProgressView()
                    } else {
                        CinemaMark().fill(app.palette.accent, style: FillStyle(eoFill: true))
                            .colorMultiply(Color(white: 0.44))
                            .frame(width: 22, height: 20).accessibilityHidden(true)
                    }
                    Text(mode == "login" ? "登录 Enjoy Movie" : mode == "register" ? "注册并登录" : "保存并登录")
                }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 50).pearl()
            }.padding(.top, 15)
            Button {
                issue = ""
                visible = false
                active = nil
                mode = mode == "login" ? "register" : "login"
            } label: {
                Text(mode == "login" ? "使用邀请码注册" : "返回登录").compactAction(app.palette.light)
            }
        }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 9).glassPanel(
            34, interactive: false, tint: app.palette.accent.opacity(0.13)
        ).disabled(
            busy
        ).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
        .onSubmit {
            switch active {
            case "server.rack": active = "person"
            case "person": active = "lock"
            case "lock" where mode == "register": active = "ticket"
            case "lock" where mode == "recover": active = "key"
            default: submit()
            }
        }
    }
    func field<V: View>(_ icon: String, @ViewBuilder content: () -> V) -> some View {
        HStack(spacing: 12) {
            Group { if icon.isEmpty { Color.clear } else { Image(systemName: icon) } }.frame(width: 22, height: 22)
                .foregroundStyle(app.palette.light)
            content()
        }
        .font(.system(size: 16)).padding(.horizontal, 14).frame(height: 54).background(
            active == icon ? app.palette.accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 20)
        )

        .foregroundStyle(.white)
    }
    func submit() {
        guard !busy else { return }
        busy = true
        issue = ""
        Task {
            defer { busy = false }
            do {
                var fields = ["username": username, "password": password, "mode": mode]
                if mode == "register" { fields["invitation"] = invitation }
                if mode == "recover" { fields["replacement"] = replacement }
                if configure { app.address = try Endpoint(address).base.absoluteString }
                try await app.login(fields)
            } catch Failure.replacePassword { mode = "recover" } catch { issue = error.localizedDescription }
        }
    }
}
