import SwiftUI

@main struct EnjoyMovieApp: App {
    @State private var app = Session()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.base.ignoresSafeArea()
                if app.starting {
                    RadialGradient(
                        colors: [app.palette.accent.opacity(0.17), .clear], center: .center, startRadius: 0,
                        endRadius: 220)
                    VStack(spacing: 20) {
                        BrandMark().frame(width: 82, height: 74)
                        HStack(spacing: 0) {
                            Text("ENJOY")
                            Text("MOVIE").foregroundStyle(app.palette.accent)
                        }.font(.system(size: 16, weight: .bold)).tracking(1.5)
                    }.offset(y: -12)
                } else if app.api == nil {
                    Login()
                } else {
                    Cinema()
                }
            }
            .environment(app).preferredColorScheme(.dark).tint(app.palette.accent)
            .task { await app.restore() }
            .onChange(of: phase) { _, p in if p == .active { app.persist() } }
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
    @Environment(Session.self) var app
    @State private var mode = "login"
    @State private var username = ""
    @State private var password = ""
    @State private var invitation = ""
    @State private var replacement = ""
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
                        VStack(spacing: 23) {
                            Spotlight(login: true, wide: false, topInset: geo.safeAreaInsets.top).frame(
                                minHeight: max(
                                    233, geo.size.height - (configure ? 368 : 309) - (mode == "login" ? 0 : 59)))
                            form.padding(.horizontal, geo.size.width * 0.07)
                        }.padding(.bottom, 4)
                    }
                }.frame(minHeight: geo.size.height, alignment: .bottom)
            }.scrollClipDisabled().scrollDismissesKeyboard(.interactively)
                .environment(\.cinemaWidth, geo.size.width)
        }.onAppear {
            address = app.address
            configure = app.address.isEmpty
        }
    }
    @ViewBuilder var form: some View {
        let prompt = mode == "register" ? "设置密码（至少 10 位）" : mode == "recover" ? "临时密码" : "密码"
        VStack(spacing: 7) {
            Text(mode == "login" ? "欢迎回来" : mode == "register" ? "创建账号" : "设置新密码")
                .font(.custom("STSongti-SC-Bold", size: 26)).tracking(1.5)
                .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading).padding(.bottom, 5)
                .contentShape(Rectangle()).onLongPressGesture { configure.toggle() }
                .accessibilityAction(named: "服务器设置") { configure.toggle() }
            if configure {
                field("server.rack") {
                    TextField("HTTPS 服务器地址", text: $address).keyboardType(.URL)
                }
            }
            field("person") {
                TextField(mode == "register" ? "用户名（3–32 位）" : "账号", text: $username).textContentType(.username)
            }
            field("lock") {
                if visible {
                    TextField(prompt, text: $password)
                } else {
                    SecureField(prompt, text: $password).textContentType(mode == "register" ? .newPassword : .password)
                }
                Button {
                    visible.toggle()
                } label: {
                    Image(systemName: visible ? "eye.slash" : "eye").frame(width: 42, height: 42)
                }
            }
            if mode == "register" { field("ticket") { TextField("邀请码", text: $invitation) } }
            if mode == "recover" {
                field("") { SecureField("设置新密码（至少 10 位）", text: $replacement).textContentType(.newPassword) }
            }
            if !issue.isEmpty {
                Text(issue).font(.footnote).foregroundStyle(app.palette.light)
                if !configure { Button("服务器设置") { configure = true }.font(.footnote) }
            }
            Button(action: submit) {
                HStack {
                    if busy {
                        ProgressView()
                    } else {
                        CinemaMark().fill(Color.ink, style: FillStyle(eoFill: true)).frame(width: 21, height: 19)
                    }
                    Text(mode == "login" ? "登录 Enjoy Movie" : mode == "register" ? "注册并登录" : "保存并登录")
                }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 50).background(
                        app.palette.gradient, in: RoundedRectangle(cornerRadius: 12)
                    ).padding(.top, 15)
            }
            Button(mode == "login" ? "使用邀请码注册" : "返回登录") {
                issue = ""
                mode = mode == "login" ? "register" : "login"
            }.font(.system(size: 14)).foregroundStyle(app.palette.light).frame(height: 45).offset(y: 3)
        }.disabled(busy).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(submit)
    }
    func field<V: View>(_ icon: String, @ViewBuilder content: () -> V) -> some View {
        HStack(spacing: 18) {
            Group { if icon.isEmpty { Color.clear } else { Image(systemName: icon) } }.frame(width: 22, height: 22)
                .foregroundStyle(.white.opacity(0.85))
            content()
        }
        .font(.system(size: 16)).frame(height: 52).overlay(alignment: .bottom) {
            Divider().background(.white.opacity(0.22))
        }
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
