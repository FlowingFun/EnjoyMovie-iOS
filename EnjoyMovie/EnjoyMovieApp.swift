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
                    VStack(spacing: 15) {
                        CinemaMark().fill(app.palette.gradient, style: FillStyle(eoFill: true)).frame(
                            width: 60, height: 54)
                        HStack(spacing: 0) {
                            Text("ENJOY")
                            Text("MOVIE").foregroundStyle(app.palette.accent)
                        }.bold().tracking(2)
                    }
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
                        VStack(spacing: 20) {
                            Spotlight(login: true, wide: false, topInset: geo.safeAreaInsets.top).frame(
                                minHeight: max(233, geo.size.height - (configure ? 366 : 304)))
                            form.padding(.horizontal, geo.size.width * 0.07)
                        }.padding(.bottom, 14)
                    }
                }.frame(minHeight: geo.size.height, alignment: .bottom)
            }.scrollClipDisabled().scrollDismissesKeyboard(.interactively)
                .overlay(alignment: .topTrailing) {
                    Button {
                        configure.toggle()
                    } label: {
                        Image(systemName: "gearshape").foregroundStyle(.white).frame(width: 44, height: 44).glassPanel()
                    }.padding().accessibilityLabel("服务器设置")
                }
        }.onAppear {
            address = app.address
            configure = app.address.isEmpty
        }
    }
    @ViewBuilder var form: some View {
        VStack(spacing: 12) {
            Text(mode == "login" ? "欢迎回来" : mode == "register" ? "使用邀请码注册" : "设置新密码")
                .font(.custom("Songti SC", size: 27)).bold().tracking(1.5).frame(
                    maxWidth: .infinity, alignment: .leading)
            if configure {
                field("server.rack") {
                    TextField("HTTPS 服务器地址", text: $address).keyboardType(.URL)
                }
            }
            field("person") { TextField("账号", text: $username).textContentType(.username) }
            field("lock") {
                if visible {
                    TextField("密码", text: $password)
                } else {
                    SecureField("密码", text: $password).textContentType(mode == "register" ? .newPassword : .password)
                }
                Button {
                    visible.toggle()
                } label: {
                    Image(systemName: visible ? "eye.slash" : "eye")
                }
            }
            if mode == "register" { field("ticket") { TextField("邀请码", text: $invitation) } }
            if mode == "recover" {
                field("lock") { SecureField("设置新密码（至少 10 位）", text: $replacement).textContentType(.newPassword) }
            }
            if !issue.isEmpty { Text(issue).font(.footnote).foregroundStyle(app.palette.light) }
            Button(action: submit) {
                HStack {
                    if busy {
                        ProgressView()
                    } else {
                        CinemaMark().fill(Color.ink, style: FillStyle(eoFill: true)).frame(width: 21, height: 19)
                    }
                    Text(mode == "login" ? "登录 Enjoy Movie" : mode == "register" ? "注册并登录" : "设置新密码并登录")
                }.movieButton(app.palette).padding(.top, 10)
            }
            Button(mode == "login" ? "使用邀请码注册" : "返回登录") {
                issue = ""
                mode = mode == "login" ? "register" : "login"
            }.font(.footnote).padding(.vertical, 5)
        }.disabled(busy).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(submit)
    }
    func field<V: View>(_ icon: String, @ViewBuilder content: () -> V) -> some View {
        HStack(spacing: 18) {
            Image(systemName: icon).foregroundStyle(.secondary)
            content()
        }
        .frame(height: 48).overlay(alignment: .bottom) { Divider().background(.white.opacity(0.22)) }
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
