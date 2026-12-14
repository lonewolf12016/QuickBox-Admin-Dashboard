import SwiftUI
import Combine
import WebKit
import Security
import WidgetKit
#if os(iOS)
import UIKit
import SafariServices
#elseif os(macOS)
import AppKit
#endif

private struct QADWidgetSnapshot: Codable {
    static let appGroupID = "group.com.example.qad"
    static let storageKey = "qad.widget.snapshot.v1"
    static let serverURLKey = "qad.widget.serverURL.v1"

    let updatedAt: Date
    let serverName: String
    let isConnected: Bool
    let isDemo: Bool
    let quickBoxVersion: String?
    let cpuPercent: Double?
    let memoryPercent: Double?
    let rootDiskPercent: Double?
    let activeStreams: Int
    let nowPlayingTitle: String?
    let downloadMbps: Double?
    let uploadMbps: Double?
}

private enum QuickboxTheme {
    static let background = Color(red: 0.035, green: 0.055, blue: 0.10)
    static let panel = Color(red: 0.065, green: 0.095, blue: 0.15)
    static let navigationRail = Color(red: 0.15, green: 0.18, blue: 0.25)
    static let outline = Color(red: 0.11, green: 0.16, blue: 0.24)
    static let green = Color(red: 0.10, green: 0.72, blue: 0.53)
    static let muted = Color(red: 0.58, green: 0.65, blue: 0.75)
    static var bottomTabScrollPadding: CGFloat {
        #if os(macOS)
        0
        #elseif os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? 92 : 0
        #else
        0
        #endif
    }
}

private extension View {
    func quickboxCardOutline(radius: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius).stroke(QuickboxTheme.outline, lineWidth: 1))
    }
}

private struct QuickboxMark: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32)
                .fill(QuickboxTheme.green.opacity(0.13))
            ZStack {
                HexagonShape().fill(Color(red: 0.76, green: 0.81, blue: 0.86))
                    .frame(width: size * 0.55, height: size * 0.55)
                    .offset(x: size * 0.04, y: size * 0.035)
                HexagonShape().fill(QuickboxTheme.green.gradient)
                    .frame(width: size * 0.48, height: size * 0.48)
                    .offset(x: -size * 0.04, y: -size * 0.035)
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: size * 0.23, weight: .semibold))
                    .foregroundStyle(QuickboxTheme.background)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct QuickboxLogoBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let logo = Image("QADDashboardMark")
                let resolvedLogo = context.resolve(logo)
                let markSize: CGFloat = 44
                let spacing: CGFloat = 112
                let rows = Int(ceil(size.height / spacing)) + 3

                for row in -1...rows {
                    let diagonalOffset = CGFloat(row) * spacing * 0.5
                    let firstColumn = Int(floor(-diagonalOffset / spacing)) - 1
                    let lastColumn = Int(ceil((size.width - diagonalOffset) / spacing)) + 1
                    for column in firstColumn...lastColumn {
                        var fadedContext = context
                        fadedContext.opacity = 0.055
                        let x = CGFloat(column) * spacing + diagonalOffset - markSize / 2
                        let y = CGFloat(row) * spacing - markSize / 2
                        let center = CGPoint(x: x + markSize / 2, y: y + markSize / 2)
                        fadedContext.translateBy(x: center.x, y: center.y)
                        fadedContext.rotate(by: .degrees(45))
                        fadedContext.translateBy(x: -center.x, y: -center.y)
                        fadedContext.draw(resolvedLogo, in: CGRect(x: x, y: y, width: markSize, height: markSize))
                    }
                }
            }
            .background(QuickboxTheme.background)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(QuickboxTheme.background)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ServerLogo: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        QuickboxMark(size: size)
                    }
                }
            } else {
                QuickboxMark(size: size)
            }
        }
        .frame(width: displayWidth, height: size)
        .accessibilityLabel("Server logo")
    }

    private var displayWidth: CGFloat {
        #if os(macOS)
        // The server branding image has extra horizontal whitespace and looks
        // undersized in the wider macOS layout at the compact iPhone width.
        size * 2.4
        #else
        size * 1.8
        #endif
    }
}

private struct FoldAlignedPageContent<Content: View>: View {
    let foldRegion: CGRect?
    let availableWidth: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if let foldRegion, foldRegion.width > 0 {
            let center = foldRegion.midX
            let halfWidth = max(0, min(center, availableWidth - center))
            content
                .frame(width: halfWidth * 2)
                .offset(x: center - availableWidth / 2)
                .frame(maxWidth: .infinity)
        } else {
            content.frame(maxWidth: .infinity)
        }
    }
}

private struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.25, y: 0))
            path.addLine(to: CGPoint(x: rect.width * 0.75, y: 0))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height * 0.5))
            path.addLine(to: CGPoint(x: rect.width * 0.75, y: rect.height))
            path.addLine(to: CGPoint(x: rect.width * 0.25, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height * 0.5))
            path.closeSubpath()
        }
    }
}

struct ContentView: View {
    @StateObject private var model = QuickboxModel()
    @AppStorage("qad.welcomeCompleted.v1") private var hasSeenWelcome = false
    @State private var isWelcomePresented = false

    var body: some View {
        Group {
            if model.isConnected {
                DashboardView(model: model)
            } else {
                ConnectionView(model: model)
            }
        }
        .preferredColorScheme(.dark)
        .tint(QuickboxTheme.green)
        .sheet(isPresented: $isWelcomePresented, onDismiss: { hasSeenWelcome = true }) {
            WelcomeView {
                hasSeenWelcome = true
                isWelcomePresented = false
            }
        }
        .onAppear {
            if !hasSeenWelcome { isWelcomePresented = true }
        }
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "qad",
                  let page = url.host?.lowercased(), DashboardPage(rawValue: page) != nil else { return }
            UserDefaults.standard.set(page, forKey: "qad.pendingDashboardPage")
            NotificationCenter.default.post(name: .qadOpenDashboardPage, object: page)
        }
    }
}

private struct WelcomeView: View {
    let onContinue: () -> Void

    private let features: [(String, String, String)] = [
        ("square.grid.2x2.fill", "Applications", "See installed services and open their dashboards."),
        ("server.rack", "System", "Check server health, CPU, memory, storage and versions."),
        ("network", "Network", "View live bandwidth, speed tests and connection history."),
        ("play.rectangle.fill", "Streaming", "See active streams, recent additions and watch activity."),
        ("rectangle.on.rectangle.angled", "Widgets", "Keep useful server and streaming stats close at hand.")
    ]

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .center, spacing: 12) {
                        QuickboxMark(size: 64)
                        Text("Welcome to QuickBox")
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text("Your QuickBox server, all in one place.")
                            .font(.subheadline)
                            .foregroundStyle(QuickboxTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(features, id: \.1) { icon, title, detail in
                            HStack(alignment: .top, spacing: 13) {
                                Image(systemName: icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(QuickboxTheme.green)
                                    .frame(width: 38, height: 38)
                                    .background(QuickboxTheme.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(title).font(.subheadline.weight(.semibold))
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(QuickboxTheme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 15))
                            .quickboxCardOutline(radius: 15)
                        }
                    }

                    Label("Sign in with your QuickBox dashboard account. A read API key unlocks additional System and Network details.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(QuickboxTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(action: onContinue) {
                        Text("Continue to sign in")
                            .fontWeight(.semibold)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(QuickboxTheme.green, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 18)
                }
                .padding(.horizontal, 22)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        #if os(iOS)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
    }
}

private extension Notification.Name {
    static let qadOpenDashboardPage = Notification.Name("qad.openDashboardPage")
}

private struct DemoModeBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
            Text("DEMO MODE").font(.caption.weight(.bold)).tracking(0.7)
            Text("Sample data · Server actions disabled")
                .font(.caption2).foregroundStyle(QuickboxTheme.muted)
            Spacer(minLength: 0)
        }
        .foregroundStyle(QuickboxTheme.green)
        .padding(.horizontal, 18).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(QuickboxTheme.panel)
    }
}

private struct TelemetryFreshness: View {
    let updatedAt: Date?

    private var tint: Color {
        guard let updatedAt else { return QuickboxTheme.muted }
        let age = Date().timeIntervalSince(updatedAt)
        return age < 20 ? QuickboxTheme.green : (age < 120 ? .orange : QuickboxTheme.muted)
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 6, height: 6)
            if let updatedAt {
                Text("Updated \(updatedAt, style: .relative)")
            } else {
                Text("Waiting for telemetry")
            }
        }
        .font(.caption2)
        .foregroundStyle(QuickboxTheme.muted)
        .accessibilityElement(children: .combine)
    }
}

private struct ConnectionView: View {
    @ObservedObject var model: QuickboxModel
    @State private var serverURL = "https://demo.qad.invalid"
    @State private var username = "demo"
    @State private var password = "demo"
    @State private var remember = false

    private var isDemoAddress: Bool {
        URL(string: serverURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() == "demo.qad.invalid"
    }

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            VStack(spacing: 0) {
                Spacer()
                QuickboxMark(size: 68).padding(.bottom, 24)

                Text("QAD")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Your server, at a glance")
                    .font(.subheadline)
                    .foregroundStyle(QuickboxTheme.muted)
                    .padding(.top, 7)
                    .padding(.bottom, 34)

                VStack(alignment: .leading, spacing: 17) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("SERVER ADDRESS").font(.caption2.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                        TextField("", text: $serverURL)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            #endif
                            .autocorrectionDisabled()
                            .textFieldStyle(.plain)
                            .padding(15)
                            .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                        if isDemoAddress {
                            Text("Built-in demo address · replace it with your QuickBox server URL to connect your own server.")
                                .font(.caption2).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("USERNAME").font(.caption2.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                        TextField("QuickBox username", text: $username)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .textContentType(.username)
                            #endif
                            .autocorrectionDisabled()
                            .textFieldStyle(.plain)
                            .padding(15)
                            .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PASSWORD").font(.caption2.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                        SecureField("QuickBox password", text: $password)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .textContentType(.password)
                            #endif
                            .autocorrectionDisabled()
                            .textFieldStyle(.plain)
                            .padding(15)
                            .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                    }
                    Toggle("Remember me on this device", isOn: $remember)
                        .font(.subheadline)
                        .tint(QuickboxTheme.green)

                    if let error = model.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        if isDemoAddress && username == "demo" && password == "demo" {
                            model.startDemo()
                        } else {
                            Task { await model.login(serverURL: serverURL, username: username, password: password, remember: remember) }
                        }
                    } label: {
                        HStack(spacing: 9) {
                            if model.isLoading { ProgressView().tint(.black) }
                            Text(model.isLoading ? "Signing in…" : (isDemoAddress && username == "demo" && password == "demo" ? "Open demo dashboard" : "Sign in"))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(.black)
                        .background(QuickboxTheme.green, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(model.isLoading || serverURL.isEmpty || username.isEmpty || password.isEmpty)
                }
                .padding(20)
                .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 22)).quickboxCardOutline(radius: 22)

                Text("Sign in with your QuickBox dashboard account.")
                    .font(.caption)
                    .foregroundStyle(QuickboxTheme.muted)
                    .padding(.top, 18)
                Spacer()
                Text("Connect over HTTPS or a trusted VPN.")
                    .font(.caption2)
                    .foregroundStyle(QuickboxTheme.muted.opacity(0.8))
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 22)
        }
        .onAppear {
            // Reuse the last real server address after a session expires so
            // the API key lookup stays associated with the same server.
            if let savedAddress = model.savedServerAddress, !savedAddress.isEmpty {
                serverURL = savedAddress
            }
            restoreSavedCredentials(for: serverURL)
        }
        .onChange(of: serverURL) { _, newValue in restoreSavedCredentials(for: newValue) }
    }

    private func restoreSavedCredentials(for address: String) {
        let normalized = address.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: normalized), url.host != nil,
              let saved = APIKeychain.savedLogin(for: url) else { return }
        username = saved.username
        password = saved.password
        remember = true
    }
}

private struct DashboardView: View {
    @ObservedObject var model: QuickboxModel
    @State private var selectedAction: ServiceAction?
    @State private var selectedApp: QuickboxApp?
    @State private var webApp: QuickboxApp?
    @State private var selectedArrival: QuickboxLatestArrival?
    @State private var selection: DashboardPage? = .apps
    @State private var isSettingsPresented = false
    @State private var isRecentMoviesExpanded = false
    @State private var isRecentTVShowsExpanded = false
    @State private var isNewMoviesExpanded = false
    @State private var isNewTVShowsExpanded = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var settingsToolbarPlacement: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #else
        .topBarTrailing
        #endif
    }

    private var showsWideAnalytics: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var wideTabBarHorizontalOffset: CGFloat {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? 70 : 0
        #else
        0
        #endif
    }

    private var usesBottomTabs: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #elseif os(macOS)
        true
        #else
        false
        #endif
    }

    var body: some View {
        GeometryReader { geometry in
            #if os(iOS)
            if geometry.size.width >= 760 {
                wideDashboard(width: geometry.size.width, height: geometry.size.height)
            } else {
                compactDashboard
            }
            #else
            wideDashboard(width: geometry.size.width, height: geometry.size.height)
            #endif
        }
        .tint(QuickboxTheme.green)
        .onAppear { openPendingDashboardPage() }
        .onReceive(NotificationCenter.default.publisher(for: .qadOpenDashboardPage)) { notification in
            guard let page = notification.object as? String else { return }
            openDashboardPage(page)
        }
        .confirmationDialog(
            "\(selectedAction?.title ?? "Restart") \(selectedApp?.label ?? "app")?",
            isPresented: Binding(get: { selectedAction != nil }, set: { if !$0 { selectedAction = nil; selectedApp = nil } }),
            titleVisibility: .visible
        ) {
            Button(selectedAction?.title ?? "Restart", role: selectedAction == .stop ? .destructive : nil) {
                guard let action = selectedAction, let app = selectedApp else { return }
                Task { await model.perform(action, on: app) }
                selectedAction = nil
                selectedApp = nil
            }
            Button("Cancel", role: .cancel) { selectedAction = nil; selectedApp = nil }
        } message: {
            Text("This will send a service command to your QuickBox server.")
        }
        .task { if model.apps.isEmpty { await model.refresh() } }
        #if os(iOS)
        .fullScreenCover(item: $webApp) { app in
            if model.isDemoMode {
                QuickboxWebScreen(app: app, isDemo: true)
            } else if let url = app.webLink {
                QuickboxSafariPresentation(url: url) { webApp = nil }
                    .ignoresSafeArea()
            } else {
                QuickboxWebScreen(app: app, isDemo: false)
            }
        }
        #else
        .sheet(item: $webApp) { app in QuickboxWebScreen(app: app, isDemo: model.isDemoMode) }
        #endif
        .sheet(item: $selectedArrival) { item in
            LatestArrivalDetailSheet(item: item)
                .preferredColorScheme(.dark)
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #elseif os(macOS)
                .presentationSizing(.fitted)
                .frame(minWidth: 520, idealWidth: 680, maxWidth: 820, minHeight: 600, idealHeight: 760, maxHeight: 900)
                #endif
        }
        .sheet(isPresented: $isSettingsPresented) {
            NavigationStack {
                pageContent(.settings)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isSettingsPresented = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            #if os(iOS)
            .presentationDetents([.large])
            #elseif os(macOS)
            .presentationSizing(.fitted)
            .frame(minWidth: 560, idealWidth: 680, maxWidth: 760, minHeight: 650, idealHeight: 780, maxHeight: 900)
            #endif
        }
    }

    private func openPendingDashboardPage() {
        guard let page = UserDefaults.standard.string(forKey: "qad.pendingDashboardPage") else { return }
        openDashboardPage(page)
    }

    private func openDashboardPage(_ rawValue: String) {
        guard let page = DashboardPage(rawValue: rawValue), page != .settings else { return }
        selection = page
        UserDefaults.standard.removeObject(forKey: "qad.pendingDashboardPage")
    }

    private var compactDashboard: some View {
        TabView(selection: Binding(get: { selection ?? .apps }, set: { selection = $0 })) {
            ForEach(featurePages) { page in
                NavigationStack {
                    pageContent(page)
                        .toolbar {
                            ToolbarItem(placement: settingsToolbarPlacement) {
                                settingsButton
                            }
                        }
                }
                    .tabItem { Label(page.title, systemImage: page.icon) }
                    .tag(page)
            }
        }
    }

    private func wideDashboard(width: CGFloat, height: CGFloat) -> some View {
        Group {
            #if os(macOS)
            VStack(spacing: 0) {
                widePageContainer(width: width)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomFeatureTabBar(maxWidth: 360, buttonVerticalPadding: 5)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 12)
            }
            #else
            if usesBottomTabs {
                widePageContainer(width: width)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomFeatureTabBar(maxWidth: 480, buttonVerticalPadding: 7)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)
                    }
            } else {
                widePageContainer(width: width)
                    .safeAreaInset(edge: .trailing, spacing: 0) {
                        wideFeatureTabBar
                            .padding(.trailing, 10)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .offset(x: wideTabBarHorizontalOffset, y: 6)
                    }
            }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(QuickboxTheme.background)
    }

    private func widePageContainer(width: CGFloat) -> some View {
        NavigationStack {
            GeometryReader { pageGeometry in
                #if os(iOS)
                let foldRegion = pageGeometry.reservedRegions(kind: .division).first(where: { $0.isActive })?.frame
                pageContent(selection ?? .apps, foldRegion: foldRegion, containerWidth: pageGeometry.size.width)
                #else
                pageContent(selection ?? .apps, containerWidth: pageGeometry.size.width)
                #endif
            }
            .toolbar {
                ToolbarItem(placement: settingsToolbarPlacement) {
                    settingsButton
                }
            }
        }
        #if os(iOS)
        .environment(\.horizontalSizeClass, width >= 760 ? .regular : .compact)
        #endif
    }

    private var wideFeatureTabBar: some View {
        VStack(spacing: 9) {
            ForEach(featurePages) { page in
                Button { selection = page } label: {
                    Image(systemName: page.icon).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(selection == page ? QuickboxTheme.green : Color.white)
                    .frame(width: 38, height: 34)
                    .background(selection == page ? QuickboxTheme.background : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.title)
                .accessibilityAddTraits(selection == page ? .isSelected : [])
            }

        }
        .padding(7)
        .background(QuickboxTheme.navigationRail, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func bottomFeatureTabBar(maxWidth: CGFloat, buttonVerticalPadding: CGFloat) -> some View {
        HStack(spacing: 4) {
            ForEach(featurePages) { page in
                Button { selection = page } label: {
                    VStack(spacing: 4) {
                        Image(systemName: page.icon).font(.system(size: 16, weight: .semibold))
                        Text(page.title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(selection == page ? QuickboxTheme.green : Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, buttonVerticalPadding)
                    .background(selection == page ? QuickboxTheme.background : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.title)
                .accessibilityAddTraits(selection == page ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(maxWidth: maxWidth)
        .background(QuickboxTheme.navigationRail, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        .frame(maxWidth: .infinity)
    }

    private var featurePages: [DashboardPage] {
        DashboardPage.allCases.filter { $0 != .settings }
    }

    private var recentlyAddedMovies: [RecentArrivalGroup] {
        groupRecentArrivals(model.latestArrivals.filter { $0.isMovie })
    }

    private var recentlyAddedTVShows: [RecentArrivalGroup] {
        groupRecentArrivals(model.latestArrivals.filter { !$0.isMovie })
    }

    private func groupRecentArrivals(_ arrivals: [QuickboxLatestArrival]) -> [RecentArrivalGroup] {
        var groups: [[QuickboxLatestArrival]] = []
        for arrival in arrivals {
            if let match = groups.firstIndex(where: { group in
                !group.contains(where: { $0.serverType.caseInsensitiveCompare(arrival.serverType) == .orderedSame })
                    && RecentArrivalGroup.matches(group[0], arrival)
            }) {
                groups[match].append(arrival)
            } else {
                groups.append([arrival])
            }
        }
        return groups.map(RecentArrivalGroup.init(items:))
    }

    private var newMovies: [RecentArrivalGroup] {
        groupRecentArrivals(model.whatsNewArrivals.filter { $0.isMovie && $0.premiereDate != nil }
            .sorted { ($0.premiereDate ?? .distantPast) > ($1.premiereDate ?? .distantPast) })
    }

    private var newTVShows: [RecentArrivalGroup] {
        groupRecentArrivals(model.whatsNewArrivals.filter { !$0.isMovie && $0.premiereDate != nil }
            .sorted { ($0.premiereDate ?? .distantPast) > ($1.premiereDate ?? .distantPast) })
    }

    private var settingsButton: some View {
        Button { isSettingsPresented = true } label: {
            Image(systemName: "gearshape")
                .foregroundStyle(QuickboxTheme.muted)
        }
        .accessibilityLabel("Settings")
    }

    @ViewBuilder private func pageContent(_ page: DashboardPage, foldRegion: CGRect? = nil, containerWidth: CGFloat? = nil) -> some View {
        VStack(spacing: 0) {
            if model.isDemoMode { DemoModeBanner() }
            Group {
                switch page {
                case .apps: appsPage(foldRegion: foldRegion, containerWidth: containerWidth ?? 0)
                case .system: SystemOverviewPage(model: model, foldRegion: foldRegion, containerWidth: containerWidth ?? 0)
                case .network: NetworkOverviewPage(model: model, foldRegion: foldRegion, containerWidth: containerWidth ?? 0)
                case .streaming: streamingPage(foldRegion: foldRegion, containerWidth: containerWidth ?? 0)
                case .settings: SettingsPage(model: model)
                }
            }
        }
    }

    private func appsPage(foldRegion: CGRect?, containerWidth: CGFloat) -> some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                FoldAlignedPageContent(foldRegion: foldRegion, availableWidth: containerWidth) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        ServerLogo(url: model.logoURL, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.serverName ?? "QAD").font(.title2.bold()).lineLimit(1)
                            Text(model.serverHost).font(.caption).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                        }
                        Spacer()
                        Button { Task { await model.refresh() } } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.headline).foregroundStyle(QuickboxTheme.green)
                                .frame(width: 42, height: 42)
                                #if os(iOS)
                                .background(QuickboxTheme.panel, in: Circle())
                                #endif
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isDemoMode)
                        .accessibilityLabel("Refresh apps")
                    }
                    if let foldRegion, horizontalSizeClass == .regular {
                        HStack(spacing: max(12, foldRegion.width)) {
                            MetricCard(title: "INSTALLED", value: "\(model.apps.count)", icon: "square.grid.2x2.fill")
                            MetricCard(title: "RUNNING", value: "\(model.apps.filter(\.active).count)", icon: "checkmark.circle.fill")
                        }
                    } else {
                        HStack(spacing: 12) {
                            MetricCard(title: "INSTALLED", value: "\(model.apps.count)", icon: "square.grid.2x2.fill")
                            MetricCard(title: "RUNNING", value: "\(model.apps.filter(\.active).count)", icon: "checkmark.circle.fill")
                        }
                    }
                    HStack {
                        Label("Applications", systemImage: DashboardPage.apps.icon).font(.title3.bold())
                        Spacer()
                        Text("\(model.apps.count)").font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted).padding(.horizontal, 10).padding(.vertical, 5).background(QuickboxTheme.panel, in: Capsule())
                    }
                    if model.apps.isEmpty && !model.isLoading {
                        ContentUnavailableView("No apps found", systemImage: "square.grid.2x2", description: Text("Pull to refresh or check the API response."))
                    } else {
                        let sortedApps = model.apps.sorted {
                            $0.label.localizedStandardCompare($1.label) == .orderedAscending
                        }
                        if horizontalSizeClass == .regular {
                            if let foldRegion {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: max(12, foldRegion.width)), GridItem(.flexible())], spacing: 12) {
                                    ForEach(sortedApps) { app in applicationCard(app) }
                                }
                            } else {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                    ForEach(sortedApps) { app in applicationCard(app) }
                                }
                            }
                        } else {
                            LazyVStack(spacing: 11) {
                                ForEach(sortedApps) { app in applicationCard(app) }
                            }
                        }
                    }
                    if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(.orange) }
                }
                .padding(18)
                .padding(.bottom, QuickboxTheme.bottomTabScrollPadding)
                .frame(maxWidth: horizontalSizeClass == .regular ? 1280 : 760)
                }
                .frame(maxWidth: .infinity)
            }.refreshable { await model.refresh() }
        }
        .background(QuickboxTheme.background)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func applicationCard(_ app: QuickboxApp) -> some View {
        ApplicationCard(
            app: app,
            isDemo: model.isDemoMode,
            showsConnectionDetails: horizontalSizeClass == .regular,
            serviceUnavailable: model.serviceUnavailableAppIDs.contains(app.id),
            openWeb: { openApplicationWeb(app) },
            openStreaming: { selection = .streaming }
        ) { action in
            selectedApp = app
            selectedAction = action
        }
    }

    private func openApplicationWeb(_ app: QuickboxApp) {
        #if os(macOS)
        if model.isDemoMode {
            webApp = app
        } else if let url = app.webLink {
            NSWorkspace.shared.open(url)
        }
        #else
        webApp = app
        #endif
    }

    private func streamingPage(foldRegion: CGRect?, containerWidth: CGFloat) -> some View {
        let recentMovies = recentlyAddedMovies
        let recentTV = recentlyAddedTVShows
        let releasedMovies = newMovies
        let releasedTV = newTVShows
        return ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                FoldAlignedPageContent(foldRegion: foldRegion, availableWidth: containerWidth) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Streaming", systemImage: DashboardPage.streaming.icon).font(.title3.bold())
                            TelemetryFreshness(updatedAt: model.streamingUpdatedAt)
                        }
                        Spacer()
                        Button {
                            Task {
                                await model.refreshStreaming()
                                if showsWideAnalytics { await model.refreshStreamingAnalytics() }
                            }
                        } label: {
                            Group {
                                if model.isRefreshingStreaming {
                                    ProgressView().tint(QuickboxTheme.green)
                                } else {
                                    Image(systemName: "arrow.clockwise").font(.headline).foregroundStyle(QuickboxTheme.green)
                                }
                            }
                            .frame(width: 40, height: 40)
                            #if os(iOS)
                            .background(QuickboxTheme.panel, in: Circle())
                            #endif
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isRefreshingStreaming || model.isDemoMode)
                        .accessibilityLabel("Refresh streaming data")
                    }

                    if let error = model.streamingError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 14)).quickboxCardOutline(radius: 14)
                    }

                    HStack(spacing: foldRegion.map { max(12, $0.width) } ?? 12) {
                        MetricCard(title: "ACTIVE STREAMS", value: "\(model.streamingStats?.activeSessions ?? model.streamingSessions.count)", icon: "play.fill")
                        MetricCard(title: "TRANSCODING", value: "\(model.streamingStats?.transcodingSessions ?? 0)", icon: "cpu")
                    }
                    HStack(spacing: foldRegion.map { max(12, $0.width) } ?? 12) {
                        MetricCard(title: "DIRECT PLAY", value: "\(model.streamingStats?.directPlaySessions ?? 0)", icon: "play.circle")
                        MetricCard(title: "PAUSED", value: "\(model.streamingStats?.pausedSessions ?? 0)", icon: "pause.fill")
                    }

                    HStack {
                        Text("Now playing").font(.title3.bold())
                        Spacer()
                        Text("\(model.streamingSessions.count)").font(.caption.weight(.semibold))
                            .foregroundStyle(QuickboxTheme.muted).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(QuickboxTheme.panel, in: Capsule())
                    }
                    if model.streamingSessions.isEmpty && model.hasLoadedStreaming {
                        ContentUnavailableView("Nothing streaming", systemImage: "tv", description: Text("Active Plex, Emby, or Jellyfin sessions will appear here."))
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                    } else if !model.streamingSessions.isEmpty {
                        LazyVStack(spacing: 10) {
                            ForEach(model.streamingSessions) { session in
                                StreamingSessionCard(session: session, isDemo: model.isDemoMode) {
                                    selectedArrival = QuickboxLatestArrival(streamingSession: session)
                                }
                            }
                        }
                    }

                    arrivalGroupHeading("Recently Added", icon: "clock", count: recentMovies.count + recentTV.count)
                    recentArrivalsSection("Movies", icon: "film", items: recentMovies, emptyText: "No movies added recently.", isExpanded: $isRecentMoviesExpanded)
                    recentArrivalsSection("TV Shows", icon: "tv", items: recentTV, emptyText: "No TV shows added recently.", isExpanded: $isRecentTVShowsExpanded)

                    arrivalGroupHeading("What’s New", icon: "sparkles", count: releasedMovies.count + releasedTV.count)
                    recentArrivalsSection("Movies", icon: "film", items: releasedMovies, emptyText: "No newly released movies found.", isExpanded: $isNewMoviesExpanded)
                    recentArrivalsSection("TV Shows", icon: "tv", items: releasedTV, emptyText: "No newly released TV shows found.", isExpanded: $isNewTVShowsExpanded)
                    if model.isRefreshingStreaming && !model.hasLoadedStreaming {
                        ProgressView("Loading streaming data…").frame(maxWidth: .infinity).tint(QuickboxTheme.green)
                    }
                    if showsWideAnalytics { StreamingAnalyticsPanel(model: model) }
                }
                .padding(18)
                .padding(.bottom, QuickboxTheme.bottomTabScrollPadding)
                .frame(maxWidth: horizontalSizeClass == .regular ? 1280 : 760)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            if !model.hasLoadedStreaming { await model.refreshStreaming() }
            if showsWideAnalytics && model.streamingAnalyticsOverview == nil { await model.refreshStreamingAnalytics() }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await model.refreshStreaming(forceWidgetReload: false)
                if showsWideAnalytics { await model.refreshStreamingAnalytics() }
            }
        }
        .refreshable {
            await model.refreshStreaming()
            if showsWideAnalytics { await model.refreshStreamingAnalytics() }
        }
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private func arrivalGroupHeading(_ title: String, icon: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.title3.bold())
            Spacer()
            Text("\(count)").font(.caption.weight(.semibold))
                .foregroundStyle(QuickboxTheme.muted).padding(.horizontal, 10).padding(.vertical, 5)
                .background(QuickboxTheme.panel, in: Capsule())
        }
        .padding(.top, 6)
    }

private struct StreamingAnalyticsPanel: View {
    @ObservedObject var model: QuickboxModel
    @State private var isExpanded = false
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Label("Watch Analytics", systemImage: "chart.bar.xaxis").font(.title3.bold())
                        Spacer(minLength: 8)
                        if let updatedAt = model.streamingAnalyticsUpdatedAt {
                            Text("Updated \(updatedAt, style: .relative) ago")
                                .font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Collapse Watch Analytics" : "Expand Watch Analytics")

                Button { Task { await model.refreshStreamingAnalytics() } } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(QuickboxTheme.green)
                        .frame(width: 34, height: 34)
                        #if os(iOS)
                        .background(QuickboxTheme.panel, in: Circle())
                        #endif
                }
                .buttonStyle(.plain)
                .disabled(model.isRefreshingAnalytics || model.isDemoMode)
                .accessibilityLabel("Refresh watch analytics")
            }

            if isExpanded && model.isRefreshingAnalytics && model.streamingAnalyticsOverview == nil {
                ProgressView("Loading watch analytics…").tint(QuickboxTheme.green)
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16))
            } else if isExpanded && model.streamingAnalyticsOverview == nil,
                      model.streamingAnalyticsTopUsers.isEmpty,
                      model.streamingAnalyticsTopTitles.isEmpty,
                      model.streamingAnalyticsRecentPlays.isEmpty {
                ContentUnavailableView(
                    "Watch analytics unavailable",
                    systemImage: "chart.bar.xaxis",
                    description: Text(model.streamingAnalyticsError ?? "Enable WSDashboard analytics on your QuickBox server, then refresh.")
                )
                .frame(maxWidth: .infinity, minHeight: 130)
                .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16))
                .quickboxCardOutline(radius: 16)
            } else if isExpanded {
                LazyVGrid(columns: columns, spacing: 12) {
                    analyticsMetric("WATCH TIME", value: AnalyticsPayload.watchTime(model.streamingAnalyticsOverview), icon: "clock")
                    analyticsMetric("SESSIONS", value: AnalyticsPayload.metric(model.streamingAnalyticsOverview, keys: ["sessionCount", "sessionsCount", "totalSessions", "sessions", "count", "playCount", "totalPlays", "totalSessionCount", "sessionsTotal", "sessionTotal", "playbackSessions", "totalCount", "totalViews", "playsCount", "totalPlaysCount", "totalStreams", "streamCount", "totalPlaybackSessions", "playbackCount"]), icon: "play.circle")
                    analyticsMetric("DIRECT PLAY", value: AnalyticsPayload.percent(model.streamingAnalyticsOverview, keys: ["directPlayPercent", "directPlayPct", "directPlayRate", "directPlayPercentage", "directPlayShare", "directPlaySessionsPercent", "directPlay", "direct_play"]), icon: "play.rectangle")
                    analyticsMetric("TRANSCODE", value: AnalyticsPayload.percent(model.streamingAnalyticsOverview, keys: ["transcodePercent", "transcodePct", "transcodingPercent", "transcodeRate", "transcodePercentage", "transcodeShare", "transcodeSessionsPercent", "transcode", "transcoded"]), icon: "cpu")
                }

                if !AnalyticsPayload.chartValues(model.streamingAnalyticsTimeSeries).isEmpty {
                    analyticsCard(title: "Watch time trend", icon: "chart.xyaxis.line") {
                        MetricSparkline(values: AnalyticsPayload.chartValues(model.streamingAnalyticsTimeSeries), tint: QuickboxTheme.green)
                            .frame(height: 96)
                    }
                }

                if model.streamingAnalyticsStreamTypes != nil {
                    let playbackRows = AnalyticsPayload.playbackRows(model.streamingAnalyticsStreamTypes)
                    if !playbackRows.isEmpty {
                    analyticsCard(title: "Playback methods", icon: "play.rectangle") {
                        VStack(spacing: 8) {
                            ForEach(Array(playbackRows.prefix(4).enumerated()), id: \.offset) { _, row in
                                HStack {
                                    Text(AnalyticsPayload.string(row, keys: ["label", "name", "type", "method", "playMethod"], fallback: "Playback"))
                                    Spacer()
                                    Text(AnalyticsPayload.percent(row, keys: ["percent", "percentage", "share", "value", "count", "sessions"]))
                                }
                                .font(.caption)
                                .foregroundStyle(QuickboxTheme.muted)
                            }
                        }
                    }
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    analyticsList(title: "Top users", icon: "person.2", rows: model.streamingAnalyticsTopUsers, nameKeys: ["userName", "username", "name", "user"], valueKeys: ["watchTime", "watchTimeSecs", "totalWatchTimeSecs", "watchTimeSeconds", "totalWatchTime", "totalWatchTimeSeconds", "watchTimeHours", "totalWatchTimeHours", "watchTimeMinutes", "totalWatchTimeMinutes", "watchTimeMs", "totalWatchTimeMs", "watchDuration", "watchDurationSeconds", "totalWatchDuration", "totalWatchDurationSeconds", "watchDurationMs", "totalWatchDurationMs", "watchedSeconds", "totalWatchSeconds", "secondsWatched", "durationSeconds", "duration", "sessionsCount", "sessions", "playCount", "totalPlays", "count"])
                    analyticsList(title: "Top titles", icon: "film", rows: model.streamingAnalyticsTopTitles, nameKeys: ["title", "titleName", "itemTitle", "itemName", "mediaTitle", "mediaName", "displayTitle", "displayName", "originalTitle", "label", "name"], valueKeys: ["playCount", "plays", "sessions", "totalPlays", "totalPlaysCount", "count", "viewCount"])
                }

                if !model.streamingAnalyticsRecentPlays.isEmpty {
                    analyticsCard(title: "Recent plays", icon: "clock.arrow.circlepath") {
                        VStack(spacing: 8) {
                            ForEach(Array(model.streamingAnalyticsRecentPlays.prefix(5).enumerated()), id: \.offset) { index, row in
                                HStack(alignment: .top, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(AnalyticsPayload.string(row, keys: ["title", "itemTitle", "mediaTitle", "name"], fallback: "Untitled"))
                                            .font(.caption.weight(.semibold)).lineLimit(1)
                                        Text(AnalyticsPayload.string(row, keys: ["userName", "username", "user", "deviceName", "device"], fallback: "Playback"))
                                            .font(.caption2).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text(AnalyticsPayload.timestamp(row, keys: ["playedAt", "startedAt", "timestamp", "date", "createdAt", "lastPlayedAt", "lastPlayed", "played_at"]))
                                        .font(.caption2).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                                }
                                if index < min(model.streamingAnalyticsRecentPlays.count, 5) - 1 {
                                    Divider().overlay(QuickboxTheme.muted.opacity(0.16))
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 18))
        .quickboxCardOutline(radius: 18)
    }

    private func analyticsMetric(_ title: String, value: String, icon: String) -> some View {
        let accent = metricAccent(title)
        return VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon).font(.caption2.weight(.semibold)).foregroundStyle(accent.opacity(0.95))
            Text(value).font(.title3.bold()).foregroundStyle(value == "—" ? QuickboxTheme.muted : .primary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(QuickboxTheme.panel)
            VStack {
                Spacer()
                RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.85)).frame(height: 3)
            }
            .padding(.horizontal, 12).padding(.bottom, 1)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .quickboxCardOutline(radius: 14)
    }

    private func analyticsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
                .foregroundStyle(cardAccent(title))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 15))
        .quickboxCardOutline(radius: 15)
    }

    private func analyticsList(title: String, icon: String, rows: [[String: Any]], nameKeys: [String], valueKeys: [String]) -> some View {
        analyticsCard(title: title, icon: icon) {
            if rows.isEmpty {
                Text("No data yet").font(.caption).foregroundStyle(QuickboxTheme.muted)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { index, row in
                        HStack(spacing: 8) {
                            Text("\(index + 1)").font(.caption2.bold()).foregroundStyle(rankAccent(index))
                                .frame(width: 20, height: 20)
                                .background(rankAccent(index).opacity(0.13), in: Circle())
                            Text(AnalyticsPayload.string(row, keys: nameKeys, fallback: "Unknown"))
                                .font(.caption).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(AnalyticsPayload.metric(row, keys: valueKeys))
                                .font(.caption2.monospacedDigit().weight(.medium))
                                .foregroundStyle(title == "Top users" ? QuickboxTheme.green : Color(red: 0.36, green: 0.70, blue: 1.0))
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func metricAccent(_ title: String) -> Color {
        switch title {
        case "WATCH TIME": QuickboxTheme.green
        case "SESSIONS": Color(red: 0.30, green: 0.66, blue: 1.0)
        case "DIRECT PLAY": Color(red: 0.18, green: 0.82, blue: 0.63)
        default: Color(red: 0.72, green: 0.48, blue: 1.0)
        }
    }

    private func cardAccent(_ title: String) -> Color {
        switch title {
        case "Top users": QuickboxTheme.green
        case "Top titles": Color(red: 0.36, green: 0.70, blue: 1.0)
        case "Recent plays", "Watch time trend": Color(red: 0.30, green: 0.66, blue: 1.0)
        default: QuickboxTheme.green
        }
    }

    private func rankAccent(_ index: Int) -> Color {
        switch index {
        case 0: Color(red: 1.0, green: 0.73, blue: 0.28)
        case 1: Color(red: 0.68, green: 0.77, blue: 0.90)
        case 2: Color(red: 0.88, green: 0.54, blue: 0.32)
        default: QuickboxTheme.green
        }
    }
}

fileprivate enum AnalyticsPayload {
    static func string(_ object: [String: Any], keys: [String], fallback: String) -> String {
        guard let value = lookup(object, keys: keys) else { return fallback }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return fallback
    }

    static func metric(_ object: [String: Any]?, keys: [String]) -> String {
        guard let object else { return "—" }
        let entry = lookupEntry(object, keys: keys) ?? (keys.contains(where: { ["sessioncount", "totalsessions", "sessions", "playcount", "totalplays"].contains(normalized($0)) })
            ? lookupSemanticEntry(object, matching: ["sessioncount", "totalsessions", "sessions", "playcount", "totalplays", "streamcount"])
            : nil)
        guard let (key, value) = entry else { return "—" }
        if let text = value as? String {
            if let numeric = Double(text) {
                let normalizedKey = normalized(key)
                if normalizedKey.contains("watchtime") || normalizedKey.contains("duration") { return formatWatchTime(numeric, key: key) }
                return numeric.formatted(.number.precision(.fractionLength(0...1)))
            }
            return text
        }
        if let number = value as? NSNumber {
            let normalizedKey = normalized(key)
            if normalizedKey.contains("watchtime") || normalizedKey.contains("duration") {
                return formatWatchTime(number.doubleValue)
            }
            return number.doubleValue.formatted(.number.precision(.fractionLength(0...1)))
        }
        return "—"
    }

    static func percent(_ object: [String: Any]?, keys: [String]) -> String {
        let value = metric(object, keys: keys)
        guard value != "—" else { return value }
        return value.contains("%") ? value : "\(value)%"
    }

    static func watchTime(_ object: [String: Any]?) -> String {
        let keys = ["totalWatchTime", "totalWatchTimeSecs", "watchTimeSecs", "watchTimeSeconds", "totalWatchTimeSeconds", "watchTime", "totalDuration", "watch_time", "total_watch_time", "total_watch_time_seconds", "watch_time_seconds", "watchTimeHours", "totalWatchTimeHours", "totalWatchHours", "watchHours", "watchTimeMinutes", "totalWatchTimeMinutes", "watchTimeMs", "totalWatchTimeMs", "watchDuration", "watchDurationSeconds", "totalWatchDuration", "totalWatchDurationSeconds", "watchDurationMs", "totalWatchDurationMs", "watchedSeconds", "totalWatchSeconds", "secondsWatched", "durationSeconds", "watchedMinutes"]
        guard let object, let (key, value) = lookupEntry(object, keys: keys) ?? lookupSemanticEntry(object, matching: ["watchtime", "watchduration", "watchedseconds", "watchedminutes", "watchtimems", "durationseconds"]) else { return "—" }
        if let text = value as? String {
            if let numeric = Double(text) { return formatWatchTime(numeric, key: key) }
            return text
        }
        guard let number = value as? NSNumber else { return "—" }
        return formatWatchTime(number.doubleValue, key: key)
    }

    private static func formatWatchTime(_ value: Double, key: String = "") -> String {
        let key = normalized(key)
        let seconds = key.contains("millisecond") || key.hasSuffix("ms") ? value / 1_000 : (key.contains("hours") ? value * 3_600 : (key.contains("minutes") ? value * 60 : value))
        let totalSeconds = max(0, seconds)
        let days = Int(totalSeconds) / 86_400
        let hours = (Int(totalSeconds) % 86_400) / 3_600
        let minutes = (Int(totalSeconds) % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    static func rows(_ object: [String: Any]?, keys: [String]) -> [[String: Any]] {
        guard let object else { return [] }
        if let direct = object.first(where: { entry in keys.contains(where: { $0.caseInsensitiveCompare(entry.key) == .orderedSame }) })?.value as? [[String: Any]] {
            return direct
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = firstRows(in: nested, keys: keys) { return found }
            if let array = value as? [Any], let found = firstRows(in: array, keys: keys) { return found }
        }
        return []
    }

    static func playbackRows(_ object: [String: Any]?) -> [[String: Any]] {
        let arrayRows = rows(object, keys: ["types", "streamTypes", "playbackMethods", "methods", "items", "rows", "data"])
        if !arrayRows.isEmpty { return arrayRows }
        guard let object else { return [] }
        let flattened = flatten(object)
        let aliases: [(String, [String])] = [
            ("Direct Play", ["directPlay", "directPlayCount", "directPlaySessions", "direct_play"]),
            ("Direct Stream", ["directStream", "directStreamCount", "directStreamSessions", "direct_stream"]),
            ("Transcode", ["transcode", "transcodeCount", "transcodeSessions", "transcoded"])
        ]
        let raw = aliases.compactMap { label, keys -> (String, Double)? in
            guard let value = lookup(flattened, keys: keys), let number = numericValue(value) else { return nil }
            return (label, number)
        }
        var values = raw
        if values.isEmpty {
            values = flattened.compactMap { key, value in
                let label = key.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
                let normalizedKey = normalized(key)
                guard normalizedKey.contains("play") || normalizedKey.contains("stream") || normalizedKey.contains("transcode"),
                      let number = numericValue(value) else { return nil }
                return (label.capitalized, number)
            }
        }
        let total = values.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return [] }
        return values.map { label, count in
            ["label": label, "percent": count / total * 100, "count": count] as [String: Any]
        }
    }

    static func timestamp(_ object: [String: Any], keys: [String]) -> String {
        guard let value = lookup(object, keys: keys) else { return "" }
        let date: Date?
        if let number = value as? NSNumber {
            let raw = number.doubleValue
            date = Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1_000 : raw)
        } else if let text = value as? String {
            if let raw = Double(text) {
                date = Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1_000 : raw)
            } else {
                date = parseDate(text)
            }
        } else {
            date = nil
        }
        guard let date else { return string(object, keys: keys, fallback: "") }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func chartValues(_ object: [String: Any]?) -> [Double] {
        rows(object, keys: ["series", "timeSeries", "points", "daily", "rows", "items", "data"]).compactMap {
            number($0, keys: ["watchTime", "watchTimeSeconds", "totalWatchTime", "duration", "seconds", "value", "total"])
        }
    }

    private static func number(_ object: [String: Any], keys: [String]) -> Double? {
        guard let value = lookup(object, keys: keys) else { return nil }
        return numericValue(value)
    }

    private static func numericValue(_ value: Any) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }

    private static func flatten(_ object: [String: Any]) -> [String: Any] {
        var result = object
        for value in object.values {
            if let nested = value as? [String: Any] {
                result.merge(flatten(nested)) { current, _ in current }
            }
        }
        return result
    }

    private static func parseDate(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func lookup(_ object: [String: Any], keys: [String]) -> Any? {
        lookupEntry(object, keys: keys)?.value
    }

    private static func lookupEntry(_ object: [String: Any], keys: [String]) -> (key: String, value: Any)? {
        for key in keys {
            if let match = object.first(where: { normalized($0.key) == normalized(key) }) {
                return (match.key, match.value)
            }
        }
        for key in keys {
            for value in object.values {
                if let nested = value as? [String: Any], let found = lookupEntry(nested, keys: [key]) { return found }
                if let array = value as? [Any], let found = lookupEntry(in: array, key: key) { return found }
            }
        }
        return nil
    }

    private static func lookupEntry(in values: [Any], key: String) -> (key: String, value: Any)? {
        for value in values {
            if let nested = value as? [String: Any], let found = lookupEntry(nested, keys: [key]) { return found }
            if let array = value as? [Any], let found = lookupEntry(in: array, key: key) { return found }
        }
        return nil
    }

    private static func lookupSemanticEntry(_ object: [String: Any], matching fragments: [String]) -> (key: String, value: Any)? {
        for (key, value) in object {
            let candidate = normalized(key)
            if fragments.contains(where: candidate.contains), numericValue(value) != nil { return (key, value) }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = lookupSemanticEntry(nested, matching: fragments) { return found }
            if let array = value as? [Any], let found = lookupSemanticEntry(in: array, matching: fragments) { return found }
        }
        return nil
    }

    private static func lookupSemanticEntry(in values: [Any], matching fragments: [String]) -> (key: String, value: Any)? {
        for value in values {
            if let nested = value as? [String: Any], let found = lookupSemanticEntry(nested, matching: fragments) { return found }
            if let array = value as? [Any], let found = lookupSemanticEntry(in: array, matching: fragments) { return found }
        }
        return nil
    }

    private static func normalized(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func firstRows(in object: [String: Any], keys: [String]) -> [[String: Any]]? {
        if let rows = object.first(where: { entry in keys.contains(where: { $0.caseInsensitiveCompare(entry.key) == .orderedSame }) })?.value as? [[String: Any]] {
            return rows
        }
        for value in object.values {
            if let nested = value as? [String: Any], let rows = firstRows(in: nested, keys: keys) { return rows }
            if let array = value as? [Any], let rows = firstRows(in: array, keys: keys) { return rows }
        }
        return nil
    }

    private static func firstRows(in values: [Any], keys: [String]) -> [[String: Any]]? {
        if let rows = values as? [[String: Any]], !rows.isEmpty { return rows }
        for value in values {
            if let nested = value as? [String: Any], let rows = firstRows(in: nested, keys: keys) { return rows }
            if let array = value as? [Any], let rows = firstRows(in: array, keys: keys) { return rows }
        }
        return nil
    }
}

    @ViewBuilder
    private func recentArrivalsSection(_ title: String, icon: String, items: [RecentArrivalGroup], emptyText: String, isExpanded: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon).foregroundStyle(QuickboxTheme.green).frame(width: 20)
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Text("\(items.count)").font(.caption.weight(.semibold))
                        .foregroundStyle(QuickboxTheme.muted).padding(.horizontal, 9).padding(.vertical, 5)
                        .background(QuickboxTheme.background, in: Capsule())
                    Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isExpanded.wrappedValue ? "Hide" : "Show") \(title.lowercased())")

            if isExpanded.wrappedValue {
                if items.isEmpty {
                    if model.isRefreshingStreaming && !model.hasLoadedStreaming {
                        ProgressView("Loading…").font(.caption).tint(QuickboxTheme.green)
                    } else if model.hasLoadedStreaming {
                        Label(emptyText, systemImage: icon)
                            .font(.caption).foregroundStyle(QuickboxTheme.muted)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(items) { group in
                                LatestArrivalCard(item: group.primary, serverTypes: group.serverTypes, isDemo: model.isDemoMode) {
                                    selectedArrival = group.primary
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(13)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16))
        .quickboxCardOutline(radius: 16)
    }
}

private struct StreamingSessionCard: View {
    let session: QuickboxStreamingSession
    var isDemo = false
    var onMediaSelect: () -> Void
    @State private var isExpanded = false

    private var deviceLabel: String? {
        session.deviceName ?? session.client?.components(separatedBy: " · ").first
    }

    private var connectionLabel: String? {
        if session.isPrivateIP { return "LAN" }
        if let location = session.location, !location.isEmpty { return location }
        return session.ipAddress == nil ? nil : "Remote"
    }

    private var connectionSymbol: String {
        session.isPrivateIP ? "network" : "globe"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onMediaSelect) {
                    Group {
                        if isDemo {
                            DemoPoster(title: session.title, subtitle: "Now playing · Sample", icon: "play.fill")
                        } else if let url = session.thumbnailURL {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Image(systemName: session.isPaused ? "pause.fill" : "play.fill")
                                        .font(.headline).foregroundStyle(QuickboxTheme.green)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(QuickboxTheme.background)
                                }
                            }
                        } else {
                            Image(systemName: session.isPaused ? "pause.fill" : "play.fill")
                                .font(.headline).foregroundStyle(QuickboxTheme.green)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 10)).quickboxCardOutline(radius: 10)
                        }
                    }
                    .frame(width: 54, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show media information for \(session.title)")

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(session.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            HStack(spacing: 5) {
                                if let user = session.user {
                                    Text(user)
                                }
                                if let deviceLabel {
                                    Label(deviceLabel, systemImage: session.deviceSymbol)
                                }
                                if let playMethod = session.playMethod {
                                    Text(playMethod)
                                }
                            }
                            .font(.caption).foregroundStyle(QuickboxTheme.muted).lineLimit(2).multilineTextAlignment(.leading)
                            if let connectionLabel {
                                Label(connectionLabel, systemImage: connectionSymbol)
                                    .font(.caption2).foregroundStyle(QuickboxTheme.green).lineLimit(2).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 8) {
                            StreamingServerLogo(serverType: session.serverType, size: 20, badge: true)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(session.title), \(session.isPaused ? "paused" : "playing"). Show stream details")
            }

            if isExpanded {
                Divider().overlay(QuickboxTheme.muted.opacity(0.2))
                VStack(alignment: .leading, spacing: 12) {
                    detailSection("MEDIA", icon: "film", rows: [
                        ("Type", session.mediaType),
                        ("Year", session.year)
                    ])
                    detailSection("PLAYBACK", icon: "play.rectangle", rows: [
                        ("Status", session.isPaused ? "Paused" : (session.isPlaying ? "Playing" : "Active")),
                        ("Position", session.positionText),
                        ("Duration", session.durationText),
                        ("Remaining", session.remainingText),
                        ("Progress", session.progressText)
                    ])
                    if let progress = session.progressFraction {
                        ProgressView(value: progress).tint(QuickboxTheme.green)
                    }
                    detailSection("DEVICE", icon: "desktopcomputer", rows: [
                        ("Client", session.client),
                        ("Device", session.deviceName),
                        ("Connection", connectionLabel),
                        ("IP address", session.ipAddress),
                        ("Location", session.location),
                        ("ISP", session.isp)
                    ])
                    detailSection("STREAM", icon: "waveform", rows: [
                        ("Bitrate", session.bitrateText),
                        ("Video", session.videoText),
                        ("Audio", session.audioText),
                        ("Method", session.playMethod),
                        ("Transcoding", session.isTranscoding.map { $0 ? "Yes" : "No" })
                    ])
                }
                .padding(.top, 2)
            }
        }
        .padding(13)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 15)).quickboxCardOutline(radius: 15)
    }

    @ViewBuilder
    private func detailSection(_ title: String, icon: String, rows: [(String, String?)]) -> some View {
        let visibleRows = rows.compactMap { row in row.1.map { (row.0, $0) } }
        if !visibleRows.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Label(title, systemImage: icon).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(QuickboxTheme.muted)
                ForEach(Array(visibleRows.enumerated()), id: \.offset) { element in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(element.element.0).font(.caption).foregroundStyle(QuickboxTheme.muted)
                        Spacer(minLength: 8)
                        Text(element.element.1).font(.caption.weight(.medium)).multilineTextAlignment(.trailing)
                    }
                }
            }
        }
    }
}

private struct RecentArrivalGroup: Identifiable {
    let items: [QuickboxLatestArrival]

    var id: String { primary.id }
    var primary: QuickboxLatestArrival { items[0] }

    var serverTypes: [String] {
        var seen = Set<String>()
        return items.compactMap { item in
            let key = item.serverType.lowercased()
            return seen.insert(key).inserted ? item.serverType : nil
        }
    }

    static func matches(_ lhs: QuickboxLatestArrival, _ rhs: QuickboxLatestArrival) -> Bool {
        guard normalized(lhs.title) == normalized(rhs.title), contentKind(lhs) == contentKind(rhs) else { return false }
        if let leftYear = lhs.year, let rightYear = rhs.year, leftYear != rightYear { return false }
        if let leftSubtitle = lhs.detailSubtitle, let rightSubtitle = rhs.detailSubtitle,
           normalized(leftSubtitle) != normalized(rightSubtitle) { return false }
        if let leftEpisode = lhs.episodeTitle, let rightEpisode = rhs.episodeTitle,
           normalized(leftEpisode) != normalized(rightEpisode) { return false }
        return true
    }

    private static func contentKind(_ item: QuickboxLatestArrival) -> String {
        if item.isMovie { return "movie" }
        let type = item.type.lowercased()
        if type.contains("season") { return "season" }
        if type.contains("episode") { return "episode" }
        return "series"
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

private struct LatestArrivalCard: View {
    let item: QuickboxLatestArrival
    let serverTypes: [String]
    var isDemo = false
    var onSelect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onSelect) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(QuickboxTheme.panel)
                    if isDemo {
                        DemoPoster(title: item.title, subtitle: "\(item.type) · \(item.year.map(String.init) ?? "New")", icon: item.type.lowercased().contains("episode") ? "tv" : "film")
                            .frame(width: 138, height: 190)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else if let url = item.thumbnailURL {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else if phase.error != nil {
                                Image(systemName: "film").font(.largeTitle).foregroundStyle(QuickboxTheme.muted)
                            } else {
                                ProgressView().tint(QuickboxTheme.green)
                            }
                        }
                        .frame(width: 138, height: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Image(systemName: "film").font(.largeTitle).foregroundStyle(QuickboxTheme.muted)
                    }
                }
                .frame(width: 138, height: 190)
                .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show details for \(item.displayTitle)")
            Text(item.displayTitle).font(.caption.weight(.semibold)).lineLimit(2).frame(height: 32, alignment: .topLeading)
            HStack(spacing: 5) {
                Text(item.displayType)
                Text("·")
                HStack(spacing: 3) {
                    ForEach(Array(serverTypes.enumerated()), id: \.offset) { entry in
                        StreamingServerLogo(serverType: entry.element, size: 14)
                    }
                }
                if let year = item.year { Text("· \(year)") }
            }
            .font(.system(size: 9, weight: .medium)).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
        }
        .padding(9)
        .frame(width: 156, alignment: .leading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 17)).quickboxCardOutline(radius: 17)
    }
}

private struct LatestArrivalDetailSheet: View {
    let item: QuickboxLatestArrival
    @State private var externalTVMetadata: TVMazeTVMetadata?
    @State private var isLoadingExternalMetadata = false
    @State private var isServerArtworkUnavailable = false

    private var posterURL: URL? {
        item.thumbnailURL ?? externalTVMetadata?.episodeImageURL ?? externalTVMetadata?.posterURL
    }
    private var backdropURL: URL? {
        item.backdropURL ?? externalTVMetadata?.backgroundURL ?? externalTVMetadata?.posterURL ?? item.thumbnailURL
    }

    private var displayedSummary: String? {
        if item.isNowPlaying {
            return externalTVMetadata?.episodeSummary ?? externalTVMetadata?.showSummary ?? item.summary
        }
        return item.summary
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                QuickboxLogoBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        if let backdropURL {
                            AsyncImage(url: backdropURL) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill().blur(radius: 1)
                                } else {
                                    LinearGradient(colors: [QuickboxTheme.green.opacity(0.42), QuickboxTheme.panel, QuickboxTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        .onAppear {
                                            if case .failure = phase { isServerArtworkUnavailable = true }
                                        }
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 280).clipped()
                        } else {
                            LinearGradient(colors: [QuickboxTheme.green.opacity(0.42), QuickboxTheme.panel, QuickboxTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .frame(height: 280)
                        }
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.38), location: 0),
                                .init(color: .black.opacity(0.28), location: 0.46),
                                .init(color: QuickboxTheme.background.opacity(0.78), location: 0.78),
                                .init(color: QuickboxTheme.background, location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        HStack(alignment: .bottom, spacing: 15) {
                            poster.frame(width: min(112, max(78, geometry.size.width * 0.32)), height: 158)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.14), lineWidth: 1))
                                .shadow(color: .black.opacity(0.32), radius: 14, y: 7)
                            VStack(alignment: .leading, spacing: 7) {
                                Text(item.displayType.uppercased())
                                    .font(.caption.bold()).tracking(1).foregroundStyle(QuickboxTheme.background)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(QuickboxTheme.green, in: Capsule())
                                Text(item.detailDisplayTitle).font(.title2.bold()).foregroundStyle(.white)
                                    .lineLimit(2).minimumScaleFactor(0.78).fixedSize(horizontal: false, vertical: true)
                                if item.isNowPlaying, let episodeTitle = item.episodeTitle, !episodeTitle.isEmpty {
                                    Text(episodeTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                }
                                if let year = item.year {
                                    Text(String(year)).font(.caption).foregroundStyle(.white.opacity(0.82))
                                }
                                if let subtitle = item.detailSubtitle {
                                    Text(subtitle).font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.86))
                                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                }
                                HStack(spacing: 12) {
                                    if let runtime = item.runtimeText { Label(runtime, systemImage: "clock") }
                                    if let seasons = item.seasonCount, !item.isMovie {
                                        Label("\(seasons) \(seasons == 1 ? "season" : "seasons")", systemImage: "tv")
                                    }
                                }
                                .font(.caption).foregroundStyle(.white.opacity(0.86)).lineLimit(1).minimumScaleFactor(0.8)
                                StreamingServerLogo(serverType: item.serverType, size: 21, badge: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(20)
                    }
                    .frame(height: 280)

                    VStack(alignment: .leading, spacing: 18) {
                        if let summary = displayedSummary, !summary.isEmpty {
                            Text(summary).font(.body).foregroundStyle(.white.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if isLoadingExternalMetadata {
                            ProgressView("Loading show details…").tint(QuickboxTheme.green)
                                .font(.body).foregroundStyle(.white.opacity(0.88))
                        } else {
                            Text("Show information isn’t available from the server or TVmaze.")
                                .font(.body).foregroundStyle(.white.opacity(0.78))
                        }
                        if let sourceURL = externalTVMetadata?.sourceURL {
                            Link("Artwork and show details via TVmaze", destination: sourceURL)
                                .font(.caption.weight(.medium)).foregroundStyle(QuickboxTheme.green)
                        }
                        if let episodes = item.episodeCount, !item.isMovie {
                            Label("\(episodes.formatted()) episodes", systemImage: "rectangle.stack")
                                .font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                        if let addedAt = item.addedAt {
                            Label("Added \(addedAt.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar")
                                .font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                    .frame(width: geometry.size.width, alignment: .leading)
                }
            }
        }
        .task(id: item.id) { await loadExternalTVMetadata() }
        .onChange(of: isServerArtworkUnavailable) { _, unavailable in
            if unavailable { Task { await loadExternalTVMetadata() } }
        }
    }

    @MainActor private func loadExternalTVMetadata() async {
        guard !item.isMovie,
              (item.thumbnailURL == nil || item.backdropURL == nil || isServerArtworkUnavailable || (item.isNowPlaying && item.summary == nil)),
              !isLoadingExternalMetadata,
              item.tvdbID?.isEmpty == false || !item.title.isEmpty else { return }
        isLoadingExternalMetadata = true
        defer { isLoadingExternalMetadata = false }
        do {
            let show: TVMazeShowResponse
            if let tvdbID = item.tvdbID, !tvdbID.isEmpty {
                var lookup = URLComponents(string: "https://api.tvmaze.com/lookup/shows")!
                lookup.queryItems = [URLQueryItem(name: "thetvdb", value: tvdbID)]
                if let lookupURL = lookup.url, let match: TVMazeShowResponse = try? await fetchTVMaze(lookupURL) {
                    show = match
                } else if let match = try await searchTVMazeShow() {
                    show = match
                } else {
                    externalTVMetadata = nil
                    return
                }
            } else if let match = try await searchTVMazeShow() {
                show = match
            } else {
                externalTVMetadata = nil
                return
            }
            var episodeSummary: String?
            var episodeImageURL: URL?
            if item.isNowPlaying, let season = item.seasonNumber, let episode = item.episodeNumber {
                var episodeURL = URLComponents(string: "https://api.tvmaze.com/shows/\(show.id)/episodebynumber")!
                episodeURL.queryItems = [
                    URLQueryItem(name: "season", value: String(season)),
                    URLQueryItem(name: "number", value: String(episode))
                ]
                if let url = episodeURL.url, let remoteEpisode: TVMazeEpisodeResponse = try? await fetchTVMaze(url) {
                    episodeSummary = remoteEpisode.plainSummary
                    episodeImageURL = remoteEpisode.image?.original ?? remoteEpisode.image?.medium
                }
            }
            let imagesURL = URL(string: "https://api.tvmaze.com/shows/\(show.id)/images")!
            let images: [TVMazeShowImage] = (try? await fetchTVMaze(imagesURL)) ?? []
            let poster = images.first(where: { $0.type == "poster" && $0.main == true })
                ?? images.first(where: { $0.type == "poster" })
            let background = images.first(where: { $0.type == "background" && $0.main == true })
                ?? images.first(where: { $0.type == "background" })
            externalTVMetadata = TVMazeTVMetadata(
                showSummary: show.plainSummary,
                episodeSummary: episodeSummary,
                sourceURL: show.url,
                episodeImageURL: episodeImageURL,
                posterURL: poster?.originalURL ?? show.image?.original ?? show.image?.medium,
                backgroundURL: background?.originalURL
            )
        } catch {
            externalTVMetadata = nil
        }
    }

    private func searchTVMazeShow() async throws -> TVMazeShowResponse? {
        var search = URLComponents(string: "https://api.tvmaze.com/search/shows")!
        search.queryItems = [URLQueryItem(name: "q", value: item.title)]
        guard let searchURL = search.url else { return nil }
        let results: [TVMazeShowSearchResult] = try await fetchTVMaze(searchURL)
        let normalizedTitle = item.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .filter { $0.isLetter || $0.isNumber }
        return results
            .map(\.show)
            .first { show in
                let candidateTitle = (show.name ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                    .filter { $0.isLetter || $0.isNumber }
                guard candidateTitle == normalizedTitle else { return false }
                guard let year = item.year else { return true }
                return show.premiered?.hasPrefix(String(year)) == true
            }
    }

    private func fetchTVMaze<T: Decodable>(_ url: URL) async throws -> T {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    @ViewBuilder private var poster: some View {
        if let url = posterURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else {
                    PosterPlaceholder(item: item)
                        .onAppear {
                            if case .failure = phase { isServerArtworkUnavailable = true }
                        }
                }
            }
        } else {
            PosterPlaceholder(item: item)
        }
    }
}

private struct StreamingServerLogo: View {
    let serverType: String
    var size: CGFloat = 18
    var badge = false

    private var assetName: String? {
        switch serverType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "plex": "AppLogo_plex"
        case "emby": "AppLogo_emby"
        case "jellyfin": "AppLogo_jellyfin"
        default: nil
        }
    }

    var body: some View {
        Group {
            if let assetName {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
            } else {
                Text(serverType.uppercased())
                    .font(.system(size: max(8, size * 0.48), weight: .bold))
                    .foregroundStyle(QuickboxTheme.muted)
                    .lineLimit(1)
            }
        }
        .padding(badge ? 3 : 0)
        .background(badge ? QuickboxTheme.background : .clear, in: Capsule())
        .accessibilityLabel("\(serverType) server")
    }
}

private struct TVMazeTVMetadata {
    let showSummary: String?
    let episodeSummary: String?
    let sourceURL: URL?
    let episodeImageURL: URL?
    let posterURL: URL?
    let backgroundURL: URL?
}

private struct TVMazeShowImage: Decodable {
    struct Resolution: Decodable {
        let url: URL?
    }

    let type: String?
    let main: Bool?
    let resolutions: [String: Resolution]?

    var originalURL: URL? { resolutions?["original"]?.url ?? resolutions?["medium"]?.url }
}

private struct TVMazeShowSearchResult: Decodable {
    let show: TVMazeShowResponse
}

private struct TVMazeShowResponse: Decodable {
    let id: Int
    let summary: String?
    let url: URL?
    let image: ImagePair?
    let name: String?
    let premiered: String?

    struct ImagePair: Decodable {
        let original: URL?
        let medium: URL?
    }

    var plainSummary: String? { Self.plainText(summary) }

    private static func plainText(_ html: String?) -> String? {
        guard let html, !html.isEmpty else { return nil }
        let withoutTags = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let decoded = withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        let normalized = decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return normalized.isEmpty ? nil : normalized
    }
}

private struct TVMazeEpisodeResponse: Decodable {
    let summary: String?
    let image: TVMazeShowResponse.ImagePair?
    var plainSummary: String? {
        guard let summary, !summary.isEmpty else { return nil }
        let withoutTags = summary.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let normalized = withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return normalized.isEmpty ? nil : normalized
    }
}

private struct PosterPlaceholder: View {
    let item: QuickboxLatestArrival

    var body: some View {
        ZStack {
            LinearGradient(colors: [QuickboxTheme.green.opacity(0.5), QuickboxTheme.panel, QuickboxTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: item.isMovie ? "film" : "tv").font(.largeTitle).foregroundStyle(.white.opacity(0.82))
        }
    }
}

private struct DemoPoster: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [QuickboxTheme.green.opacity(0.52), Color(red: 0.16, green: 0.22, blue: 0.38), QuickboxTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.08)).frame(width: 150, height: 150).offset(x: 55, y: -72)
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                Spacer(minLength: 0)
                Text(subtitle.uppercased()).font(.system(size: 8, weight: .bold)).tracking(1.0).foregroundStyle(.white.opacity(0.72))
                Text(title).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(4).minimumScaleFactor(0.75).foregroundStyle(.white)
            }
            .padding(12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample artwork for \(title)")
    }
}

private enum DashboardPage: String, CaseIterable, Identifiable {
    case apps, system, network, streaming, settings
    var id: String { rawValue }
    var title: String { switch self { case .apps: "Applications"; case .system: "System"; case .network: "Network"; case .streaming: "Streaming"; case .settings: "Settings" } }
    var icon: String { switch self { case .apps: "square.grid.2x2"; case .system: "server.rack"; case .network: "network"; case .streaming: "play.rectangle"; case .settings: "gearshape" } }
}

private struct SystemOverviewPage: View {
    @ObservedObject var model: QuickboxModel
    let foldRegion: CGRect?
    let containerWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var expandedWideDetails: Set<String> = []
    private var columns: [GridItem] {
        let count = horizontalSizeClass == .regular ? 4 : 2
        let foldSpacing = foldRegion.map { max(12, $0.width) } ?? 12
        return (0..<count).map { index in
            let gapAfterColumn = foldRegion != nil && index == (count / 2 - 1) ? foldSpacing : 12
            return GridItem(.flexible(), spacing: index == count - 1 ? nil : gapAfterColumn)
        }
    }

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                FoldAlignedPageContent(foldRegion: foldRegion, availableWidth: containerWidth) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Image(systemName: "server.rack")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(QuickboxTheme.green.gradient)
                                    .accessibilityHidden(true)
                                Text("System Information")
                            }
                            .font(.title3.bold())
                            TelemetryFreshness(updatedAt: model.telemetryUpdatedAt)
                        }
                        Spacer()
                        Button { Task { await model.refreshSystem() } } label: {
                            Image(systemName: "arrow.clockwise").foregroundStyle(QuickboxTheme.green).padding(10)
                                #if os(iOS)
                                .background(QuickboxTheme.panel, in: Circle())
                                #endif
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isDemoMode)
                        .accessibilityLabel("Refresh system information")
                    }

                    if !model.hasReadAPIKey {
                        ContentUnavailableView("Read API key needed", systemImage: "key.fill", description: Text("Add your QuickBox read API key in Settings to view system data."))
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            SystemResourceGauge(title: "CPU usage", percent: cpuUsagePercent, subtitle: "Live utilization", icon: "cpu.fill", trend: model.cpuTrend)
                            SystemResourceGauge(title: "RAM usage", percent: metricPercent(kind: .memory, telemetry: model.telemetryData), subtitle: memoryCaption, icon: "memorychip.fill", trend: model.memoryTrend, tint: .cyan)
                            SystemResourceGauge(title: "Swap used", percent: metricPercent(kind: .swap, telemetry: model.telemetryData), subtitle: swapCaption, icon: "arrow.left.arrow.right", tint: .orange, meter: metricPercent(kind: .swap, telemetry: model.telemetryData))
                            if let rootDisk = rootDisk(from: model.systemStatus) {
                                SystemResourceGauge(title: "Root disk", percent: diskPercent(rootDisk), subtitle: diskCaption(rootDisk), icon: "internaldrive.fill", meter: diskPercent(rootDisk))
                            }
                        }

                        SystemInfoTile(title: "UPTIME", value: uptimeText, icon: "clock.arrow.circlepath")
                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: foldRegion.map { max(12, $0.width) } ?? 12),
                            GridItem(.flexible())
                        ], alignment: .leading, spacing: 12) {
                            SystemInfoTile(title: "QUICKBOX PRO", value: quickboxVersionText, icon: "shippingbox.fill", brandAsset: "QuickBoxProMark", brandImageSize: 28)
                            SystemInfoTile(title: "DASHBOARD", value: dashboardVersionText, icon: "rectangle.stack.fill", brandAsset: "QADDashboardMark", brandImageSize: 28)
                        }

                        updateCard
                        if let error = model.systemError ?? model.telemetryError {
                            Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange).padding(13).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                        } else if cpuUsagePercent == nil || metricPercent(kind: .memory, telemetry: model.telemetryData) == nil {
                            Label(model.telemetryEventNames.isEmpty ? "No telemetry events received yet" : "Telemetry events: \(model.telemetryEventNames.joined(separator: ", "))", systemImage: "waveform.path.ecg").font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("System details").font(.headline)
                            detailRow("Processor", value: stringValue(in: [model.systemStatus, model.systemInventory], keys: ["model", "cpuModel", "processorModel"]) ?? "Not reported")
                            detailRow("Total RAM", value: memoryTotalText)
                            detailRow("Linux distribution", value: stringValue(in: [model.systemStatus, model.systemInventory], keys: ["distro", "distribution", "osName", "prettyName"]) ?? "Not reported")
                            detailRow("Kernel", value: stringValue(in: [model.systemStatus, model.systemInventory], keys: ["kernel", "kernelVersion", "release"]) ?? "Not reported")
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)

                        if horizontalSizeClass == .regular {
                            wideSystemDetails
                        }
                    }
                }
                .padding(18)
                .padding(.bottom, QuickboxTheme.bottomTabScrollPadding)
                .frame(maxWidth: horizontalSizeClass == .regular ? 1280 : 760)
                }
                .frame(maxWidth: .infinity)
            }.refreshable { await model.refreshSystem() }
        }
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if model.systemStatus == nil || model.systemInventory == nil || model.systemMeta == nil {
                await model.refreshSystem()
            }
            if !Task.isCancelled { model.showTelemetry(on: .system) }
        }
        .onDisappear { model.hideTelemetry(on: .system) }
    }

    @ViewBuilder
    private var wideSystemDetails: some View {
        let centerSpacing = foldRegion.map { max(12, $0.width) } ?? 12
        LazyVGrid(columns: [GridItem(.flexible(), spacing: centerSpacing), GridItem(.flexible())], spacing: 12) {
            systemDetailCard(id: "processor", title: "Processor", icon: "cpu.fill", summary: detailSummary(processorRows, labels: ["Cores", "Load averages", "Model"]), rows: processorRows)
            systemDetailCard(id: "memory", title: "Memory and swap", icon: "memorychip.fill", summary: detailSummary(memoryRows, labels: ["Installed", "In use", "Swap used"]), rows: memoryRows)
            systemDetailCard(id: "storage", title: "Root storage and network", icon: "internaldrive.fill", summary: detailSummary(storageNetworkRows, labels: ["Used", "Capacity", "Interface"]), rows: storageNetworkRows)
            systemDetailCard(id: "host", title: "Host and services", icon: "server.rack", summary: detailSummary(hostRows, labels: ["Hostname", "Operating system", "Kernel"]), rows: hostRows)
            systemDetailCard(id: "health", title: "Hardware health", icon: "heart.text.square.fill", summary: detailSummary(hardwareHealthRows, labels: ["Overall health", "CPU temperature", "Thermal throttle events"]), rows: hardwareHealthRows)
        }
    }

    private var processorRows: [(String, String)] {
        let hardwareCPU = nestedObject(model.telemetryData?["hardware"], path: ["cpu"])
        let cores = hardwareCPU?["cores"] as? [String: Any]
        let temps = hardwareCPU?["temps"] as? [String: Any]
        let cpu = model.telemetryData?["cpu"] as? [String: Any]
        let breakdown = cpu?["breakdown"] as? [String: Any]
        var rows: [(String, String)] = []
        appendRow("Model", value: hardwareCPU?["model"] as? String ?? stringValue(in: [model.systemStatus, model.systemInventory], keys: ["model", "cpuModel", "processorModel"]), to: &rows)
        let online = displayScalar(cores?["online"])
        let present = displayScalar(cores?["present"])
        appendRow("Cores", value: nonEmptyText([online.map { "\($0) online" }, present.map { "\($0) present" }].compactMap { $0 }.joined(separator: " / ")), to: &rows)
        let loads = ["load1", "load5", "load15"].compactMap { key -> String? in
            guard let value = numberValue(in: [cpu], keys: [key]) else { return nil }
            return String(format: "%.2f", value)
        }
        appendRow("Load averages", value: loads.isEmpty ? nil : loads.joined(separator: " · "), to: &rows)
        if let frequency = numberValue(in: [cpu], keys: ["freqMhz"]) {
            appendRow("Current frequency", value: frequency >= 1_000 ? String(format: "%.2f GHz", frequency / 1_000) : String(format: "%.0f MHz", frequency), to: &rows)
        }
        if let temperature = numberValue(in: [temps, cpu], keys: ["packageC", "tempCelsius"]) {
            appendRow("CPU temperature", value: String(format: "%.0f °C", temperature), to: &rows)
        }
        if let wait = numberValue(in: [breakdown], keys: ["iowait"]) {
            appendRow("I/O wait", value: String(format: "%.1f%%", wait), to: &rows)
        }
        let fans = (hardwareCPU?["fans"] as? [[String: Any]])?.compactMap { fan -> String? in
            guard let rpm = displayScalar(fan["rpm"]) else { return nil }
            return "\(fan["label"] as? String ?? "Fan") \(rpm) RPM"
        }
        appendRow("Cooling", value: fans?.joined(separator: " · "), to: &rows)
        return rows
    }

    private var memoryRows: [(String, String)] {
        let memory = model.telemetryData?["memory"] as? [String: Any]
        let hardwareMemory = nestedObject(model.telemetryData?["hardware"], path: ["memory"])
        let dimms = hardwareMemory?["dimms"] as? [String: Any]
        var rows: [(String, String)] = []
        appendRow("Installed", value: memoryTotalText == "Not reported" ? nil : memoryTotalText, to: &rows)
        appendRow("In use", value: byteText(memory?["usedBytes"]) ?? metricPercent(kind: .memory, telemetry: model.telemetryData).map { String(format: "%.1f%%", $0) }, to: &rows)
        appendRow("Available", value: byteText(memory?["availableBytes"]), to: &rows)
        appendRow("Cached", value: byteText(memory?["cachedBytes"]), to: &rows)
        appendRow("Free", value: byteText(memory?["freeBytes"]), to: &rows)
        if let populated = displayScalar(dimms?["populated"]), let slots = displayScalar(dimms?["slots"]) {
            let installed = displayScalar(dimms?["installedGb"]).map { " · \($0) GB" } ?? ""
            appendRow("Memory modules", value: "\(populated) of \(slots) slots\(installed)", to: &rows)
        }
        appendRow("Swap used", value: byteText(memory?["swapUsedBytes"]), to: &rows)
        appendRow("Swap available", value: byteText(memory?["swapFreeBytes"]), to: &rows)
        appendRow("Swap total", value: byteText(memory?["swapTotalBytes"]), to: &rows)
        return rows
    }

    private var hardwareHealthRows: [(String, String)] {
        let hardware = model.telemetryData?["hardware"] as? [String: Any]
        let health = hardware?["health"] as? [String: Any]
        let cpu = hardware?["cpu"] as? [String: Any]
        let temps = cpu?["temps"] as? [String: Any]
        let throttle = cpu?["throttle"] as? [String: Any]
        let vulnerabilities = cpu?["vulnerabilities"] as? [String: Any]
        let faults = cpu?["faults"] as? [String: Any]
        let platform = hardware?["platform"] as? [String: Any]
        let board = platform?["board"] as? [String: Any]
        let bios = platform?["bios"] as? [String: Any]
        let memory = hardware?["memory"] as? [String: Any]
        let ecc = memory?["ecc"] as? [String: Any]
        var rows: [(String, String)] = []
        appendRow("Overall health", value: stringValue(in: [health], keys: ["status"]), to: &rows)
        if let findings = health?["findings"] as? [Any] {
            appendRow("Health findings", value: "\(findings.count)", to: &rows)
        }
        appendRow("CPU temperature", value: numberValue(in: [temps], keys: ["packageC"]).map { String(format: "%.0f °C", $0) }, to: &rows)
        if let coreEvents = displayScalar(throttle?["coreEvents"]), let packageEvents = displayScalar(throttle?["packageEvents"]) {
            appendRow("Thermal throttle events", value: "\(coreEvents) core · \(packageEvents) package", to: &rows)
        }
        if let mitigated = displayScalar(vulnerabilities?["mitigated"]), let total = displayScalar(vulnerabilities?["total"]) {
            appendRow("CPU vulnerabilities", value: "\(mitigated) of \(total) mitigated", to: &rows)
        }
        if let dumps = displayScalar(faults?["totalDumps"]) {
            appendRow("Kernel fault records", value: dumps, to: &rows)
        }
        appendRow("ECC memory", value: stringValue(in: [ecc], keys: ["firmwareType"]), to: &rows)
        appendRow("Motherboard", value: stringValue(in: [board], keys: ["name", "model"]), to: &rows)
        let biosName = stringValue(in: [bios], keys: ["vendor"])
        let biosVersion = stringValue(in: [bios], keys: ["version"])
        appendRow("BIOS", value: nonEmptyText([biosName, biosVersion].compactMap { $0 }.joined(separator: " ")), to: &rows)
        return rows
    }

    private var storageNetworkRows: [(String, String)] {
        let disk = rootDisk(from: model.systemStatus)
        let network = model.systemStatus?["network"] as? [String: Any] ?? model.networkStatus
        let sample = model.telemetryData?["network"] as? [String: Any] ?? model.networkStatus
        var rows: [(String, String)] = []
        appendRow("Filesystem", value: disk.map { stringValue(in: [$0], keys: ["fs_type", "filesystem", "type"]) ?? "Root (/)" }, to: &rows)
        appendRow("Device", value: disk.flatMap { stringValue(in: [$0], keys: ["device", "source"]) }, to: &rows)
        appendRow("Used", value: disk.flatMap { stringValue(in: [$0], keys: ["used"]) }, to: &rows)
        appendRow("Free", value: disk.flatMap { stringValue(in: [$0], keys: ["available", "free"]) }, to: &rows)
        appendRow("Capacity", value: disk.flatMap { stringValue(in: [$0], keys: ["total", "size"]) }, to: &rows)
        appendRow("Interface", value: stringValue(in: [network, sample], keys: ["interface", "iface", "name"]), to: &rows)
        appendRow("IPv4", value: stringValue(in: [network], keys: ["ipv4", "ipv4Address", "ipAddress"]), to: &rows)
        appendRow("IPv6", value: stringValue(in: [network], keys: ["ipv6", "ipv6Address", "ipV6Address"]), to: &rows)
        appendRow("Link speed", value: stringValue(in: [network], keys: ["linkSpeed", "link_speed", "speed"]), to: &rows)
        if let rx = numberValue(in: [sample], keys: ["rxBps", "receiveBps"]) {
            appendRow("Download now", value: throughputText(rx), to: &rows)
        }
        if let tx = numberValue(in: [sample], keys: ["txBps", "transmitBps"]) {
            appendRow("Upload now", value: throughputText(tx), to: &rows)
        }
        return rows
    }

    private var hostRows: [(String, String)] {
        let os = model.systemInventory?["os"] as? [String: Any]
        let hardware = model.telemetryData?["hardware"] as? [String: Any]
        let platform = hardware?["platform"] as? [String: Any]
        let inventory = model.systemInventory ?? [:]
        var rows: [(String, String)] = []
        appendRow("Hostname", value: stringValue(in: [model.systemStatus, inventory], keys: ["hostname", "hostName"]), to: &rows)
        let osName = stringValue(in: [os, inventory], keys: ["name", "prettyName", "distribution", "distro", "osName"])
        let osVersion = stringValue(in: [os], keys: ["version"])
        appendRow("Operating system", value: nonEmptyText([osName, osVersion].compactMap { $0 }.joined(separator: " ")), to: &rows)
        appendRow("Kernel", value: stringValue(in: [model.systemInventory, model.systemStatus], keys: ["kernel", "kernelVersion", "release"]), to: &rows)
        appendRow("Architecture", value: stringValue(in: [model.systemInventory, model.systemStatus], keys: ["architecture", "arch"]), to: &rows)
        appendRow("Platform", value: stringValue(in: [platform], keys: ["virtualization", "chassisType"]), to: &rows)
        appendRow("System vendor", value: stringValue(in: [platform], keys: ["sysVendor", "vendor"]), to: &rows)
        appendRow("QuickBox Pro", value: quickboxVersionText == "Unknown" ? nil : quickboxVersionText, to: &rows)
        appendRow("Dashboard", value: dashboardVersionText == "Not reported" ? nil : dashboardVersionText, to: &rows)
        appendServiceVersion("SQLite", object: inventory["sqlite3"], keys: ["version"], to: &rows)
        appendServiceVersion("Nginx", object: inventory["nginx"], keys: ["version"], to: &rows)
        appendServiceVersion("Docker", object: inventory["docker"], keys: ["version"], to: &rows)
        appendServiceVersion("Database", object: inventory["database"], keys: ["selected", "mariadbVersion"], to: &rows)
        return rows
    }

    private func systemDetailCard(id: String, title: String, icon: String, summary: String, rows: [(String, String)]) -> some View {
        let isExpanded = expandedWideDetails.contains(id)
        let iconTint: Color = {
            switch id {
            case "processor": return QuickboxTheme.green
            case "memory": return .cyan
            case "storage": return .orange
            case "host": return .blue
            default: return .pink
            }
        }()
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isExpanded { expandedWideDetails.remove(id) }
                    else { expandedWideDetails.insert(id) }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(iconTint.gradient)
                        .frame(width: 30, height: 30)
                        .background(iconTint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        Text(summary).font(.caption).foregroundStyle(QuickboxTheme.muted).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isExpanded ? "Hide" : "Show") \(title) details")

            if isExpanded {
                Divider().overlay(QuickboxTheme.outline).padding(.vertical, 11)
                if rows.isEmpty {
                    Text("QuickBox did not report these details.").font(.caption).foregroundStyle(QuickboxTheme.muted)
                } else {
                    VStack(spacing: 8) {
                        ForEach(rows.indices, id: \.self) { index in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(rows[index].0).font(.caption).foregroundStyle(QuickboxTheme.muted)
                                Spacer(minLength: 6)
                                Text(rows[index].1).font(.caption.weight(.medium)).foregroundStyle(.primary)
                                    .multilineTextAlignment(.trailing).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16))
        .quickboxCardOutline(radius: 16)
    }

    private func detailSummary(_ rows: [(String, String)], labels: [String]) -> String {
        let values = labels.compactMap { label in rows.first(where: { $0.0 == label })?.1 }
        return values.isEmpty ? "Details unavailable" : values.joined(separator: " · ")
    }

    private func appendRow(_ title: String, value: String?, to rows: inout [(String, String)]) {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        rows.append((title, value))
    }

    private func appendServiceVersion(_ title: String, object: Any?, keys: [String], to rows: inout [(String, String)]) {
        appendRow(title, value: stringValue(in: [object], keys: keys), to: &rows)
    }

    private func nestedObject(_ value: Any?, path: [String]) -> [String: Any]? {
        guard let value else { return nil }
        var current: Any = value
        for component in path {
            guard let dictionary = current as? [String: Any],
                  let next = dictionary.first(where: { $0.key.caseInsensitiveCompare(component) == .orderedSame })?.value else { return nil }
            current = next
        }
        return current as? [String: Any]
    }

    private func displayScalar(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let number = value as? NSNumber { return number.stringValue }
        if let text = value as? String, !text.isEmpty { return text }
        return nil
    }

    private func nonEmptyText(_ value: String) -> String? {
        value.isEmpty ? nil : value
    }

    private func byteText(_ value: Any?) -> String? {
        guard let bytes = value as? NSNumber else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes.int64Value, countStyle: .memory)
    }

    private func throughputText(_ bytesPerSecond: Double) -> String {
        let bitsPerSecond = bytesPerSecond * 8
        if bitsPerSecond >= 1_000_000_000 { return String(format: "%.2f Gbps", bitsPerSecond / 1_000_000_000) }
        if bitsPerSecond >= 1_000_000 { return String(format: "%.1f Mbps", bitsPerSecond / 1_000_000) }
        if bitsPerSecond >= 1_000 { return String(format: "%.1f Kbps", bitsPerSecond / 1_000) }
        return String(format: "%.0f bps", bitsPerSecond)
    }

    private var updateCard: some View {
        HStack(spacing: 12) {
            Image(systemName: updateAvailable == true ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                .font(.title2).foregroundStyle(updateAvailable == true ? .orange : QuickboxTheme.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(updateAvailable == nil ? "QuickBox updates" : (updateAvailable! ? "QuickBox update available" : "QuickBox is up to date"))
                    .font(.subheadline.weight(.semibold))
                if let latest = latestQuickboxVersion {
                    Text("Latest version: \(latest)").font(.caption).foregroundStyle(QuickboxTheme.muted)
                } else if updateAvailable == nil {
                    Text("QuickBox did not report update status.").font(.caption).foregroundStyle(QuickboxTheme.muted)
                } else {
                    Text("Checked against the latest QuickBox version.").font(.caption).foregroundStyle(QuickboxTheme.muted)
                }
            }
            Spacer()
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 15)).quickboxCardOutline(radius: 15)
    }

    private var updateAvailable: Bool? {
        if let explicit = boolValue(in: model.systemMeta, keys: ["updateAvailable", "hasUpdate", "isUpdateAvailable"])
            ?? boolValue(in: model.versionInfo, keys: ["updateAvailable", "hasUpdate", "isUpdateAvailable"])
            ?? boolValue(in: model.systemStatus, keys: ["updateAvailable", "hasUpdate", "isUpdateAvailable"]) { return explicit }
        guard let current = stringValue(in: [model.versionInfo], keys: ["currentVersion", "installedVersion", "current"]),
              let latest = latestQuickboxVersion else { return nil }
        return isVersion(latest, newerThan: current)
    }
    private var latestQuickboxVersion: String? {
        stringValue(in: [model.systemMeta, model.versionInfo, model.systemStatus], keys: ["latestVersion", "upstreamVersion", "latest", "upstream"])
    }
    private var quickboxVersionText: String { stringValue(in: [model.systemStatus, model.systemMeta, model.systemInventory, model.versionInfo], keys: ["quickboxVersion", "qbVersion", "currentVersion", "installedVersion", "current"]) ?? "Unknown" }
    private var dashboardVersionText: String {
        let roots: [Any?] = [model.systemMeta, model.systemInventory, model.systemStatus, model.versionInfo]
        if let version = stringValue(in: roots, keys: [
            "dashboardVersion", "installedDashboardVersion", "dashboardInstalledVersion",
            "currentDashboardVersion", "dashboardCurrentVersion", "uiVersion", "dashboard"
        ]) { return version }
        for root in [model.systemMeta, model.systemInventory, model.systemStatus, model.versionInfo].compactMap({ $0 }) {
            if let version = nestedDashboardVersion(in: root) { return version }
        }
        return "Not reported"
    }
    private var uptimeText: String { formattedUptime(in: [model.systemStatus, model.systemInventory, model.telemetryData]) }
    private var memoryTotalText: String {
        if let value = numberValue(in: [model.systemStatus, model.systemInventory, model.telemetryData], keys: ["memoryTotalBytes", "memTotalBytes", "ramTotalBytes", "totalMemoryBytes"]) {
            return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
        }
        if let value = stringValue(in: [model.systemStatus, model.systemInventory], keys: ["totalMemory", "memoryTotal", "ramTotal", "installedMemory"]) { return value }
        if let value = contextualValue(in: [model.systemStatus, model.systemInventory, model.telemetryData], contexts: ["memory", "mem", "ram"], fields: ["total", "totalBytes", "capacity", "installed"]) {
            if let number = value as? NSNumber { return ByteCountFormatter.string(fromByteCount: number.int64Value, countStyle: .memory) }
            return String(describing: value)
        }
        return "Not reported"
    }
    private var cpuUsagePercent: Double? {
        if let latestSample = model.cpuTrend.last {
            return min(max(latestSample, 0), 100)
        }
        guard let cpu = model.telemetryData?["cpu"],
              let percent = metricPercent(kind: .cpu, telemetry: ["cpu": cpu]),
              percent.isFinite else { return nil }
        return percent
    }

    private var memoryCaption: String { metricCaption(kind: .memory, telemetry: model.telemetryData) ?? "of \(memoryTotalText)" }
    private var swapCaption: String { metricCaption(kind: .swap, telemetry: model.telemetryData) ?? (model.telemetryData == nil ? "Waiting for swap metrics" : "No swap metrics reported") }

    private func detailRow(_ title: String, value: String) -> some View {
        let normalizedTitle = title.lowercased()
        let assetName: String? = {
            if normalizedTitle == "processor" {
                if value.localizedCaseInsensitiveContains("intel") { return "SystemIntel" }
                if value.localizedCaseInsensitiveContains("amd") { return "SystemAMD" }
            }
            if normalizedTitle == "total ram" { return "SystemRAM" }
            if normalizedTitle == "linux distribution" {
                return value.localizedCaseInsensitiveContains("debian") ? "SystemDebian" : "SystemLinux"
            }
            if normalizedTitle == "kernel" { return "SystemLinux" }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(QuickboxTheme.muted)
            HStack(alignment: .top, spacing: 7) {
                if let assetName {
                    Image(assetName).resizable().scaledToFit().frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                } else if normalizedTitle == "processor" {
                    Image(systemName: "cpu.fill").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.cyan).frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                }
                Text(value).font(.subheadline).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nestedDashboardVersion(in value: Any) -> String? {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary where normalized(key).contains("dashboard") {
                if let version = child as? String, !version.isEmpty { return version }
                if child is [String: Any],
                   let version = stringValue(in: [child], keys: ["installedVersion", "currentVersion", "version", "installed", "current"]) {
                    return version
                }
            }
            for child in dictionary.values {
                if let version = nestedDashboardVersion(in: child) { return version }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let version = nestedDashboardVersion(in: child) { return version }
            }
        }
        return nil
    }

    private func metricPercent(kind: ResourceKind, telemetry: [String: Any]?) -> Double? {
        guard let telemetry else { return nil }
        if kind == .swap,
           let used = numberValue(in: [telemetry], keys: ["swapUsedBytes"]),
           let total = numberValue(in: [telemetry], keys: ["swapTotalBytes"]),
           total > 0 {
            return min(max(used / total * 100, 0), 100)
        }
        let tokens: [String]
        switch kind {
        case .cpu: tokens = ["cpu", "processor"]
        case .memory: tokens = ["memory", "mem", "ram"]
        case .swap: tokens = ["swap"]
        }
        func search(_ node: Any, path: [String]) -> Double? {
            guard let dictionary = node as? [String: Any] else {
                if let array = node as? [Any] { for value in array { if let found = search(value, path: path) { return found } } }
                return nil
            }
            for (key, value) in dictionary {
                let field = normalized(key)
                let context = (path + [key]).joined().lowercased()
                if tokens.contains(where: { context.contains($0) }), !context.contains("user"),
                   (field.contains("percent") || field.contains("pct") || field.contains("usage") || field.contains("utilization")),
                   let amount = numeric(value) {
                    let percent = amount <= 1 && !field.contains("percent") && !field.contains("pct") ? amount * 100 : amount
                    return min(max(percent, 0), 100)
                }
            }
            let context = path.joined().lowercased()
            if tokens.contains(where: { context.contains($0) }), !context.contains("user") {
                let used = dictionary.first(where: { ["used", "usedbytes", "usedmemory", "usedram"].contains(normalized($0.key)) })?.value
                let total = dictionary.first(where: { ["total", "totalbytes", "capacity", "totalmemory", "totalram"].contains(normalized($0.key)) })?.value
                if let used = quantity(used), let total = quantity(total), total > 0 { return min(used / total * 100, 100) }
            }
            for (key, value) in dictionary { if let found = search(value, path: path + [key]) { return found } }
            return nil
        }
        return search(telemetry, path: [])
    }

    private func numeric(_ value: Any) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private func quantity(_ value: Any?) -> Double? {
        guard let value else { return nil }
        if let number = numeric(value) { return number }
        guard let text = value as? String else { return nil }
        let scanner = Scanner(string: text)
        guard let amount = scanner.scanDouble() else { return nil }
        let unit = text.drop(while: { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }).uppercased()
        let power: Double = unit.hasPrefix("TB") || unit.hasPrefix("TIB") ? 4 : unit.hasPrefix("GB") || unit.hasPrefix("GIB") ? 3 : unit.hasPrefix("MB") || unit.hasPrefix("MIB") ? 2 : unit.hasPrefix("KB") || unit.hasPrefix("KIB") ? 1 : 0
        return amount * pow(1024, power)
    }

    private func metricCaption(kind: ResourceKind, telemetry: [String: Any]?) -> String? {
        guard let telemetry else { return nil }
        let keys: [String]
        switch kind {
        case .cpu: keys = ["cpuLoad", "loadAverage"]
        case .memory: keys = ["memoryAvailableBytes", "memAvailableBytes", "memoryFreeBytes"]
        case .swap: keys = ["swapAvailableBytes", "swapFreeBytes"]
        }
        if kind == .cpu, let loads = anyValue(in: telemetry, keys: keys) as? [NSNumber] {
            return "Load \(loads.prefix(3).map { $0.stringValue }.joined(separator: " · "))"
        }
        if let bytes = numberValue(in: [telemetry], keys: keys) { return "\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)) available" }
        return nil
    }

    private func rootDisk(from status: [String: Any]?) -> [String: Any]? {
        guard let status, let disk = status.first(where: { $0.key.caseInsensitiveCompare("disk") == .orderedSame })?.value as? [String: Any],
              let mounts = disk.first(where: { $0.key.caseInsensitiveCompare("mounts") == .orderedSame })?.value as? [[String: Any]] else { return nil }
        return mounts.first { mount in
            (mount.first(where: { $0.key.caseInsensitiveCompare("mount_point") == .orderedSame || $0.key.caseInsensitiveCompare("mountPoint") == .orderedSame })?.value as? String) == "/"
        }
    }

    private func diskPercent(_ disk: [String: Any]) -> Double? {
        guard let used = quantity(stringValue(in: [disk], keys: ["used"])), let total = quantity(stringValue(in: [disk], keys: ["total"])), total > 0 else { return nil }
        return min(used / total * 100, 100)
    }
    private func diskCaption(_ disk: [String: Any]) -> String {
        let used = stringValue(in: [disk], keys: ["used"]) ?? "—"
        let available = stringValue(in: [disk], keys: ["available"]) ?? "—"
        let total = stringValue(in: [disk], keys: ["total"]) ?? "—"
        return "\(used) used\n\(available) free\n\(total) total"
    }
    private func quantity(_ text: String?) -> Double? {
        guard let text else { return nil }
        let scanner = Scanner(string: text)
        guard let value = scanner.scanDouble() else { return nil }
        let unit = text.drop(while: { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }).uppercased()
        let power: Double = unit.hasPrefix("TB") ? 4 : unit.hasPrefix("GB") ? 3 : unit.hasPrefix("MB") ? 2 : unit.hasPrefix("KB") ? 1 : 0
        return value * pow(1024, power)
    }

    private func stringValue(in roots: [Any?], keys: [String]) -> String? {
        for root in roots.compactMap({ $0 }) { if let value = scalarValue(in: root, keys: keys) { return String(describing: value) } }
        return nil
    }
    private func numberValue(in roots: [Any?], keys: [String]) -> Double? {
        for root in roots.compactMap({ $0 }) {
            if let value = scalarValue(in: root, keys: keys) as? NSNumber { return value.doubleValue }
            if let value = scalarValue(in: root, keys: keys) as? String, let number = Double(value) { return number }
        }
        return nil
    }
    private func boolValue(in root: Any?, keys: [String]) -> Bool? {
        guard let root, let value = scalarValue(in: root, keys: keys) as? NSNumber else { return nil }
        return value.boolValue
    }
    private func scalarValue(in root: Any, keys: [String]) -> Any? {
        let candidates = Set(keys.map(normalized))
        if let dictionary = root as? [String: Any] {
            for (key, value) in dictionary where candidates.contains(normalized(key)) && !(value is [String: Any]) && !(value is [Any]) { return value }
            for value in dictionary.values { if let found = scalarValue(in: value, keys: keys) { return found } }
        }
        if let array = root as? [Any] { for value in array { if let found = scalarValue(in: value, keys: keys) { return found } } }
        return nil
    }
    private func contextualValue(in roots: [Any?], contexts: [String], fields: [String]) -> Any? {
        let contextKeys = contexts.map(normalized)
        let fieldKeys = Set(fields.map(normalized))
        func search(_ value: Any, path: [String]) -> Any? {
            if let dictionary = value as? [String: Any] {
                for (key, child) in dictionary {
                    let field = normalized(key)
                    if contextKeys.contains(where: { path.joined().contains($0) }) && fieldKeys.contains(field), !(child is [String: Any]), !(child is [Any]) { return child }
                }
                for (key, child) in dictionary { if let found = search(child, path: path + [normalized(key)]) { return found } }
            } else if let array = value as? [Any] {
                for child in array { if let found = search(child, path: path) { return found } }
            }
            return nil
        }
        for root in roots.compactMap({ $0 }) { if let found = search(root, path: []) { return found } }
        return nil
    }
    private func anyValue(in root: Any, keys: [String]) -> Any? {
        let candidates = Set(keys.map(normalized))
        if let dictionary = root as? [String: Any] {
            for (key, value) in dictionary where candidates.contains(normalized(key)) { return value }
            for value in dictionary.values { if let found = anyValue(in: value, keys: keys) { return found } }
        }
        if let array = root as? [Any] { for value in array { if let found = anyValue(in: value, keys: keys) { return found } } }
        return nil
    }
    private func normalized(_ key: String) -> String { key.lowercased().filter(\.isLetter) }
    private func isVersion(_ candidate: String, newerThan installed: String) -> Bool {
        func numbers(_ value: String) -> [Int] {
            value.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        let newParts = numbers(candidate)
        let oldParts = numbers(installed)
        for index in 0..<max(newParts.count, oldParts.count) {
            let newValue = index < newParts.count ? newParts[index] : 0
            let oldValue = index < oldParts.count ? oldParts[index] : 0
            if newValue != oldValue { return newValue > oldValue }
        }
        return installed.lowercased().contains("beta") && !candidate.lowercased().contains("beta")
    }
    private func formattedUptime(in roots: [Any?]) -> String {
        if let text = stringValue(in: roots, keys: ["uptimeFormatted", "uptimeText"]) { return text }
        if let seconds = numberValue(in: roots, keys: ["uptimeSeconds", "uptimeSec"]), seconds >= 0 {
            return uptimeDescription(seconds)
        }
        if let raw = stringValue(in: roots, keys: ["uptime"]), let seconds = Double(raw), seconds >= 0 {
            return uptimeDescription(seconds)
        } else if let raw = stringValue(in: roots, keys: ["uptime"]) {
            return raw
        }
        return "Not reported"
    }
    private func uptimeDescription(_ seconds: Double) -> String {
            let days = Int(seconds) / 86_400
            let hours = (Int(seconds) % 86_400) / 3_600
            let minutes = (Int(seconds) % 3_600) / 60
            return days > 0 ? "\(days)d \(hours)h" : "\(hours)h \(minutes)m"
    }

    private enum ResourceKind: String { case cpu, memory, swap }
}

private struct SystemResourceGauge: View {
    let title: String
    let percent: Double?
    let subtitle: String
    let icon: String
    var trend: [Double] = []
    var tint: Color = QuickboxTheme.green
    var meter: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint.gradient)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
            }
            HStack(spacing: 10) {
                if let percent {
                    ZStack {
                        Circle().stroke(QuickboxTheme.muted.opacity(0.14), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        Circle().trim(from: 0, to: min(max(percent / 100, 0), 1)).stroke((percent >= 90 ? Color.orange : tint).gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(Int(percent.rounded()))%").font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                    }.frame(width: 58, height: 58).accessibilityLabel("\(title), \(Int(percent.rounded())) percent")
                } else {
                    ZStack { Circle().stroke(QuickboxTheme.muted.opacity(0.12), lineWidth: 8); Image(systemName: "ellipsis").foregroundStyle(QuickboxTheme.muted) }.frame(width: 58, height: 58)
                }
                Text(subtitle).font(.caption2).foregroundStyle(QuickboxTheme.muted).lineLimit(3).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            if trend.count > 1 {
                MetricSparkline(values: trend, tint: tint).frame(height: 24)
            } else if let meter {
                ResourceUsageMeter(percent: meter, tint: meter >= 90 ? .orange : tint).frame(height: 24)
            } else {
                Color.clear.frame(height: 24)
            }
        }.padding(13).frame(maxWidth: .infinity, minHeight: 142, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
    }
}

private struct ResourceUsageMeter: View {
    let percent: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(max(percent / 100, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(QuickboxTheme.muted.opacity(0.14))
                Capsule().fill(tint.gradient).frame(width: max(geometry.size.width * fraction, fraction > 0 ? 3 : 0))
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

private struct MetricSparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            let chartPath = path(in: geometry.size)
            ZStack {
                chartPath
                    .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                chartPath
                    .stroke(tint.gradient, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }

    private func path(in size: CGSize) -> Path {
        guard values.count > 1, size.width > 0, size.height > 0 else { return Path() }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let span = max(high - low, 0.5)
        let points = values.enumerated().map { index, value in
            CGPoint(
                x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                y: size.height - (CGFloat(value - low) / CGFloat(span)) * (size.height - 3) - 1.5
            )
        }
        return Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
            path.closeSubpath()
        }
    }
}

private struct SystemInfoTile: View {
    let title: String
    let value: String
    let icon: String
    var brandAsset: String? = nil
    var brandImageSize: CGFloat = 15
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let brandAsset {
                    Image(brandAsset).resizable().scaledToFit().frame(width: brandImageSize, height: brandImageSize)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: icon)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(QuickboxTheme.green.gradient)
                        .frame(width: 24, height: 24)
                        .background(QuickboxTheme.green.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                        .accessibilityHidden(true)
                }
                Text(title).font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(QuickboxTheme.muted)
            }
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
        }.padding(14).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 15)).quickboxCardOutline(radius: 15)
    }
}

private struct NetworkOverviewPage: View {
    @ObservedObject var model: QuickboxModel
    let foldRegion: CGRect?
    let containerWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var expandedNetworkDetails: Set<String> = []
    private var columns: [GridItem] {
        let gap = foldRegion.map { max(12, $0.width) } ?? 12
        return [GridItem(.flexible(), spacing: gap), GridItem(.flexible())]
    }

    private var details: [String: Any]? {
        guard let status = model.systemStatus else { return nil }
        return status.first(where: { normalized($0.key) == "network" })?.value as? [String: Any]
    }

    private var sample: [String: Any]? { model.telemetryData?["network"] as? [String: Any] }
    private var interfaceName: String { stringValue(in: details, keys: ["interface", "iface", "device", "name"]) ?? stringValue(in: sample, keys: ["interface", "iface", "device", "name"]) ?? "Not reported" }
    private var interfaceType: String {
        if let reported = stringValue(in: details, keys: ["type", "linkType", "connectionType"]) { return reported.capitalized }
        let name = interfaceName.lowercased()
        if name.hasPrefix("wl") || name.contains("wifi") || name.contains("wlan") { return "Wi-Fi" }
        if name.hasPrefix("en") || name.hasPrefix("eth") { return "Ethernet" }
        if name == "not reported" { return "Not reported" }
        return "Network interface"
    }
    private var ipAddress: String { stringValue(in: details, keys: ["ipAddress", "ip", "ipv4", "address"]) ?? "Not reported" }
    private var ipv6Address: String? {
        guard let address = stringValue(in: details, keys: ["ipv6Address", "ipv6", "ipV6", "ipv6Addresses"])?
            .trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty,
              address.contains(":") else { return nil }
        return address
    }
    private var downloadMaxSpeedMbps: Double { model.downloadMaxSpeedMbps ?? 10_000 }
    private var uploadMaxSpeedMbps: Double { model.uploadMaxSpeedMbps ?? 10_000 }
    private var downloadMaxSpeed: String { formatLinkSpeed(downloadMaxSpeedMbps) }
    private var uploadMaxSpeed: String { formatLinkSpeed(uploadMaxSpeedMbps) }
    private var downloadBps: Double? { numberValue(in: sample, keys: ["rxBps", "receiveBps", "downloadBps"]) }
    private var uploadBps: Double? { numberValue(in: sample, keys: ["txBps", "transmitBps", "uploadBps"]) }
    private var downloadRate: String { rateText(downloadBps) }
    private var uploadRate: String { rateText(uploadBps) }
    private var totalRate: String {
        if let total = numberValue(in: sample, keys: ["totalBps"]) { return rateText(total) }
        if let rx = numberValue(in: sample, keys: ["rxBps"]), let tx = numberValue(in: sample, keys: ["txBps"]) { return rateText(rx + tx) }
        return "Waiting for live data"
    }

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                FoldAlignedPageContent(foldRegion: foldRegion, availableWidth: containerWidth) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Image(systemName: "network")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(QuickboxTheme.green.gradient)
                                    .accessibilityHidden(true)
                                Text("Network Data")
                            }
                            .font(.title3.bold())
                            TelemetryFreshness(updatedAt: model.telemetryUpdatedAt)
                        }
                        Spacer()
                        Button { Task { await model.refreshNetwork() } } label: {
                            Image(systemName: "arrow.clockwise").foregroundStyle(QuickboxTheme.green).padding(10)
                                #if os(iOS)
                                .background(QuickboxTheme.panel, in: Circle())
                                #endif
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isDemoMode)
                        .accessibilityLabel("Refresh network information")
                    }

                    if !model.hasReadAPIKey {
                        ContentUnavailableView("Read API key needed", systemImage: "key.fill", description: Text("Add your QuickBox read API key in Settings to view network information."))
                            .tint(QuickboxTheme.green)
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            NetworkRateGaugeCard(title: "Download", rate: downloadRate, percent: utilization(downloadBps, maxSpeedMbps: downloadMaxSpeedMbps), linkSpeed: downloadMaxSpeed, icon: "arrow.down.circle.fill", tint: QuickboxTheme.green, trend: model.networkDownloadTrend)
                            NetworkRateGaugeCard(title: "Upload", rate: uploadRate, percent: utilization(uploadBps, maxSpeedMbps: uploadMaxSpeedMbps), linkSpeed: uploadMaxSpeed, icon: "arrow.up.circle.fill", tint: .cyan, trend: model.networkUploadTrend)
                        }

                        if horizontalSizeClass == .regular {
                            wideNetworkDetails
                            if let error = model.networkError ?? model.telemetryError ?? model.networkPerformanceError {
                                Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange).padding(13).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                            }
                        } else {
                            networkPerformanceSection

                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    HStack(spacing: 8) {
                                        Image(systemName: "point.3.connected.trianglepath.dotted")
                                            .symbolRenderingMode(.hierarchical)
                                            .foregroundStyle(.blue.gradient)
                                        Text("Connection details")
                                    }
                                    .font(.headline)
                                    Spacer()
                                    Text(interfaceName).font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                                        .padding(.horizontal, 9).padding(.vertical, 5).background(QuickboxTheme.background, in: Capsule())
                                }
                                networkDetailRow("IPv4 address", value: ipAddress)
                                if let ipv6Address {
                                    Divider().overlay(QuickboxTheme.muted.opacity(0.15))
                                    networkDetailRow("IPv6 address", value: ipv6Address)
                                }
                                Divider().overlay(QuickboxTheme.muted.opacity(0.15))
                                networkDetailRow("Total throughput", value: totalRate)
                                if let sampledAt = compactTimestamp(in: sample ?? [:], keys: ["sampledAt"]) {
                                    Divider().overlay(QuickboxTheme.muted.opacity(0.15))
                                    networkDetailRow("Last sample", value: sampledAt)
                                }
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)

                            if let error = model.networkError ?? model.telemetryError {
                                Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange).padding(13).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                            } else if sample == nil {
                                HStack(spacing: 7) {
                                    Image(systemName: "waveform.path.ecg").foregroundStyle(.cyan.gradient)
                                    Text("Waiting for live network telemetry…").foregroundStyle(QuickboxTheme.muted)
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
                .padding(18)
                .padding(.bottom, QuickboxTheme.bottomTabScrollPadding)
                .frame(maxWidth: horizontalSizeClass == .regular ? 1280 : 760)
                }
                .frame(maxWidth: .infinity)
            }.refreshable { await model.refreshNetwork() }
        }
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            model.showTelemetry(on: .network)
            await model.refreshNetwork()
            while !Task.isCancelled {
                let interval = model.networkRefreshIntervalSeconds
                do {
                    try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await model.refreshNetwork()
            }
        }
        .onDisappear { model.hideTelemetry(on: .network) }
    }

    @ViewBuilder
    private var wideNetworkDetails: some View {
        Grid(alignment: .leading, horizontalSpacing: foldRegion.map { max(12, $0.width) } ?? 12, verticalSpacing: 12) {
            GridRow(alignment: .top) {
                networkDetailCard(id: "latest", title: "Latest speed test", icon: "speedometer", summary: latestTestSummary, rows: latestTestRows)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                networkDetailCard(id: "schedule", title: "Scheduled tests", icon: "calendar.badge.clock", summary: scheduleSummary, rows: scheduleRows)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            GridRow(alignment: .top) {
                networkDetailCard(id: "history", title: "Recent test history", icon: "chart.xyaxis.line", summary: historySummary, rows: historyRows)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                networkDetailCard(id: "connection", title: "Connection details", icon: "point.3.connected.trianglepath.dotted", summary: "\(interfaceName) · \(totalRate)", rows: connectionRows)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var latestTestRows: [(String, String)] {
        guard let result = model.latestNetworkTest else { return [] }
        return [
            ("Download", speedText(in: result, keys: ["downloadMbps", "downloadSpeedMbps", "download", "downloadMbpsValue"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000), ""),
            ("Upload", speedText(in: result, keys: ["uploadMbps", "uploadSpeedMbps", "upload", "uploadMbpsValue"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000), ""),
            ("Ping", metricText(in: result, keys: ["pingMs", "latencyMs", "ping"], unit: "ms"), ""),
            ("Jitter", metricText(in: result, keys: ["jitterMs", "jitter"], unit: "ms"), ""),
            ("Packet loss", metricText(in: result, keys: ["packetLossPct", "packetLossPercent", "packetLoss"], unit: "%"), ""),
            ("Tested", formattedTimestamp(in: result, keys: ["testedAt", "completedAt", "createdAt", "timestamp", "runAt"]) ?? "Not reported", ""),
            ("Test server", stringValue(in: result, keys: ["serverName", "testServer", "server", "provider"]) ?? "Not reported", "")
        ].map { ($0.0, $0.1) }
    }

    private var scheduleRows: [(String, String)] {
        guard let schedule = model.networkTestSchedule else { return [] }
        var rows: [(String, String)] = []
        rows.append(("Status", (scalarValue(in: schedule, keys: ["enabled", "active"]) as? Bool == true) ? "Enabled" : "Disabled"))
        if let interval = numberValue(in: schedule, keys: ["intervalHours", "interval"]) { rows.append(("Interval", "Every \(Int(interval)) hours")) }
        if let retention = numberValue(in: schedule, keys: ["retentionDays", "retention"]) { rows.append(("Retention", retention == 0 ? "Keep all results" : "\(Int(retention)) days")) }
        if let last = formattedTimestamp(in: schedule, keys: ["lastRunAt"]) { rows.append(("Last run", last)) }
        if let next = formattedTimestamp(in: schedule, keys: ["nextRunAt"]) { rows.append(("Next run", next)) }
        return rows
    }

    private var historyRows: [(String, String)] {
        model.networkTestHistory.prefix(5).enumerated().map { index, item in
            let date = compactTimestamp(in: item, keys: ["testedAt", "completedAt", "createdAt", "timestamp", "runAt"]) ?? "Test \(index + 1)"
            let down = compactSpeedText(in: item, keys: ["downloadMbps", "downloadSpeedMbps", "download"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000)
            let up = compactSpeedText(in: item, keys: ["uploadMbps", "uploadSpeedMbps", "upload"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000)
            let ping = numberValue(in: item, keys: ["pingMs", "latencyMs", "ping"]).map { String(format: " · %.1f ms ping", $0) } ?? ""
            return (date, "↓ \(down) · ↑ \(up)\(ping)")
        }
    }

    private var connectionRows: [(String, String)] {
        var rows: [(String, String)] = [("Interface", interfaceName), ("Connection type", interfaceType), ("IPv4 address", ipAddress)]
        if let ipv6Address { rows.append(("IPv6 address", ipv6Address)) }
        if let speed = stringValue(in: details, keys: ["linkSpeed", "link_speed", "speed"]) { rows.append(("Link speed", speed)) }
        if let rx = numberValue(in: sample, keys: ["rxBps", "receiveBps"]) { rows.append(("Download now", rateText(rx))) }
        if let tx = numberValue(in: sample, keys: ["txBps", "transmitBps"]) { rows.append(("Upload now", rateText(tx))) }
        rows.append(("Total throughput", totalRate))
        if let sampledAt = compactTimestamp(in: sample ?? [:], keys: ["sampledAt"]) { rows.append(("Last sample", sampledAt)) }
        return rows
    }

    private var latestTestSummary: String {
        guard let result = model.latestNetworkTest else { return model.hasLoadedNetworkPerformance ? "No speed test recorded" : "Loading saved results" }
        let download = speedText(in: result, keys: ["downloadMbps", "downloadSpeedMbps", "download", "downloadMbpsValue"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000)
        let upload = speedText(in: result, keys: ["uploadMbps", "uploadSpeedMbps", "upload", "uploadMbpsValue"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000)
        let ping = numberValue(in: result, keys: ["pingMs", "latencyMs", "ping"]).map { String(format: "%.1f ms ping", $0) }
        return ([download, upload] + [ping].compactMap { $0 }).joined(separator: " · ")
    }

    private var scheduleSummary: String {
        guard let schedule = model.networkTestSchedule else { return model.hasLoadedNetworkPerformance ? "No schedule data" : "Loading schedule" }
        let enabled = scalarValue(in: schedule, keys: ["enabled", "active"]) as? Bool == true
        let interval = numberValue(in: schedule, keys: ["intervalHours", "interval"]).map { "Every \(Int($0)) hours" }
        return ([enabled ? "Enabled" : "Disabled"] + [interval].compactMap { $0 }).joined(separator: " · ")
    }

    private var historySummary: String {
        let count = model.networkTestHistory.count
        return count == 0 ? "No saved tests" : "\(count) saved test\(count == 1 ? "" : "s")"
    }

    private func networkDetailCard(id: String, title: String, icon: String, summary: String, rows: [(String, String)]) -> some View {
        let isExpanded = expandedNetworkDetails.contains(id)
        let iconTint: Color = {
            switch id {
            case "latest": return QuickboxTheme.green
            case "schedule": return .purple
            case "history": return .cyan
            default: return .blue
            }
        }()
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isExpanded { expandedNetworkDetails.remove(id) }
                    else { expandedNetworkDetails.insert(id) }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(iconTint.gradient)
                        .frame(width: 30, height: 30)
                        .background(iconTint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        Text(summary).font(.caption).foregroundStyle(QuickboxTheme.muted).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isExpanded ? "Hide" : "Show") \(title)")

            if isExpanded {
                Divider().overlay(QuickboxTheme.outline).padding(.vertical, 11)
                if rows.isEmpty {
                    Text("QuickBox has not reported these details.").font(.caption).foregroundStyle(QuickboxTheme.muted)
                } else if id == "history" {
                    recentHistoryDetailRows
                } else {
                    VStack(spacing: 8) {
                        ForEach(rows.indices, id: \.self) { index in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(rows[index].0).font(.caption).foregroundStyle(QuickboxTheme.muted)
                                Spacer(minLength: 6)
                                Text(rows[index].1).font(.caption.weight(.medium)).foregroundStyle(.primary)
                                    .multilineTextAlignment(.trailing).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16))
        .quickboxCardOutline(radius: 16)
    }

    private var recentHistoryDetailRows: some View {
        VStack(spacing: 8) {
            ForEach(Array(model.networkTestHistory.prefix(5).enumerated()), id: \.offset) { index, item in
                let date = compactTimestamp(in: item, keys: ["testedAt", "completedAt", "createdAt", "timestamp", "runAt"]) ?? "Test \(index + 1)"
                let down = compactSpeedText(in: item, keys: ["downloadMbps", "downloadSpeedMbps", "download"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000)
                let up = compactSpeedText(in: item, keys: ["uploadMbps", "uploadSpeedMbps", "upload"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000)
                let ping = numberValue(in: item, keys: ["pingMs", "latencyMs", "ping"])
                VStack(spacing: 7) {
                    HStack(spacing: 5) {
                        Image(systemName: "clock").foregroundStyle(.blue.gradient)
                        Text(date).foregroundStyle(QuickboxTheme.muted)
                        Spacer(minLength: 4)
                        if let ping {
                            Label(String(format: "%.1f ms", ping), systemImage: "timer")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: 8) {
                        Label(down, systemImage: "arrow.down")
                            .foregroundStyle(QuickboxTheme.green)
                        Spacer(minLength: 4)
                        Label(up, systemImage: "arrow.up")
                            .foregroundStyle(.cyan)
                    }
                    .font(.caption2.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
                }
                .padding(9)
                .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 10))
                .quickboxCardOutline(radius: 10)
            }
        }
    }

    private func networkDetailRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).foregroundStyle(QuickboxTheme.muted)
            Spacer(minLength: 10)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.font(.subheadline)
    }

    private var networkPerformanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "speedometer")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(QuickboxTheme.green.gradient)
                    Text("Network Performance")
                }
                .font(.headline)
                Spacer()
                Button { Task { await model.refreshNetworkPerformance() } } label: {
                    Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.green)
                }
                .disabled(model.isDemoMode)
                .accessibilityLabel("Refresh network performance")
            }

            if let result = model.latestNetworkTest {
                LazyVGrid(columns: columns, spacing: 10) {
                    performanceMetric("Download", value: speedText(in: result, keys: ["downloadMbps", "downloadSpeedMbps", "download", "downloadMbpsValue"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000), icon: "arrow.down.to.line", tint: QuickboxTheme.green)
                    performanceMetric("Upload", value: speedText(in: result, keys: ["uploadMbps", "uploadSpeedMbps", "upload", "uploadMbpsValue"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000), icon: "arrow.up.to.line", tint: .cyan)
                    performanceMetric("Ping", value: metricText(in: result, keys: ["pingMs", "latencyMs", "ping"], unit: "ms"), icon: "timer", tint: .orange)
                    performanceMetric("Jitter", value: metricText(in: result, keys: ["jitterMs", "jitter"], unit: "ms"), icon: "waveform.path", tint: .purple)
                    performanceMetric("Packet loss", value: metricText(in: result, keys: ["packetLossPct", "packetLossPercent", "packetLoss"], unit: "%"), icon: "cube.transparent", tint: .pink)
                }
                let completed = formattedTimestamp(in: result, keys: ["testedAt", "completedAt", "createdAt", "timestamp", "runAt"])
                let server = stringValue(in: result, keys: ["serverName", "testServer", "server", "provider"])
                if completed != nil || server != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        if let completed { performanceMetadataRow("Last test", value: completed) }
                        if let server { performanceMetadataRow("Test server", value: server) }
                    }
                    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
                }
            } else if model.hasLoadedNetworkPerformance {
                HStack(spacing: 8) {
                    Image(systemName: "speedometer").foregroundStyle(QuickboxTheme.green.gradient)
                    Text("No speed test recorded yet").foregroundStyle(QuickboxTheme.muted)
                }
                .font(.subheadline)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.cyan.gradient)
                    Text("Loading saved speed-test results…").foregroundStyle(QuickboxTheme.muted)
                }
                .font(.subheadline)
            }

            if !model.networkTestHistory.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent tests").font(.subheadline.weight(.semibold))
                    ForEach(Array(model.networkTestHistory.prefix(5).enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(compactTimestamp(in: item, keys: ["testedAt", "completedAt", "createdAt", "timestamp", "runAt"]) ?? "Speed test")
                                Spacer(minLength: 4)
                                if let ping = numberValue(in: item, keys: ["pingMs", "latencyMs", "ping"]) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "timer").foregroundStyle(.orange.gradient)
                                        Text(String(format: "%.1f ms", ping)).foregroundStyle(QuickboxTheme.muted)
                                    }
                                }
                            }
                            .font(.caption2.monospacedDigit()).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                            HStack(spacing: 12) {
                                Label(compactSpeedText(in: item, keys: ["downloadMbps", "downloadSpeedMbps", "download"], bpsKeys: ["downloadBps"], lineSpeedMbps: model.downloadMaxSpeedMbps ?? 10_000), systemImage: "arrow.down")
                                    .foregroundStyle(QuickboxTheme.green)
                                Spacer(minLength: 2)
                                Label(compactSpeedText(in: item, keys: ["uploadMbps", "uploadSpeedMbps", "upload"], bpsKeys: ["uploadBps"], lineSpeedMbps: model.uploadMaxSpeedMbps ?? 10_000), systemImage: "arrow.up")
                                    .foregroundStyle(.cyan)
                            }
                            .font(.caption2.weight(.medium).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(9).background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 10)).quickboxCardOutline(radius: 10)
                    }
                }
                .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
            }

            if let schedule = model.networkTestSchedule {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(.purple.gradient)
                        Text("Scheduled tests")
                    }
                    .font(.subheadline.weight(.semibold))
                    networkDetailRow("Status", value: (scalarValue(in: schedule, keys: ["enabled", "active"]) as? Bool == true) ? "Enabled" : "Disabled")
                    if let interval = numberValue(in: schedule, keys: ["intervalHours", "interval"]) { networkDetailRow("Interval", value: "Every \(Int(interval)) hours") }
                    if let last = formattedTimestamp(in: schedule, keys: ["lastRunAt"]) { networkDetailRow("Last run", value: last) }
                    if let next = formattedTimestamp(in: schedule, keys: ["nextRunAt"]) { networkDetailRow("Next run", value: next) }
                }
                .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
            }

            if let error = model.networkPerformanceError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
    }

    private func performanceMetric(_ title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .center, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint.gradient)
                Text(title).foregroundStyle(QuickboxTheme.muted)
            }
            .font(.caption2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .center)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center)
        }.padding(12).frame(maxWidth: .infinity, minHeight: 68, alignment: .leading).background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
    }

    private func performanceMetadataRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(QuickboxTheme.muted)
            Text(value).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metricText(in object: [String: Any], keys: [String], unit: String) -> String {
        guard let value = numberValue(in: object, keys: keys) else { return "—" }
        return String(format: value == value.rounded() ? "%.0f %@" : "%.1f %@", value, unit)
    }

    private func speedText(in object: [String: Any], keys: [String], bpsKeys: [String], lineSpeedMbps: Double) -> String {
        let mbps: Double?
        if let value = numberValue(in: object, keys: keys) { mbps = value }
        else if let value = numberValue(in: object, keys: bpsKeys) { mbps = value / 1_000_000 }
        else { mbps = nil }
        guard let mbps else { return "—" }
        if lineSpeedMbps >= 2_500 { return "\(String(format: "%.2f", mbps / 1_000)) Gbps" }
        return "\(String(format: mbps == mbps.rounded() ? "%.0f" : "%.2f", mbps)) Mbps"
    }

    private func compactSpeedText(in object: [String: Any], keys: [String], bpsKeys: [String], lineSpeedMbps: Double) -> String {
        let mbps: Double?
        if let value = numberValue(in: object, keys: keys) { mbps = value }
        else if let value = numberValue(in: object, keys: bpsKeys) { mbps = value / 1_000_000 }
        else { mbps = nil }
        guard let mbps else { return "—" }
        if lineSpeedMbps >= 2_500 { return String(format: "%.2f Gbps", mbps / 1_000) }
        return String(format: "%.0f Mbps", mbps)
    }

    private func compactTimestamp(in object: [String: Any], keys: [String]) -> String? {
        guard let raw = scalarValue(in: object, keys: keys) else { return nil }
        let date: Date?
        if let number = raw as? NSNumber {
            let timestamp = number.doubleValue
            date = Date(timeIntervalSince1970: timestamp > 100_000_000_000 ? timestamp / 1_000 : timestamp)
        } else if let text = raw as? String, let timestamp = Double(text) {
            date = Date(timeIntervalSince1970: timestamp > 100_000_000_000 ? timestamp / 1_000 : timestamp)
        } else {
            return formattedTimestamp(in: object, keys: keys)
        }
        return date?.formatted(.dateTime.day().month(.twoDigits).year(.twoDigits).hour().minute())
    }

    private func formattedTimestamp(in object: [String: Any], keys: [String]) -> String? {
        guard let raw = scalarValue(in: object, keys: keys) else { return nil }
        let date: Date?
        if let number = raw as? NSNumber {
            let timestamp = number.doubleValue
            date = Date(timeIntervalSince1970: timestamp > 100_000_000_000 ? timestamp / 1_000 : timestamp)
        } else if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let timestamp = Double(trimmed) {
                date = Date(timeIntervalSince1970: timestamp > 100_000_000_000 ? timestamp / 1_000 : timestamp)
            } else {
                let iso = ISO8601DateFormatter()
                let fractionalISO = ISO8601DateFormatter()
                fractionalISO.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                date = iso.date(from: trimmed) ?? fractionalISO.date(from: trimmed)
            }
        } else {
            date = nil
        }
        return date?.formatted(date: .numeric, time: .shortened) ?? (raw as? String)
    }

    private func normalized(_ key: String) -> String { key.lowercased().filter(\.isLetter) }

    private func scalarValue(in root: Any?, keys: [String]) -> Any? {
        guard let root else { return nil }
        let candidates = Set(keys.map(normalized))
        if let dictionary = root as? [String: Any] {
            for (key, value) in dictionary where candidates.contains(normalized(key)) && !(value is [String: Any]) && !(value is [Any]) { return value }
            for value in dictionary.values { if let found = scalarValue(in: value, keys: keys) { return found } }
        } else if let array = root as? [Any] {
            for value in array { if let found = scalarValue(in: value, keys: keys) { return found } }
        }
        return nil
    }

    private func stringValue(in root: Any?, keys: [String]) -> String? {
        guard let value = scalarValue(in: root, keys: keys), !(value is NSNull) else { return nil }
        let text = String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func numberValue(in root: Any?, keys: [String]) -> Double? {
        guard let value = scalarValue(in: root, keys: keys) else { return nil }
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private func utilization(_ bytesPerSecond: Double?, maxSpeedMbps: Double) -> Double? {
        guard let bytesPerSecond, maxSpeedMbps > 0 else { return nil }
        return min(max(bytesPerSecond * 8 / (maxSpeedMbps * 1_000_000) * 100, 0), 100)
    }

    private func rateText(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return "Waiting for live data" }
        if bytesPerSecond < 1 { return "0 B/s" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .binary) + "/s"
    }

    private func formatLinkSpeed(_ reportedValue: Double) -> String {
        let megabitsPerSecond = reportedValue > 1_000_000 ? reportedValue / 1_000_000 : reportedValue
        if megabitsPerSecond >= 1_000 {
            let gigabits = megabitsPerSecond / 1_000
            let formatted = String(format: "%.1f", gigabits).replacingOccurrences(of: ".0", with: "")
            return "\(formatted) Gbps"
        }
        return "\(Int(megabitsPerSecond.rounded())) Mbps"
    }
}

private struct NetworkRateGaugeCard: View {
    let title: String
    let rate: String
    let percent: Double?
    let linkSpeed: String
    let icon: String
    let tint: Color
    var trend: [Double] = []

    private var gaugeProgress: Double? {
        guard let percent else { return nil }
        let actualProgress = min(max(percent / 100, 0), 1)
        return percent > 0 ? max(actualProgress, 0.015) : 0
    }

    private var percentLabel: String {
        guard let percent else { return "—" }
        if percent > 0 && percent < 0.1 { return "<0.1%" }
        return "\(Int(percent.rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint.gradient)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.primary)
            }
            ZStack {
                Circle().stroke(QuickboxTheme.muted.opacity(0.14), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                if let gaugeProgress {
                    Circle().trim(from: 0, to: gaugeProgress)
                        .stroke(tint.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(percentLabel)
                        .font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                } else {
                    Image(systemName: "ellipsis").foregroundStyle(QuickboxTheme.muted)
                }
            }
            .frame(width: 68, height: 68).frame(maxWidth: .infinity)
            Text(rate).font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
            Text(linkSpeed == "Not reported" ? "Link speed not reported" : "of \(linkSpeed) link")
                .font(.caption2).foregroundStyle(QuickboxTheme.muted).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            if trend.count > 1 {
                MetricSparkline(values: trend, tint: tint).frame(height: 24)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading).padding(14)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(rate), \(percent.map { "\(Int($0.rounded())) percent of link capacity" } ?? "link capacity unavailable")")
    }
}

private struct SettingsPage: View {
    @ObservedObject var model: QuickboxModel
    @State private var readKey = ""
    @State private var status: String?
    @State private var isSaved = false
    @State private var isAPIKeySectionExpanded = false
    @State private var maxDownloadSpeedSelection = "10000"
    @State private var maxUploadSpeedSelection = "10000"
    @State private var isDiagnosticsExpanded = false
    @State private var isNetworkScaleExpanded = false
    @State private var networkRefreshIntervalSelection = 300
    @State private var isLogoutConfirmationPresented = false

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("Settings", systemImage: "gearshape.fill").font(.title2.bold())
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Connection", systemImage: "server.rack").font(.subheadline.weight(.semibold))
                        Text(model.isDemoMode ? "Demo dashboard · Sample data only" : (model.serverName ?? model.serverHost))
                            .font(.caption).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)

                    if model.isDemoMode {
                        VStack(alignment: .leading, spacing: 7) {
                            Label("Demo mode", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(QuickboxTheme.green)
                            Text("This preview uses built-in sample data. It has no server connection or API key.")
                                .font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
                    } else {
                    DisclosureGroup(isExpanded: $isAPIKeySectionExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("System and Network need a read-only API key. Your dashboard sign-in continues to handle app access.")
                                .font(.subheadline).foregroundStyle(QuickboxTheme.muted)
                            SecureField("Paste a read-only API key", text: $readKey)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .textFieldStyle(.plain)
                                .padding(13)
                                .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
                            HStack(spacing: 12) {
                                Button {
                                    model.saveReadAPIKey(readKey)
                                    readKey = ""
                                    isSaved = model.hasReadAPIKey
                                    status = isSaved
                                        ? "Read key saved securely on this device."
                                        : "Keychain save failed (status \(model.readAPIKeySaveStatus ?? errSecInternalComponent)). Check Diagnostics."
                                } label: {
                                    Text("Save key").fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 18).padding(.vertical, 11).background(QuickboxTheme.green, in: Capsule())
                                }.disabled(readKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                if isSaved {
                                    Button("Remove") {
                                        model.saveReadAPIKey(nil)
                                        isSaved = false
                                        status = "Read key removed from this device."
                                    }.foregroundStyle(.red)
                                }
                            }
                            if let status { Text(status).font(.caption).foregroundStyle(QuickboxTheme.muted) }
                            Text("Stored in this device’s Keychain and sent only to your configured QuickBox server.")
                                .font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                        .padding(.top, 10)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Label("QuickBox Read API Key", systemImage: "key.fill").font(.subheadline.weight(.semibold))
                                Text("Enables System and Network data with a read-only key.")
                                    .font(.caption2).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            Label(isSaved ? "Saved" : "Not set", systemImage: isSaved ? "checkmark.circle.fill" : "minus.circle")
                                .font(.caption.weight(.medium)).foregroundStyle(isSaved ? QuickboxTheme.green : QuickboxTheme.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(QuickboxTheme.green)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
                    }

                    DisclosureGroup(isExpanded: $isNetworkScaleExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 10) {
                                networkSpeedPicker(title: "Download", icon: "arrow.down.circle.fill", selection: $maxDownloadSpeedSelection) { model.saveDownloadMaxSpeed($0) }
                                networkSpeedPicker(title: "Upload", icon: "arrow.up.circle.fill", selection: $maxUploadSpeedSelection) { model.saveUploadMaxSpeed($0) }
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Network gauge scale", systemImage: "speedometer").font(.subheadline.weight(.semibold))
                            Text("Sets the 100% mark for Download and Upload gauges independently.")
                                .font(.caption2).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(QuickboxTheme.green)
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 18)).quickboxCardOutline(radius: 18)

                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("Refresh interval", selection: $networkRefreshIntervalSelection) {
                                Text("Every minute").tag(60)
                                Text("Every 5 minutes").tag(300)
                                Text("Every 15 minutes").tag(900)
                                Text("Every 30 minutes").tag(1_800)
                                Text("Every hour").tag(3_600)
                            }
                            .pickerStyle(.menu)
                            .tint(QuickboxTheme.green)
                            .onChange(of: networkRefreshIntervalSelection) { _, newValue in
                                model.saveNetworkRefreshInterval(newValue)
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Network refresh interval", systemImage: "arrow.clockwise.circle").font(.subheadline.weight(.semibold))
                            Text("How often the app refreshes live network details and the latest saved speed test while Network is open.")
                                .font(.caption2).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(QuickboxTheme.green)
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 18)).quickboxCardOutline(radius: 18)

                    DisclosureGroup(isExpanded: $isDiagnosticsExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Recent connection, API, and telemetry events. Credentials and response bodies are never recorded.")
                                    .font(.caption).foregroundStyle(QuickboxTheme.muted)
                                Spacer(minLength: 8)
                                if !model.diagnostics.isEmpty {
                                    Button("Clear") { model.clearDiagnostics() }
                                        .font(.caption.weight(.semibold)).foregroundStyle(.red)
                                }
                            }
                            if model.diagnostics.isEmpty {
                                Text("No diagnostics recorded yet.").font(.subheadline).foregroundStyle(QuickboxTheme.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                    .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
                            } else {
                                ForEach(model.diagnostics) { entry in
                                    HStack(alignment: .top, spacing: 10) {
                                        Circle().fill(entry.level == "error" ? Color.red : entry.level == "warning" ? Color.orange : QuickboxTheme.green)
                                            .frame(width: 7, height: 7).padding(.top, 5)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(entry.category).font(.caption.weight(.semibold))
                                                Spacer(minLength: 6)
                                                Text(entry.date.formatted(date: .omitted, time: .shortened))
                                                    .font(.caption2.monospacedDigit()).foregroundStyle(QuickboxTheme.muted)
                                            }
                                            Text(entry.message).font(.caption).foregroundStyle(QuickboxTheme.muted).textSelection(.enabled)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(11)
                                    .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 12)).quickboxCardOutline(radius: 12)
                                }
                            }
                        }
                        .padding(.top, 10)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Label("Diagnostics", systemImage: "stethoscope").font(.subheadline.weight(.semibold))
                                Text("Latest 20 connection, API, and telemetry events.")
                                    .font(.caption2).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            Text("\(model.diagnostics.count)/20")
                                .font(.caption.monospacedDigit()).foregroundStyle(QuickboxTheme.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(QuickboxTheme.green)
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 18)).quickboxCardOutline(radius: 18)

                    VStack(alignment: .leading, spacing: 10) {
                        Label(model.isDemoMode ? "Demo session" : "Session", systemImage: "person.crop.circle")
                            .font(.subheadline.weight(.semibold))
                        Button(role: .destructive) {
                            isLogoutConfirmationPresented = true
                        } label: {
                            Label(model.isDemoMode ? "Exit Demo" : "Log out", systemImage: "rectangle.portrait.and.arrow.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
                }.padding(18).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Settings")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            model.refreshReadAPIKeyStatus()
            isSaved = model.hasReadAPIKey
            maxDownloadSpeedSelection = String(Int(model.downloadMaxSpeedMbps ?? 10_000))
            maxUploadSpeedSelection = String(Int(model.uploadMaxSpeedMbps ?? 10_000))
            networkRefreshIntervalSelection = model.networkRefreshIntervalSeconds
        }
        .confirmationDialog(
            model.isDemoMode ? "Exit Demo?" : "Log out of QuickBox?",
            isPresented: $isLogoutConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(model.isDemoMode ? "Exit Demo" : "Log out", role: .destructive) { model.disconnect() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(model.isDemoMode ? "This will return to the connection screen." : "This will end the current QuickBox session on this device.")
        }
    }

    private func networkSpeedPicker(title: String, icon: String, selection: Binding<String>, save: @escaping (String) -> Void) -> some View {
        let selectedSpeed = NetworkSpeedOption.all.first(where: { $0.value == selection.wrappedValue })?.label ?? "10 Gbps"
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Text("Gauge maximum").font(.caption2).foregroundStyle(QuickboxTheme.muted)
            Menu {
                ForEach(NetworkSpeedOption.all) { option in
                    Button {
                        selection.wrappedValue = option.value
                        save(option.value)
                    } label: {
                        if selection.wrappedValue == option.value {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(selectedSpeed).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .foregroundStyle(QuickboxTheme.green)
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 10)).quickboxCardOutline(radius: 10)
            }
            .accessibilityLabel("\(title) gauge maximum speed, \(selectedSpeed)")
        }
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
        .padding(12)
        .background(QuickboxTheme.background, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
    }
}

private struct NetworkSpeedOption: Identifiable {
    let value: String
    let label: String
    var id: String { value }

    static let all = [
        NetworkSpeedOption(value: "100", label: "100 Mbps"),
        NetworkSpeedOption(value: "1000", label: "1 Gbps"),
        NetworkSpeedOption(value: "2500", label: "2.5 Gbps"),
        NetworkSpeedOption(value: "5000", label: "5 Gbps"),
        NetworkSpeedOption(value: "10000", label: "10 Gbps"),
        NetworkSpeedOption(value: "25000", label: "25 Gbps"),
        NetworkSpeedOption(value: "40000", label: "40 Gbps"),
        NetworkSpeedOption(value: "100000", label: "100 Gbps")
    ]
}

private struct MetricsPage: View {
    let title: String
    let icon: String
    let data: [String: Any]?
    let loading: Bool
    let error: String?
    var notice: String? = nil
    let refresh: () -> Void

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label(title, systemImage: icon).font(.title2.bold())
                        Spacer()
                        Button(action: refresh) { Image(systemName: "arrow.clockwise").foregroundStyle(QuickboxTheme.green).padding(10).background(QuickboxTheme.panel, in: Circle()) }
                    }
                    if let notice { Text(notice).font(.footnote).foregroundStyle(QuickboxTheme.muted) }
                    if loading && data == nil { ProgressView("Loading…").frame(maxWidth: .infinity).padding(40) }
                    else if let data {
                        let metrics = percentageMetrics(in: data)
                        if !metrics.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 12) {
                                ForEach(metrics, id: \.key) { metric in
                                    GaugeMetricCard(title: metric.title, value: metric.value)
                                }
                            }
                        }
                        if let cpu = data["cpuInfo"] as? [String: Any] {
                            cpuSummary(cpu)
                        }
                        let byteRows = data.keys.sorted().compactMap { key -> (String, String)? in
                            guard key.localizedCaseInsensitiveContains("bytes"), let number = numberValue(data[key]!) else { return nil }
                            return (prettyKey(key), formatBytes(number))
                        }
                        if !byteRows.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Memory details").font(.headline).padding(.bottom, 2)
                                ForEach(byteRows, id: \.0) { row in
                                    HStack { Text(row.0).foregroundStyle(QuickboxTheme.muted); Spacer(); Text(row.1).fontWeight(.semibold) }
                                }
                            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
                        }
                        let otherKeys = data.keys.sorted().filter { key in
                            key != "cpuInfo" && !key.localizedCaseInsensitiveContains("percent") && !key.localizedCaseInsensitiveContains("bytes")
                        }
                        ForEach(otherKeys, id: \.self) { key in
                            if let fields = data[key] as? [String: Any] {
                                if key.localizedCaseInsensitiveCompare("disk") == .orderedSame {
                                    if let rootDisk = rootDiskFields(from: fields) {
                                        DiskSectionCard(fields: rootDisk)
                                    }
                                } else {
                                    ObjectInfoCard(title: prettyKey(key), fields: fields)
                                }
                            } else if let rows = data[key] as? [[String: Any]] {
                                if !key.localizedCaseInsensitiveContains("disk") {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Text(prettyKey(key)).font(.headline)
                                        ForEach(Array(rows.enumerated()), id: \.offset) { index, fields in
                                            ObjectInfoCard(title: "\(prettyKey(key)) \(index + 1)", fields: fields)
                                        }
                                    }
                                }
                            } else if let value = data[key] {
                                HStack(spacing: 12) {
                                    Text(prettyKey(key)).font(.subheadline.weight(.medium)).foregroundStyle(QuickboxTheme.muted)
                                    Spacer(minLength: 12)
                                    Text(displayValue(value)).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing).textSelection(.enabled)
                                }.padding(15).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 14)).quickboxCardOutline(radius: 14)
                            }
                        }
                        if data.isEmpty { ContentUnavailableView("No data returned", systemImage: icon, description: Text("This endpoint returned an empty response.")) }
                    } else if let error {
                        ContentUnavailableView("Couldn’t load data", systemImage: "exclamationmark.triangle", description: Text(error))
                    } else {
                        ContentUnavailableView("No data yet", systemImage: icon, description: Text("Tap refresh to load this information from QuickBox."))
                    }
                }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }.refreshable { refresh() }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { if data == nil { refresh() } }
    }

    private func prettyKey(_ key: String) -> String {
        key.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized
    }
    private func percentageMetrics(in data: [String: Any]) -> [(key: String, title: String, value: Double)] {
        data.keys.sorted().compactMap { key in
            guard key.localizedCaseInsensitiveContains("percent"), let number = numberValue(data[key]!) else { return nil }
            let normalized = key.lowercased()
            let title: String
            if normalized.contains("cpu") { title = normalized.contains("user") ? "CPU · user" : "CPU usage" }
            else if normalized.contains("mem") { title = normalized.contains("user") ? "User memory" : "Memory usage" }
            else { title = prettyKey(key) }
            return (key, title, min(max(number, 0), 100))
        }
    }
    private func numberValue(_ value: Any) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
    private func formatBytes(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)), countStyle: .memory)
    }
    private func rootDiskFields(from disk: [String: Any]) -> [String: Any]? {
        if let mounts = disk.first(where: { $0.key.caseInsensitiveCompare("mounts") == .orderedSame })?.value as? [[String: Any]] {
            return mounts.first { mount in
                let point = mount.first(where: { $0.key.caseInsensitiveCompare("mount_point") == .orderedSame || $0.key.caseInsensitiveCompare("mountPoint") == .orderedSame })?.value as? String
                return point == "/"
            }
        }
        let point = disk.first(where: { $0.key.caseInsensitiveCompare("mount_point") == .orderedSame || $0.key.caseInsensitiveCompare("mountPoint") == .orderedSame })?.value as? String
        return point == "/" ? disk : nil
    }
    private func displayValue(_ value: Any) -> String {
        if value is NSNull { return "—" }
        if let dict = value as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) { return text }
        if let array = value as? [Any], let data = try? JSONSerialization.data(withJSONObject: array, options: [.sortedKeys]), let text = String(data: data, encoding: .utf8) { return text }
        return String(describing: value)
    }

    @ViewBuilder private func cpuSummary(_ cpu: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Processor", systemImage: "cpu.fill").font(.headline)
            if let model = cpu["model"] as? String { Text(model).font(.subheadline.weight(.medium)) }
            HStack(spacing: 10) {
                if let cores = cpu["cores"] { detailPill("\(displayValue(cores)) cores", icon: "square.stack.3d.up") }
                if let threads = cpu["threads"] { detailPill("\(displayValue(threads)) threads", icon: "arrow.triangle.branch") }
            }
            if let loads = cpu["loadAvg"] as? [Any] {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    ForEach(Array(loads.prefix(3).enumerated()), id: \.offset) { index, value in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(numberValue(value)?.formatted(.number.precision(.fractionLength(2))) ?? displayValue(value)).font(.system(.title3, design: .rounded).weight(.semibold))
                            Text(["1 min", "5 min", "15 min"][index]).font(.caption2).foregroundStyle(QuickboxTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 3)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
    }

    private func detailPill(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.caption.weight(.medium)).foregroundStyle(QuickboxTheme.muted).padding(.horizontal, 10).padding(.vertical, 7).background(QuickboxTheme.background, in: Capsule())
    }
}

private struct DiskSectionCard: View {
    let fields: [String: Any]
    private var available: String? {
        fields.first(where: { $0.key.caseInsensitiveCompare("available") == .orderedSame }).map { String(describing: $0.value) }
    }
    private var total: String? {
        fields.first(where: { $0.key.caseInsensitiveCompare("total") == .orderedSame }).map { String(describing: $0.value) }
    }
    private var usedRatio: Double? {
        guard let available, let total,
              let availableValue = quantity(available), let totalValue = quantity(total), totalValue > 0 else { return nil }
        return min(max((totalValue - availableValue) / totalValue, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Disk storage", systemImage: "internaldrive.fill").font(.headline)
            HStack(spacing: 18) {
                if let usedRatio {
                    ZStack {
                        Circle().stroke(QuickboxTheme.muted.opacity(0.15), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        Circle().trim(from: 0, to: usedRatio)
                            .stroke((usedRatio > 0.9 ? Color.orange : QuickboxTheme.green).gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 1) {
                            Text("\(Int((usedRatio * 100).rounded()))%")
                                .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                            Text("used").font(.caption2).foregroundStyle(QuickboxTheme.muted)
                        }
                    }
                    .frame(width: 78, height: 78)
                    .accessibilityLabel("\(Int((usedRatio * 100).rounded())) percent of total storage used")
                }
                VStack(alignment: .leading, spacing: 11) {
                    if let available {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AVAILABLE").font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(QuickboxTheme.muted)
                            Text(available).font(.system(.title3, design: .rounded).weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    if let total {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TOTAL").font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(QuickboxTheme.muted)
                            Text(total).font(.subheadline.weight(.semibold)).foregroundStyle(QuickboxTheme.muted).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
    }

    private func quantity(_ text: String) -> Double? {
        let scanner = Scanner(string: text)
        guard let number = scanner.scanDouble() else { return nil }
        let unit = text.drop(while: { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }).uppercased()
        let power: Double
        if unit.hasPrefix("TB") { power = 4 }
        else if unit.hasPrefix("GB") { power = 3 }
        else if unit.hasPrefix("MB") { power = 2 }
        else if unit.hasPrefix("KB") { power = 1 }
        else { power = 0 }
        return number * pow(1024, power)
    }
}

private struct ObjectInfoCard: View {
    let title: String
    let fields: [String: Any]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ForEach(fields.keys.sorted(), id: \.self) { key in
                HStack(alignment: .top, spacing: 12) {
                    Text(label(key)).font(.subheadline).foregroundStyle(QuickboxTheme.muted)
                    Spacer(minLength: 10)
                    Text(value(fields[key]!)).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing).textSelection(.enabled)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 16)).quickboxCardOutline(radius: 16)
    }

    private func label(_ key: String) -> String {
        key.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func value(_ value: Any) -> String {
        if value is NSNull { return "—" }
        if let dictionary = value as? [String: Any] { return dictionary.keys.sorted().map { "\(label($0)): \(String(describing: dictionary[$0]!))" }.joined(separator: "\n") }
        if let array = value as? [Any] { return array.map { String(describing: $0) }.joined(separator: " · ") }
        return String(describing: value)
    }
}

private struct GaugeMetricCard: View {
    let title: String
    let value: Double
    private var accent: Color { value >= 90 ? .orange : QuickboxTheme.green }

    var body: some View {
        VStack(spacing: 11) {
            ZStack {
                Circle().stroke(QuickboxTheme.muted.opacity(0.14), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                Circle().trim(from: 0, to: value / 100).stroke(accent.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(Int(value.rounded()))%")
                    .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
            }
            .frame(width: 72, height: 72)
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.muted).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16).padding(.horizontal, 8)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 17)).quickboxCardOutline(radius: 17)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(Int(value.rounded())) percent")
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let icon: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(QuickboxTheme.green).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(value).font(.title2.bold())
                Text(title).font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(QuickboxTheme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 17)).quickboxCardOutline(radius: 17)
    }
}

private struct ApplicationCard: View {
    @Environment(\.openURL) private var openURL
    let app: QuickboxApp
    let isDemo: Bool
    let showsConnectionDetails: Bool
    let serviceUnavailable: Bool
    let openWeb: () -> Void
    let openStreaming: () -> Void
    let action: (ServiceAction) -> Void
    @State private var isDetailsExpanded = false
    @State private var isAppAPIRevealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                Button {
                    if app.isWSDashboard {
                        openStreaming()
                    } else if isDemo && app.isQuickboxManaged {
                        return
                    } else if isDemo {
                        openWeb()
                    } else if app.isPlex {
                        #if os(macOS)
                        if let url = app.webLink { openExternalURL(url) }
                        #else
                        openWeb()
                        #endif
                    } else {
                        openWeb()
                    }
                } label: {
                    ApplicationLogo(appID: app.id, active: app.active)
                }
                .buttonStyle(.plain)
                .disabled((!isDemo && !app.isWSDashboard && app.webLink == nil) || (isDemo && app.isQuickboxManaged && !app.isWSDashboard))
                .accessibilityLabel(app.isWSDashboard ? "Open Streaming tab" : (isDemo && app.isQuickboxManaged ? "Managed in QuickBox" : (app.isPlex ? "Open Plex in browser" : "Open \(app.label) in Quickbox")))
                VStack(alignment: .leading, spacing: 5) {
                    Text(app.label).font(.subheadline.weight(.semibold)).lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(app.controlPanelHint == nil ? (app.active ? QuickboxTheme.green : QuickboxTheme.muted) : QuickboxTheme.green).frame(width: 6, height: 6)
                        Text(app.controlPanelHint ?? (app.failed ? "Error" : (app.active ? "Running" : "Stopped")))
                        if let version = app.version { Text("· v\(version)") }
                    }
                    .font(.caption2).foregroundStyle(QuickboxTheme.muted)
                    .lineLimit(1).minimumScaleFactor(0.72)
                    if app.updateAvailable {
                        Text(app.availableVersion.map { "Update · v\($0)" } ?? "Update")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.13), in: Capsule())
                    }
                }
                Spacer(minLength: 4)
                if showsConnectionDetails {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { isDetailsExpanded.toggle() }
                        if !isDetailsExpanded { isAppAPIRevealed = false }
                    } label: {
                        Image(systemName: isDetailsExpanded ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isDetailsExpanded ? QuickboxTheme.green : QuickboxTheme.muted)
                            .frame(width: 32, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(isDetailsExpanded ? "Hide" : "Show") connection details for \(app.label)")
                }
                Menu {
                    if isDemo {
                        if app.isWSDashboard {
                            Button("Open Streaming dashboard") { openStreaming() }
                        } else if app.isQuickboxManaged {
                            Button("Managed in QuickBox · no separate app page") {}.disabled(true)
                        } else {
                            Button("Open demo preview") { openWeb() }
                        }
                        Button("Server actions unavailable in demo") {}.disabled(true)
                    } else if app.webLink != nil {
                        if app.isPlex {
                            #if os(macOS)
                            if let url = app.webLink {
                                Button("Open in browser") { openExternalURL(url) }
                            }
                            #else
                            Button("Open in app") { openWeb() }
                            #endif
                        } else {
                            #if os(macOS)
                            Button("Open in browser") { openWeb() }
                            #else
                            Button("Open in app") { openWeb() }
                            #endif
                        }
                    }
                    if !isDemo && app.isBuiltInDashboardModule {
                        Button("Built-in feature · manage in QuickBox Settings") {}.disabled(true)
                    } else if !isDemo && app.isWireGuard {
                        Button("Managed in QuickBox VPN Control") {}.disabled(true)
                    } else if !isDemo && serviceUnavailable {
                        Button("Not installed for this user") {}.disabled(true)
                    } else if !isDemo {
                        Button("Start") { action(.start) }
                        Button("Restart") { action(.restart) }
                        Button("Stop", role: .destructive) { action(.stop) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .foregroundStyle(QuickboxTheme.muted)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Actions for \(app.label)")
            }
            if showsConnectionDetails && isDetailsExpanded {
                Divider().overlay(QuickboxTheme.outline).padding(.vertical, 10)
                connectionDetails
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(13)
        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 17)).quickboxCardOutline(radius: 17)
    }

    private func openExternalURL(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        openURL(url)
        #endif
    }

    private var connectionDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Connection details", systemImage: "network")
                .font(.caption.weight(.semibold)).foregroundStyle(QuickboxTheme.green)
            if isDemo {
                Text("Demo preview · no live server endpoint or app API is connected.")
                    .font(.caption2).foregroundStyle(QuickboxTheme.muted)
            } else {
                connectionDetailRow("QuickBox server", value: app.serverBaseURL.absoluteString)
                connectionDetailRow("App URL", value: app.webURL ?? "Not reported")
                connectionDetailRow("Port", value: app.port)
                if let apiURL = app.apiURL {
                    connectionDetailRow("App API", value: apiURL)
                }
                if let apiKey = app.apiKey {
                    HStack(alignment: .top, spacing: 8) {
                        Text("API key").font(.caption2).foregroundStyle(QuickboxTheme.muted)
                        Spacer(minLength: 8)
                        if isAppAPIRevealed {
                            Text(apiKey).font(.system(.caption2, design: .monospaced))
                                .multilineTextAlignment(.trailing).textSelection(.enabled).lineLimit(2)
                        } else {
                            Text(String(repeating: "•", count: 12)).font(.system(.caption2, design: .monospaced))
                        }
                        Button { isAppAPIRevealed.toggle() } label: {
                            Image(systemName: isAppAPIRevealed ? "eye.slash" : "eye")
                                .font(.caption2.weight(.semibold)).foregroundStyle(QuickboxTheme.green)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isAppAPIRevealed ? "Hide app API key" : "Reveal app API key")
                    }
                } else {
                    connectionDetailRow("App API key", value: "Not provided by QuickBox")
                }
            }
        }
    }

    private func connectionDetailRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title).font(.caption2).foregroundStyle(QuickboxTheme.muted)
            Spacer(minLength: 8)
            Text(value).font(.system(.caption2, design: .monospaced))
                .multilineTextAlignment(.trailing).textSelection(.enabled)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if os(iOS)
private struct QuickboxSafariPresentation: UIViewControllerRepresentable {
    let url: URL
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> QuickboxSafariPresenterController {
        QuickboxSafariPresenterController(url: url, onFinish: onFinish)
    }

    func updateUIViewController(_ controller: QuickboxSafariPresenterController, context: Context) {
        controller.onFinish = onFinish
    }
}

private final class QuickboxSafariPresenterController: UIViewController, SFSafariViewControllerDelegate {
    private let url: URL
    var onFinish: () -> Void
    private var hasPresentedSafari = false

    init(url: URL, onFinish: @escaping () -> Void) {
        self.url = url
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
        view.backgroundColor = UIColor(red: 0.035, green: 0.055, blue: 0.10, alpha: 1)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasPresentedSafari else { return }
        hasPresentedSafari = true
        let safari = SFSafariViewController(url: url)
        safari.delegate = self
        safari.modalPresentationStyle = .fullScreen
        present(safari, animated: false)
    }

    func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        onFinish()
    }
}
#endif

private struct QuickboxWebScreen: View {
    let app: QuickboxApp
    var isDemo = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if isDemo {
                    DemoAppPreview(app: app)
                } else if let url = app.webLink {
                    QuickboxWebView(url: url)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView("App link unavailable", systemImage: "link.badge.exclamationmark")
                }
            }
            .navigationTitle(app.label)
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

private struct DemoAppPreview: View {
    let app: QuickboxApp

    private var appKey: String { app.id.lowercased().filter { $0.isLetter || $0.isNumber } }

    var body: some View {
        ZStack {
            QuickboxLogoBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 13) {
                        ApplicationLogo(appID: app.id, active: app.active).frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.label).font(.title2.bold())
                            Text("Interactive layout preview").font(.caption).foregroundStyle(QuickboxTheme.muted)
                        }
                        Spacer()
                    }

                    Label("DEMO PREVIEW · NOT A LIVE APP", systemImage: "sparkles")
                        .font(.caption.weight(.bold)).foregroundStyle(QuickboxTheme.green)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)

                    previewContent

                    Text("This screen is sample content to show how \(app.label) could appear. It does not connect to or control an installed app, and its buttons are illustrative only.")
                        .font(.caption).foregroundStyle(QuickboxTheme.muted).fixedSize(horizontal: false, vertical: true)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
                }
                .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(app.label)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder private var previewContent: some View {
        switch appKey {
        case "plex":
            VStack(alignment: .leading, spacing: 14) {
                previewHeading("Good evening", subtitle: "Your media library")
                HStack(spacing: 12) {
                    previewStat("MOVIES", value: "1,248", icon: "film")
                    previewStat("TV SHOWS", value: "86", icon: "tv")
                }
                DemoPoster(title: "The Silent Horizon", subtitle: "Movie · 2025", icon: "film")
                    .frame(height: 190).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                previewRow("Continue watching", detail: "Northbound · S1 E4", icon: "play.circle.fill")
                previewRow("Recently added", detail: "3 new titles", icon: "sparkles")
            }
        case "seerr", "overseerr", "requestrr":
            VStack(alignment: .leading, spacing: 14) {
                previewHeading("Discover", subtitle: "Find something to watch")
                previewRow("Search movies and shows", detail: "Sample search field", icon: "magnifyingglass")
                previewHeading("Your requests", subtitle: "Sample request activity")
                previewRow("The Silent Horizon", detail: "Movie · Available", icon: "checkmark.circle.fill", tint: QuickboxTheme.green)
                previewRow("Northbound", detail: "Series · Processing", icon: "clock.fill", tint: .orange)
            }
        default:
            VStack(alignment: .leading, spacing: 14) {
                previewHeading(app.label, subtitle: "Sample application dashboard")
                previewRow("Service status", detail: app.active ? "Running · sample data" : "Stopped · sample data", icon: app.active ? "checkmark.circle.fill" : "pause.circle.fill", tint: app.active ? QuickboxTheme.green : QuickboxTheme.muted)
                HStack(spacing: 12) {
                    previewStat("STATUS", value: app.active ? "Running" : "Stopped", icon: "server.rack")
                    previewStat("VERSION", value: app.version ?? "Sample", icon: "tag")
                }
            }
        }
    }

    private func previewHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.bold())
            Text(subtitle).font(.caption).foregroundStyle(QuickboxTheme.muted)
        }
    }

    private func previewStat(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.caption2.weight(.semibold)).foregroundStyle(QuickboxTheme.muted)
            Text(value).font(.headline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }.padding(13).frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
    }

    private func previewRow(_ title: String, detail: String, icon: String, tint: Color = QuickboxTheme.green) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 25)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(QuickboxTheme.muted)
            }
            Spacer(minLength: 0)
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(QuickboxTheme.panel, in: RoundedRectangle(cornerRadius: 13)).quickboxCardOutline(radius: 13)
    }
}

#if os(iOS)
private struct QuickboxWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        loadQuickboxPage(in: view, url: url)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard view.url != url else { return }
        loadQuickboxPage(in: view, url: url)
    }
}
#elseif os(macOS)
private struct QuickboxWebView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        loadQuickboxPage(in: view, url: url)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard view.url != url else { return }
        loadQuickboxPage(in: view, url: url)
    }
}
#endif

private func loadQuickboxPage(in webView: WKWebView, url: URL) {
    let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
    guard !cookies.isEmpty else {
        webView.load(URLRequest(url: url))
        return
    }

    let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
    let group = DispatchGroup()
    for cookie in cookies {
        group.enter()
        cookieStore.setCookie(cookie) { group.leave() }
    }
    group.notify(queue: .main) {
        webView.load(URLRequest(url: url))
    }
}

private struct ApplicationLogo: View {
    let appID: String
    let active: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13)
                .fill(QuickboxTheme.background)
            if let assetName = AppLogoCatalog.assetName(for: appID) {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: active ? "app.fill" : "app.dashed")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(active ? QuickboxTheme.green : QuickboxTheme.muted)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityLabel("\(appID) logo")
    }
}

private enum AppLogoCatalog {
    private static let aliases: [String: String] = [
        "bazarr4k": "bazarr",
        "radarr4k": "radarr",
        "sonarr4k": "sonarr",
        "openvpn": "vpn",
        "vpnopenvpn": "vpn",
        "letsencrypt": "lecert",
        "quotas": "quota",
        "resiliosync": "btsync",
        "thelounge": "thelounge",
        "webconsole": "webconsole"
    ]

    private static let available: Set<String> = Set(("airsonic audiobookshelf autobrr autoscan bazarr btsync calibre deluge dispatcharr duplicati emby fail2ban filebot filebrowser flaresolverr flexget flood headphones jackett jdownloader jellyfin kavita komga lazylibrarian lecert lidarr listenarr medusa mylar3 netdata nextcloud notifiarr novnc nzbget nzbhydra2 ombi phpmyadmin plex prowlarr pyload qbittorrent quassel quota radarr rclone requestrr rtorrent rutorrent sabnzbd seedcross seerr sickchill sickgear sonarr subsonic syncthing tautulli thelounge transmission unmanic unpackerr vpn webconsole wireguard x2go znc iptvboss wsdashboard").split(separator: " ").map(String.init))

    static func assetName(for appID: String) -> String? {
        let normalized = appID.lowercased().filter { $0.isLetter || $0.isNumber }
        let key = aliases[normalized] ?? normalized
        guard available.contains(key) else { return nil }
        return "AppLogo_\(key)"
    }
}

private enum ServiceAction: String {
    case start, stop, restart
    var title: String { rawValue.capitalized }
}

private struct SavedQuickboxLogin: Codable {
    let username: String
    let password: String
}

private enum APIKeychain {
    private static let service = "QuickboxCompanion.ReadAPIKey"
    private static let widgetSessionService = "QuickboxCompanion.WidgetSession"
    private static let dashboardLoginService = "QuickboxCompanion.DashboardLogin"
    private static let sharedAccessGroup = "EXAMPLETEA.com.example.qad"

    static func savedLogin(for server: URL) -> (username: String, password: String)? {
        guard let encoded = read(service: dashboardLoginService, for: server, shared: false),
              let data = Data(base64Encoded: encoded),
              let saved = try? JSONDecoder().decode(SavedQuickboxLogin.self, from: data) else { return nil }
        return (saved.username, saved.password)
    }

    @discardableResult
    static func saveLogin(username: String, password: String, for server: URL) -> OSStatus {
        let saved = SavedQuickboxLogin(username: username, password: password)
        guard let data = try? JSONEncoder().encode(saved) else { return errSecInternalComponent }
        return save(data.base64EncodedString(), service: dashboardLoginService, for: server, shared: false)
    }

    static func removeLogin(for server: URL) {
        SecItemDelete(baseQuery(service: dashboardLoginService, for: server, shared: false) as CFDictionary)
    }

    static func readKey(for server: URL) -> String? {
        if let key = read(service: service, for: server, shared: true) { return key }
        // Keep the app's original Keychain entry as a durable fallback. The
        // widget uses the shared entry, but iPadOS can occasionally fail to
        // resolve that group after a scene or app restart.
        guard let legacyKey = read(service: service, for: server, shared: false) else { return nil }
        _ = save(legacyKey, service: service, for: server, shared: true)
        return legacyKey
    }

    @discardableResult
    static func saveReadKey(_ key: String, for server: URL) -> OSStatus {
        let sharedStatus = save(key, service: service, for: server, shared: true)
        let sharedVerified = sharedStatus == errSecSuccess && read(service: service, for: server, shared: true) == key
        let localStatus = save(key, service: service, for: server, shared: false)
        let localVerified = localStatus == errSecSuccess && read(service: service, for: server, shared: false) == key

        if sharedVerified || localVerified { return errSecSuccess }
        if sharedStatus != errSecSuccess { return sharedStatus }
        if localStatus != errSecSuccess { return localStatus }
        return errSecDecode
    }

    static func remove(for server: URL) {
        SecItemDelete(baseQuery(service: service, for: server, shared: true) as CFDictionary)
        SecItemDelete(baseQuery(service: service, for: server, shared: false) as CFDictionary)
    }

    static func syncWidgetSessionCookie(for server: URL, previous: String?) -> String? {
        let cookies = HTTPCookieStorage.shared.cookies(for: server) ?? []
        guard let header = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !header.isEmpty else {
            if previous != nil { removeWidgetSessionCookie(for: server) }
            return nil
        }
        guard header != previous else { return previous }
        return save(header, service: widgetSessionService, for: server) == errSecSuccess ? header : nil
    }

    static func removeWidgetSessionCookie(for server: URL) {
        SecItemDelete(baseQuery(service: widgetSessionService, for: server, shared: true) as CFDictionary)
    }

    private static func read(service: String, for server: URL, shared: Bool) -> String? {
        var query = baseQuery(service: service, for: server, shared: shared)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private static func save(_ value: String, service: String, for server: URL, shared: Bool = true) -> OSStatus {
        let query = baseQuery(service: service, for: server, shared: shared)
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = Data(value.utf8)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    private static func baseQuery(service: String, for server: URL, shared: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server.absoluteString
        ]
        if shared { query[kSecAttrAccessGroup as String] = sharedAccessGroup }
        return query
    }
}

private final class QuickboxCSRFTokenStore {
    private let lock = NSLock()
    private var storedToken: String?

    var token: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedToken
    }

    func update(_ token: String?) {
        lock.lock()
        storedToken = token
        lock.unlock()
    }
}

private struct QuickboxDiagnosticEntry: Identifiable, Codable {
    let id: UUID
    let date: Date
    let level: String
    let category: String
    let message: String
}

@MainActor
private final class QuickboxModel: ObservableObject {
    @Published var apps: [QuickboxApp] = []
    @Published var streamingSessions: [QuickboxStreamingSession] = []
    @Published var streamingStats: QuickboxStreamingStats?
    @Published var latestArrivals: [QuickboxLatestArrival] = []
    @Published var whatsNewArrivals: [QuickboxLatestArrival] = []
    @Published var streamingAnalyticsOverview: [String: Any]?
    @Published var streamingAnalyticsTopUsers: [[String: Any]] = []
    @Published var streamingAnalyticsTopTitles: [[String: Any]] = []
    @Published var streamingAnalyticsRecentPlays: [[String: Any]] = []
    @Published var streamingAnalyticsStreamTypes: [String: Any]?
    @Published var streamingAnalyticsTimeSeries: [String: Any]?
    @Published var streamingAnalyticsError: String?
    @Published var isRefreshingAnalytics = false
    @Published private(set) var streamingAnalyticsUpdatedAt: Date?
    @Published var streamingError: String?
    @Published var isRefreshingStreaming = false
    @Published private(set) var hasLoadedStreaming = false
    @Published var systemStatus: [String: Any]?
    @Published var systemInventory: [String: Any]?
    @Published var systemMeta: [String: Any]?
    @Published var versionInfo: [String: Any]?
    @Published var telemetryData: [String: Any]?
    @Published var telemetryEventNames: [String] = []
    @Published var telemetryError: String?
    @Published private(set) var telemetryUpdatedAt: Date?
    @Published private(set) var streamingUpdatedAt: Date?
    @Published private(set) var cpuTrend: [Double] = []
    @Published private(set) var memoryTrend: [Double] = []
    @Published private(set) var swapTrend: [Double] = []
    @Published private(set) var networkDownloadTrend: [Double] = []
    @Published private(set) var networkUploadTrend: [Double] = []
    @Published var downloadMaxSpeedMbps: Double?
    @Published var uploadMaxSpeedMbps: Double?
    @Published private(set) var diagnostics: [QuickboxDiagnosticEntry] = []
    @Published var networkStatus: [String: Any]?
    @Published var latestNetworkTest: [String: Any]?
    @Published var networkTestHistory: [[String: Any]] = []
    @Published var networkTestSchedule: [String: Any]?
    @Published var networkPerformanceError: String?
    @Published private(set) var hasLoadedNetworkPerformance = false
    @Published private(set) var networkRefreshIntervalSeconds: Int
    @Published var systemError: String?
    @Published var networkError: String?
    @Published var systemNotice: String?
    @Published var errorMessage: String?
    @Published var isLoading = false
    @Published var isConnected = false
    @Published private(set) var isDemoMode = false
    @Published var serverHost = ""
    @Published private(set) var savedServerAddress: String?
    @Published var serverName: String?
    @Published var logoURL: URL?
    @Published var hasReadAPIKey = false
    @Published private(set) var readAPIKeySaveStatus: OSStatus?
    @Published private(set) var serviceUnavailableAppIDs: Set<String> = []
    private var serverURL: URL?
    private var userID: Int?
    private var lastWidgetTimelineReloadAt = Date.distantPast
    private let widgetDefaults = UserDefaults(suiteName: QADWidgetSnapshot.appGroupID)
    private var lastWidgetSessionCookie: String?
    private var csrfTokenStore = QuickboxCSRFTokenStore()
    private var telemetryTask: Task<Void, Never>?
    private var telemetryStreamID: UUID?
    private var telemetryPage: DashboardPage?
    private var connectionID = UUID()
    private var readSettingsID = UUID()
    private var applicationsRequestID: UUID?
    private var isRefreshingSystem = false
    private var networkRefreshInProgress = false
    private var isRefreshingNetworkPerformance = false
    private let diagnosticsStorageKey = "quickbox.diagnostics.v1"
    private let downloadMaxSpeedStorageKey = "quickbox.network.downloadMaxSpeedMbps"
    private let uploadMaxSpeedStorageKey = "quickbox.network.uploadMaxSpeedMbps"
    private let networkRefreshIntervalStorageKey = "quickbox.network.refreshIntervalSeconds"

    init() {
        let savedDownload = UserDefaults.standard.object(forKey: downloadMaxSpeedStorageKey) as? Double
        let savedUpload = UserDefaults.standard.object(forKey: uploadMaxSpeedStorageKey) as? Double
        let downloadSpeed = (savedDownload ?? 0) > 0 ? (savedDownload ?? 10_000) : 10_000
        let uploadSpeed = (savedUpload ?? 0) > 0 ? (savedUpload ?? 10_000) : 10_000
        downloadMaxSpeedMbps = downloadSpeed
        uploadMaxSpeedMbps = uploadSpeed
        let savedRefreshInterval = UserDefaults.standard.integer(forKey: networkRefreshIntervalStorageKey)
        networkRefreshIntervalSeconds = [60, 300, 900, 1_800, 3_600].contains(savedRefreshInterval) ? savedRefreshInterval : 300
        UserDefaults.standard.set(downloadSpeed, forKey: downloadMaxSpeedStorageKey)
        UserDefaults.standard.set(uploadSpeed, forKey: uploadMaxSpeedStorageKey)
        UserDefaults.standard.removeObject(forKey: "quickbox.network.maxSpeedMbps")
        if let data = UserDefaults.standard.data(forKey: diagnosticsStorageKey),
           let saved = try? JSONDecoder().decode([QuickboxDiagnosticEntry].self, from: data) {
            diagnostics = Array(saved.prefix(20))
        }
        logDiagnostic("App", "Diagnostics initialized")
        let savedURL = UserDefaults.standard.string(forKey: "quickbox.serverURL") ?? ""
        if !savedURL.isEmpty, let url = URL(string: savedURL), url.host != nil {
            savedServerAddress = url.absoluteString
            serverURL = url
            serverHost = url.host ?? savedURL
            hasReadAPIKey = APIKeychain.readKey(for: url) != nil
            isConnected = HTTPCookieStorage.shared.cookies(for: url)?.contains(where: { cookie in
                cookie.expiresDate.map { $0 > Date() } ?? true
            }) == true
        }
    }

    func logDiagnostic(_ category: String, _ message: String, level: String = "info") {
        let entry = QuickboxDiagnosticEntry(id: UUID(), date: Date(), level: level, category: category, message: message)
        diagnostics.insert(entry, at: 0)
        diagnostics = Array(diagnostics.prefix(20))
        if let data = try? JSONEncoder().encode(diagnostics) {
            UserDefaults.standard.set(data, forKey: diagnosticsStorageKey)
        }
    }

    func clearDiagnostics() {
        diagnostics = []
        UserDefaults.standard.removeObject(forKey: diagnosticsStorageKey)
    }

    func saveDownloadMaxSpeed(_ selection: String) {
        guard let speedMbps = Double(selection), speedMbps > 0 else { return }
        downloadMaxSpeedMbps = speedMbps
        UserDefaults.standard.set(speedMbps, forKey: downloadMaxSpeedStorageKey)
        logDiagnostic("Settings", "Download gauge maximum set to \(formatNetworkSpeed(speedMbps))")
    }

    func saveUploadMaxSpeed(_ selection: String) {
        guard let speedMbps = Double(selection), speedMbps > 0 else { return }
        uploadMaxSpeedMbps = speedMbps
        UserDefaults.standard.set(speedMbps, forKey: uploadMaxSpeedStorageKey)
        logDiagnostic("Settings", "Upload gauge maximum set to \(formatNetworkSpeed(speedMbps))")
    }

    func saveNetworkRefreshInterval(_ seconds: Int) {
        guard [60, 300, 900, 1_800, 3_600].contains(seconds) else { return }
        networkRefreshIntervalSeconds = seconds
        UserDefaults.standard.set(seconds, forKey: networkRefreshIntervalStorageKey)
        let minutes = seconds / 60
        logDiagnostic("Settings", "Network refresh interval set to every \(minutes) minute\(minutes == 1 ? "" : "s")")
    }

    private func formatNetworkSpeed(_ speedMbps: Double) -> String {
        speedMbps >= 1_000
            ? "\(String(format: "%.1f", speedMbps / 1_000).replacingOccurrences(of: ".0", with: "")) Gbps"
            : "\(Int(speedMbps)) Mbps"
    }

    private func diagnosticMessage(for error: Error) -> String {
        if let quickboxError = error as? QuickboxError {
            switch quickboxError {
            case .invalidResponse: return "Invalid server response."
            case let .http(code, _): return "HTTP \(code). Response body omitted."
            case let .message(message): return message
            }
        }
        if let urlError = error as? URLError { return "Network error (\(urlError.code.rawValue))." }
        return "Unexpected error (\(String(describing: type(of: error))))."
    }

    func login(serverURL rawURL: String, username: String, password: String, remember: Bool) async {
        logDiagnostic("Sign-in", "Starting QuickBox sign-in")
        errorMessage = nil
        let normalized = rawURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: normalized), url.scheme?.lowercased() == "https", url.host != nil else {
            errorMessage = "Enter a valid HTTPS server URL, including https://."
            return
        }
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            errorMessage = "Enter your QuickBox username and password."
            return
        }
        resetConnectionRefreshes()
        isDemoMode = false
        userID = nil
        serviceUnavailableAppIDs = []
        apps = []
        streamingSessions = []
        streamingStats = nil
        latestArrivals = []
        whatsNewArrivals = []
        hasLoadedStreaming = false
        systemStatus = nil
        systemInventory = nil
        systemMeta = nil
        versionInfo = nil
        telemetryData = nil
        clearTrends()
        telemetryUpdatedAt = nil
        streamingUpdatedAt = nil
        networkStatus = nil
        serverURL = url
        serverHost = url.host ?? normalized
        hasReadAPIKey = APIKeychain.readKey(for: url) != nil
        let currentConnection = connectionID
        isLoading = true
        defer { if currentConnection == connectionID { isLoading = false } }
        do {
            let api = QuickboxAPI(baseURL: url, csrfTokenStore: csrfTokenStore)
            let signedInUserID = try await api.login(username: username, password: password, remember: remember)
            guard isCurrentConnection(currentConnection) else { return }
            userID = signedInUserID
            if remember {
                let status = APIKeychain.saveLogin(username: username, password: password, for: url)
                if status != errSecSuccess {
                    logDiagnostic("Sign-in", "Could not save dashboard login in Keychain (status \(status))", level: "warning")
                }
            } else {
                APIKeychain.removeLogin(for: url)
            }
            logDiagnostic("Sign-in", "QuickBox sign-in succeeded")
            UserDefaults.standard.set(url.absoluteString, forKey: "quickbox.serverURL")
            savedServerAddress = url.absoluteString
            isConnected = true
            publishWidgetSnapshot(forceTimelineReload: true)
            await refresh()
        } catch {
            guard isCurrentConnection(currentConnection) else { return }
            self.errorMessage = error.localizedDescription
            logDiagnostic("Sign-in", diagnosticMessage(for: error), level: "error")
            isConnected = false
        }
    }

    func startDemo() {
        resetConnectionRefreshes()
        serviceUnavailableAppIDs = []
        isDemoMode = true
        isConnected = true
        isLoading = false
        serverURL = nil
        serverHost = "Sample environment"
        serverName = "Demo Server"
        logoURL = nil
        hasReadAPIKey = true
        errorMessage = nil
        systemError = nil
        networkError = nil
        telemetryError = nil
        streamingError = nil
        isRefreshingStreaming = false

        let demoURL = URL(string: "https://demo.qad.invalid")!
        let appRows: [(String, String, Bool, String, Bool, String?)] = [
            ("letsencrypt", "Let's Encrypt", false, "2.11.0", false, nil),
            ("plex", "Plex", true, "1.43.6.11121", true, "1.43.6.11212"),
            ("seerr", "Seerr", true, "3.0.1", false, nil),
            ("webconsole", "Web Console", true, "1.0", false, nil),
            ("wireguard", "WireGuard", true, "1.0", false, nil),
            ("wsdashboard", "WSDashboard", true, "4.0.1", false, nil),
        ]
        apps = appRows.compactMap { row in
            let (appID, label, active, version, hasUpdate, availableVersion) = row
            var json: [String: Any] = ["appId": appID, "label": label, "active": active, "failed": false, "version": version]
            if hasUpdate {
                json["update"] = ["updateAvailable": true, "availableVersion": availableVersion ?? ""]
            }
            return QuickboxApp(json: json, baseURL: demoURL)
        }

        systemStatus = [
            "hostname": "qad-demo",
            "uptimeSeconds": 9 * 3_600 + 40 * 60,
            "quickboxVersion": "3.2.2.13345-beta",
            "network": ["interface": "enp8s0", "type": "Ethernet", "ipAddress": "192.0.2.42"],
            "disk": ["mounts": [["mount_point": "/", "available": "3.02 TB", "used": "0.53 TB", "total": "3.55 TB"]]]
        ]
        systemInventory = [
            "hostname": "qad-demo",
            "model": "12th Gen Intel(R) Core(TM) i9-12900KF",
            "distro": "Debian GNU/Linux 13",
            "kernel": "6.12.0-amd64",
            "dashboardVersion": "4.0.1.4345",
            "totalMemoryBytes": 33_396_781_056
        ]
        versionInfo = ["currentVersion": "3.2.2.13345-beta", "latestVersion": "3.2.2.13345-beta", "updateAvailable": false]
        systemMeta = ["installedVersion": "3.2.2.13345-beta", "dashboardVersion": ["currentVersion": "4.0.1.4351", "latestVersion": "4.0.1.4351-dev.ff66d3c3c2", "updateAvailable": false, "status": "up_to_date", "channel": "beta"]]
        telemetryData = [
            "cpu": ["pct": 18.0, "load1": 1.42, "load5": 1.30, "load15": 1.18, "freqMhz": 3200.0, "tempCelsius": 42.0, "breakdown": ["iowait": 0.2]],
            "memory": ["usedPct": 32.0, "totalBytes": 33_396_781_056.0, "usedBytes": 10_686_969_938.0, "availableBytes": 22_709_811_200.0, "cachedBytes": 6_442_450_944.0, "freeBytes": 16_267_360_256.0, "swapUsedBytes": 2_147_483_648.0, "swapTotalBytes": 8_589_934_592.0, "swapFreeBytes": 6_442_450_944.0],
            "hardware": [
                "platform": ["virtualization": "Demo host", "chassisType": "Server", "sysVendor": "Sample system", "board": ["name": "Sample motherboard"], "bios": ["vendor": "Sample firmware", "version": "1.0"]],
                "cpu": ["model": "12th Gen Intel(R) Core(TM) i9-12900KF", "cores": ["present": 24, "online": 24], "temps": ["packageC": 42.0], "fans": [["label": "CPU fan", "rpm": 820]], "throttle": ["coreEvents": 0, "packageEvents": 0], "vulnerabilities": ["mitigated": 19, "total": 19], "faults": ["totalDumps": 0]],
                "memory": ["dimms": ["slots": 4, "populated": 2, "installedGb": 32], "ecc": ["firmwareType": "Not reported"]],
                "health": ["status": "sample", "findings": []]
            ],
            "memoryTotalBytes": 33_396_781_056.0,
            "memoryAvailableBytes": 22_709_811_200.0,
            "swapUsedBytes": 2_147_483_648.0,
            "swapTotalBytes": 8_589_934_592.0,
            "swapFreeBytes": 6_442_450_944.0,
            "network": ["iface": "enp8s0", "rxBps": 24_800_000.0, "txBps": 6_500_000.0, "totalBps": 31_300_000.0, "sampledAt": ISO8601DateFormatter().string(from: Date())]
        ]
        latestNetworkTest = ["downloadMbps": 1_180, "uploadMbps": 1_510, "pingMs": 3.7, "jitterMs": 0.1, "packetLossPct": 0.0, "testedAt": ISO8601DateFormatter().string(from: Date()), "serverName": "Demo location"]
        networkTestHistory = [
            ["downloadMbps": 1_180, "uploadMbps": 1_510, "pingMs": 3.7, "testedAt": "Today"],
            ["downloadMbps": 1_120, "uploadMbps": 1_480, "pingMs": 4.1, "testedAt": "Yesterday"]
        ]
        networkTestSchedule = ["enabled": true, "intervalHours": 1, "lastRunAt": "53 min ago", "nextRunAt": "In 7 min"]
        networkPerformanceError = nil
        hasLoadedNetworkPerformance = true
        cpuTrend = [12, 16, 14, 21, 18, 24, 17, 20, 18]
        memoryTrend = [28, 29, 30, 29, 31, 30, 32, 31, 32]
        swapTrend = [19, 21, 20, 22, 24, 23, 25, 24, 25]
        networkDownloadTrend = [19_000_000, 22_000_000, 17_000_000, 26_000_000, 24_800_000, 21_000_000, 29_000_000, 25_000_000]
        networkUploadTrend = [4_000_000, 5_500_000, 4_700_000, 7_200_000, 6_500_000, 5_800_000, 8_000_000, 6_500_000]
        telemetryUpdatedAt = Date()
        networkStatus = systemStatus?["network"] as? [String: Any]

        streamingSessions = [QuickboxStreamingSession(json: [
            "id": "demo-session-1", "serverType": "plex", "userName": "Demo User",
            "device": ["deviceName": "Living Room TV", "platform": "Plex for Apple TV", "ipAddress": "192.0.2.88"],
            "isPaused": false, "isPlaying": true,
            "mediaDetails": ["title": "The Silent Horizon", "type": "Movie", "year": 2025, "user": "Demo User", "device": "Living Room TV"],
            "progress": ["formattedPosition": "42:18", "formattedDuration": "1:52:40", "formattedRemaining": "1:10:22", "percentComplete": 37],
            "transcoding": ["isTranscoding": false], "originalMedia": ["bitrate": 8_200_000, "videoCodec": "HEVC", "videoWidth": 3840, "videoHeight": 2160, "audioCodec": "EAC3", "audioChannelLayout": "5.1", "audioLanguage": "English"],
            "playMethod": "DirectPlay", "geo": ["ipAddress": "192.0.2.88", "isPrivate": true]
        ], baseURL: demoURL)]
        streamingStats = QuickboxStreamingStats(json: ["activeSessions": 1, "pausedSessions": 0, "transcodingSessions": 0, "directPlaySessions": 1])
        latestArrivals = [
            QuickboxLatestArrival(json: ["id": "demo-movie-1", "title": "The Silent Horizon", "type": "Movie", "year": 2025, "serverType": "PLEX", "overview": "After a deep-space relay goes silent, a small rescue crew follows a faint signal beyond the edge of mapped space—and discovers a message that may change humanity's future.", "runtimeMinutes": 112, "addedAt": "2026-11-24T12:00:00Z", "premiereDate": "2025-10-15"], baseURL: demoURL),
            QuickboxLatestArrival(json: ["id": "demo-series-1", "title": "Northbound", "type": "Series", "year": 2025, "serverType": "JELLYFIN", "overview": "A remote northern town is forced to reckon with its past when a long-missing train arrives with no passengers and no explanation.", "seasonCount": 3, "episodeCount": 24, "addedAt": "2026-11-23T12:00:00Z", "premiereDate": "2025-09-20"], baseURL: demoURL),
            QuickboxLatestArrival(json: ["id": "demo-movie-2", "title": "City of Echoes", "type": "Movie", "year": 2024, "serverType": "EMBY", "overview": "A sound archivist restoring old city recordings begins to hear clues to a disappearance that was never officially reported.", "runtimeMinutes": 104, "addedAt": "2026-11-22T12:00:00Z", "premiereDate": "2024-08-05"], baseURL: demoURL),
            QuickboxLatestArrival(json: ["id": "demo-series-2", "title": "Signal Lost", "type": "Series", "year": 2025, "serverType": "PLEX", "overview": "When a mountain observatory loses contact with the outside world, its night-shift team finds a signal arriving from a place that should not exist.", "seasonCount": 1, "episodeCount": 8, "addedAt": "2026-11-21T12:00:00Z", "premiereDate": "2025-07-11"], baseURL: demoURL)
        ]
        whatsNewArrivals = latestArrivals
        streamingAnalyticsOverview = [
            "totalWatchTime": 482400,
            "sessionCount": 1148,
            "directPlayPercent": 64,
            "transcodePercent": 19
        ]
        streamingAnalyticsTopUsers = [
            ["userName": "Demo User", "watchTime": 28800],
            ["userName": "Family", "watchTime": 17400]
        ]
        streamingAnalyticsTopTitles = [
            ["title": "The Silent Horizon", "playCount": 12],
            ["title": "Northbound", "playCount": 8]
        ]
        streamingAnalyticsRecentPlays = [
            ["title": "The Silent Horizon", "userName": "Demo User", "playedAt": "Today"],
            ["title": "Northbound", "userName": "Family", "playedAt": "Yesterday"]
        ]
        streamingAnalyticsStreamTypes = ["types": [
            ["label": "Direct Play", "percent": 64],
            ["label": "Direct Stream", "percent": 18],
            ["label": "Transcode", "percent": 19]
        ]]
        streamingAnalyticsTimeSeries = ["series": (1...14).map { ["watchTime": Double((($0 * 19) % 47) + 10)] }]
        streamingAnalyticsUpdatedAt = Date()
        hasLoadedStreaming = true
        streamingUpdatedAt = Date()
        telemetryEventNames = ["cpu", "mem", "net"]
        logDiagnostic("Demo", "Opened the local sample dashboard; no server connection was made")
        publishWidgetSnapshot(forceTimelineReload: true)
    }

    private func isCurrentConnection(_ id: UUID) -> Bool {
        id == connectionID && !Task.isCancelled
    }

    func refresh(afterService: Bool = false) async {
        guard let serverURL, applicationsRequestID == nil || afterService else { return }
        let requestID = UUID()
        applicationsRequestID = requestID
        isLoading = true
        defer {
            if applicationsRequestID == requestID {
                applicationsRequestID = nil
                isLoading = false
            }
        }

        let api = QuickboxAPI(baseURL: serverURL, csrfTokenStore: csrfTokenStore)
        async let branding = api.fetchBrandingLogo()
        async let inventory = fetchInventory(for: serverURL)
        do {
            let loadedApps = try await api.fetchApps()
            guard applicationsRequestID == requestID, !Task.isCancelled else { return }
            apps = loadedApps
            serviceUnavailableAppIDs = []
            errorMessage = nil
            logDiagnostic("Applications", "Refresh succeeded; \(apps.count) app entries")

            let (logo, details) = await (branding, inventory)
            guard applicationsRequestID == requestID, !Task.isCancelled else { return }
            logoURL = logo
            if let name = Self.displayName(from: details), name != serverName {
                serverName = name
                publishWidgetSnapshot(forceTimelineReload: true)
            }
        } catch {
            guard applicationsRequestID == requestID, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            logDiagnostic("Applications", diagnosticMessage(for: error), level: "error")
            if (error as? QuickboxError)?.statusCode == 401 {
                disconnect()
                errorMessage = error.localizedDescription
            }
        }
    }

    private func fetchInventory(for serverURL: URL) async -> [String: Any]? {
        guard let key = APIKeychain.readKey(for: serverURL) else { return nil }
        return try? await QuickboxAPI(baseURL: serverURL, readAPIKey: key).fetchObject(path: "/api/system/inventory")
    }

    func refreshStreaming(forceWidgetReload: Bool = true) async {
        guard let serverURL, !isRefreshingStreaming, !Task.isCancelled else { return }
        let currentConnection = connectionID
        isRefreshingStreaming = true
        defer { if currentConnection == connectionID { isRefreshingStreaming = false } }
        let api = QuickboxAPI(baseURL: serverURL)
        var failures: [String] = []
        var receivedData = false

        async let sessions = api.fetchStreamingSessions()
        async let library = api.fetchStreamingLibrary()
        async let arrivals = api.fetchLatestArrivals()

        do {
            let response = try await sessions
            guard isCurrentConnection(currentConnection) else { return }
            streamingSessions = response.sessions
            streamingStats = response.stats
            receivedData = true
            if response.enabled == false {
                failures.append("Streaming is disabled in QuickBox.")
            }
            logDiagnostic("Streaming", "GET /api/streaming/sessions succeeded; \(response.sessions.count) active sessions")
        } catch {
            guard isCurrentConnection(currentConnection) else { return }
            let message = diagnosticMessage(for: error)
            failures.append("Sessions: \(message)")
            logDiagnostic("Streaming", "GET /api/streaming/sessions failed: \(message)", level: "error")
        }

        do {
            let libraryData = try await library
            guard isCurrentConnection(currentConnection) else { return }
            whatsNewArrivals = libraryData.whatsNew
            receivedData = true
            do {
                let latest = try await arrivals
                guard isCurrentConnection(currentConnection) else { return }
                let metadata = libraryData.recentlyAdded + libraryData.whatsNew
                let enrichedArrivals = latest.map { arrival in
                    guard let series = api.matchingSeries(for: arrival, in: metadata) else { return arrival }
                    return arrival.addingParentSeries(series)
                }
                var seenIDs = Set(enrichedArrivals.map(\.id))
                let missingLibraryItems = libraryData.recentlyAdded.filter { seenIDs.insert($0.id).inserted }
                latestArrivals = enrichedArrivals + missingLibraryItems
                logDiagnostic("Streaming", "Combined latest-arrivals with library results; \(enrichedArrivals.count) latest and \(missingLibraryItems.count) additional recent items, \(whatsNewArrivals.count) new items")
            } catch {
                guard isCurrentConnection(currentConnection) else { return }
                latestArrivals = libraryData.recentlyAdded
                logDiagnostic("Streaming", "GET /api/streaming/latest-arrivals failed; using library order as fallback: \(diagnosticMessage(for: error))")
            }
        } catch {
            guard isCurrentConnection(currentConnection) else { return }
            do {
                let latest = try await arrivals
                guard isCurrentConnection(currentConnection) else { return }
                latestArrivals = latest
                whatsNewArrivals = latest.filter { $0.premiereDate != nil }
                receivedData = true
                logDiagnostic("Streaming", "GET /api/streaming/library unavailable; fell back to /api/streaming/latest-arrivals")
            } catch {
                guard isCurrentConnection(currentConnection) else { return }
                let message = diagnosticMessage(for: error)
                failures.append("Recently added: \(message)")
                logDiagnostic("Streaming", "GET /api/streaming/library and latest-arrivals failed: \(message)", level: "error")
            }
        }

        streamingError = failures.isEmpty ? nil : failures.joined(separator: " ")
        if receivedData {
            hasLoadedStreaming = true
            streamingUpdatedAt = Date()
            publishWidgetSnapshot(forceTimelineReload: forceWidgetReload)
        }
    }

    func refreshStreamingAnalytics() async {
        guard let serverURL, !isRefreshingAnalytics, !Task.isCancelled else { return }
        let currentConnection = connectionID
        let api = QuickboxAPI(baseURL: serverURL, readAPIKey: APIKeychain.readKey(for: serverURL))
        isRefreshingAnalytics = true
        defer { if currentConnection == connectionID { isRefreshingAnalytics = false } }

        async let overview = try? await api.fetchObject(path: "/api/streaming/analytics/overview")
        async let users = try? await api.fetchObject(path: "/api/streaming/analytics/top-users")
        async let titles = try? await api.fetchObject(path: "/api/streaming/analytics/top-titles")
        async let types = try? await api.fetchObject(path: "/api/streaming/analytics/stream-types")
        async let trend = try? await api.fetchObject(path: "/api/streaming/analytics/time-series")
        async let recent = try? await api.fetchObject(path: "/api/streaming/analytics/recent")
        let (overviewResult, usersResult, titlesResult, typesResult, trendResult, recentResult) = await (overview, users, titles, types, trend, recent)
        guard isCurrentConnection(currentConnection) else { return }

        if let overviewResult { streamingAnalyticsOverview = overviewResult }
        if let usersResult {
            streamingAnalyticsTopUsers = DashboardView.AnalyticsPayload.rows(usersResult, keys: ["users", "topUsers", "rows", "items", "data"])
        }
        if let titlesResult {
            streamingAnalyticsTopTitles = DashboardView.AnalyticsPayload.rows(titlesResult, keys: ["titles", "topTitles", "rows", "items", "data"])
        }
        if let typesResult { streamingAnalyticsStreamTypes = typesResult }
        if let trendResult { streamingAnalyticsTimeSeries = trendResult }
        if let recentResult {
            streamingAnalyticsRecentPlays = DashboardView.AnalyticsPayload.rows(recentResult, keys: ["recent", "plays", "sessions", "rows", "items", "data"])
        }

        let succeeded = [overviewResult, usersResult, titlesResult, typesResult, trendResult, recentResult].contains { $0 != nil }
        streamingAnalyticsError = succeeded ? nil : "Could not load analytics. Check that Watch Analytics is enabled and your read API key has access."
        if succeeded { streamingAnalyticsUpdatedAt = Date() }
        logDiagnostic("Streaming", succeeded ? "Watch analytics refreshed" : "Watch analytics endpoints were unavailable", level: succeeded ? "info" : "warning")
    }

    private static func displayName(from object: [String: Any]?) -> String? {
        guard let object else { return nil }
        for key in ["serverName", "hostname", "hostName", "nodeName"] {
            if let value = findString(key: key, in: object), !value.isEmpty { return value }
        }
        return nil
    }

    private static func findString(key: String, in object: [String: Any], depth: Int = 0) -> String? {
        guard depth < 5 else { return nil }
        if let value = object.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value as? String,
           !value.isEmpty { return value }
        for value in object.values {
            if let nested = value as? [String: Any], let found = findString(key: key, in: nested, depth: depth + 1) { return found }
            if let rows = value as? [[String: Any]] {
                for row in rows {
                    if let found = findString(key: key, in: row, depth: depth + 1) { return found }
                }
            }
        }
        return nil
    }

    func refreshSystem() async {
        guard let serverURL, !isRefreshingSystem, !Task.isCancelled else { return }
        guard let key = APIKeychain.readKey(for: serverURL) else {
            systemError = "Add your QuickBox read API key in Settings to view system information."
            return
        }
        let currentConnection = connectionID
        let currentReadSettings = readSettingsID
        isRefreshingSystem = true
        defer {
            if currentConnection == connectionID && currentReadSettings == readSettingsID { isRefreshingSystem = false }
        }
        systemError = nil
        systemNotice = nil
        logDiagnostic("System", "Refreshing system status, inventory, and version")
        do {
            let api = QuickboxAPI(baseURL: serverURL, readAPIKey: key)
            let status = try await api.fetchObject(path: "/api/system/status")
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            systemStatus = status
            logDiagnostic("System", "GET /api/system/status succeeded")

            async let inventory = try? await api.fetchObject(path: "/api/system/inventory")
            async let metadata = try? await api.fetchObject(path: "/api/system/meta")
            async let upstreamVersion = try? await api.fetchObject(path: "/api/version/upstream")

            let inventoryResult = await inventory
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            systemInventory = inventoryResult
            serverName = Self.displayName(from: inventoryResult) ?? Self.displayName(from: status)
            logDiagnostic("System", inventoryResult == nil ? "GET /api/system/inventory failed or was unavailable" : "GET /api/system/inventory succeeded", level: inventoryResult == nil ? "warning" : "info")

            let metaResult = await metadata
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            systemMeta = metaResult
            logDiagnostic("System", metaResult == nil ? "GET /api/system/meta failed or was unavailable" : "GET /api/system/meta succeeded", level: metaResult == nil ? "warning" : "info")

            let versionResult = await upstreamVersion
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            versionInfo = versionResult
            logDiagnostic("System", versionResult == nil ? "GET /api/version/upstream failed or was unavailable" : "GET /api/version/upstream succeeded", level: versionResult == nil ? "warning" : "info")
            publishWidgetSnapshot(forceTimelineReload: true)
        } catch {
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            systemError = error.localizedDescription
            logDiagnostic("System", diagnosticMessage(for: error), level: "error")
            if (error as? QuickboxError)?.statusCode == 401 {
                disconnect()
                errorMessage = error.localizedDescription
            }
        }
    }

    func showTelemetry(on page: DashboardPage) {
        telemetryPage = page
        startTelemetry()
    }

    func hideTelemetry(on page: DashboardPage) {
        guard telemetryPage == page else { return }
        telemetryPage = nil
        stopTelemetry()
    }

    private func startTelemetry() {
        guard telemetryPage != nil, telemetryTask == nil,
              let serverURL, APIKeychain.readKey(for: serverURL) != nil else { return }
        telemetryError = nil
        telemetryEventNames = []
        let streamID = UUID()
        telemetryStreamID = streamID
        var receivedCPU = false
        var receivedMemory = false
        // The telemetry stream is an admin endpoint. Use the admin session established
        // by /api/auth/login instead of sending the read-only API key.
        let api = QuickboxAPI(baseURL: serverURL)
        logDiagnostic("Telemetry", "Opening /api/system/telemetry/stream with the signed-in session")
        let consume: @MainActor (String, [String: Any]) -> Void = { [weak self] event, payload in
            guard let self, self.telemetryStreamID == streamID, !Task.isCancelled else { return }
            let eventName = event.lowercased()
            if eventName == "connected" {
                self.logDiagnostic("Telemetry", "Connected (HTTP \(payload["httpStatus"] ?? "unknown"), \(payload["contentType"] ?? "unknown"))")
                return
            }
            if !self.telemetryEventNames.contains(eventName) {
                self.telemetryEventNames.append(eventName)
                self.logDiagnostic("Telemetry", "Received SSE event: \(eventName)")
            }
            if eventName == "error" {
                self.telemetryError = payload["message"] as? String ?? payload["error"] as? String ?? "QuickBox reported a telemetry stream error."
                self.logDiagnostic("Telemetry", "Server sent a telemetry error event", level: "error")
                return
            }
            switch eventName {
            case "hello": self.mergeTelemetry(payload, under: "hello")
            case "cpu":
                receivedCPU = true
                self.appendTrend(self.findTelemetryNumber(in: payload, keys: ["pct", "cpuPercent", "usagePercent", "utilization"]), to: &self.cpuTrend)
                self.mergeTelemetry(payload, under: "cpu")
            case "mem", "memory":
                receivedMemory = true
                self.appendTrend(self.findTelemetryNumber(in: payload, keys: ["usedPct", "memoryPercent", "usagePercent", "utilization"]), to: &self.memoryTrend)
                if let used = self.findTelemetryNumber(in: payload, keys: ["swapUsedBytes"]),
                   let total = self.findTelemetryNumber(in: payload, keys: ["swapTotalBytes"]), total > 0 {
                    self.appendTrend(used / total * 100, to: &self.swapTrend)
                }
                self.mergeTelemetry(payload, under: "memory")
            case "net", "network":
                self.appendTrend(self.findTelemetryNumber(in: payload, keys: ["rxBps", "receiveBps", "downloadBps"]), to: &self.networkDownloadTrend)
                self.appendTrend(self.findTelemetryNumber(in: payload, keys: ["txBps", "transmitBps", "uploadBps"]), to: &self.networkUploadTrend)
                self.networkStatus = payload
                self.mergeTelemetry(payload, under: "network")
            case "hardware":
                var inventory = self.systemInventory ?? [:]
                inventory.merge(payload) { _, newValue in newValue }
                self.systemInventory = inventory
                self.mergeTelemetry(payload, under: "hardware")
            default: self.mergeTelemetry(payload, under: event)
            }
        }
        telemetryTask = Task { [weak self] in
            let detailedStream = Task {
                try await api.streamTelemetry(path: "/api/system/telemetry/stream", onEvent: consume)
            }
            defer {
                if let self, self.telemetryStreamID == streamID {
                    self.telemetryTask = nil
                    self.telemetryStreamID = nil
                }
            }

            do {
                try await withTaskCancellationHandler {
                    try await Task.sleep(for: .seconds(8))
                    if receivedCPU && receivedMemory {
                        try await detailedStream.value
                    } else {
                        self?.logDiagnostic("Telemetry", "No CPU and memory samples arrived in the first 8 seconds; switching to the live endpoint", level: "warning")
                        detailedStream.cancel()
                        _ = try? await detailedStream.value
                        try Task.checkCancellation()
                        try await api.streamTelemetry(path: "/api/system/telemetry/live", onEvent: consume)
                    }
                } onCancel: {
                    detailedStream.cancel()
                }
            } catch {
                guard !Task.isCancelled, let self, self.telemetryStreamID == streamID else { return }
                self.telemetryError = error.localizedDescription
                self.logDiagnostic("Telemetry", self.diagnosticMessage(for: error), level: "error")
            }
        }
    }

    private func stopTelemetry() {
        if telemetryTask != nil { logDiagnostic("Telemetry", "Live telemetry stream stopped") }
        telemetryStreamID = nil
        telemetryTask?.cancel()
        telemetryTask = nil
    }

    private func mergeTelemetry(_ payload: [String: Any], under event: String) {
        var combined = telemetryData ?? [:]
        var section = combined[event] as? [String: Any] ?? [:]
        section.merge(payload) { _, newValue in newValue }
        combined[event] = section
        telemetryData = combined
        telemetryUpdatedAt = Date()
        publishWidgetSnapshot()
    }

    private func publishWidgetSnapshot(forceTimelineReload: Bool = false) {
        let now = Date()
        if isConnected, !isDemoMode, let serverURL {
            if widgetDefaults?.string(forKey: QADWidgetSnapshot.serverURLKey) != serverURL.absoluteString {
                widgetDefaults?.set(serverURL.absoluteString, forKey: QADWidgetSnapshot.serverURLKey)
            }
            lastWidgetSessionCookie = APIKeychain.syncWidgetSessionCookie(for: serverURL, previous: lastWidgetSessionCookie)
        } else {
            widgetDefaults?.removeObject(forKey: QADWidgetSnapshot.serverURLKey)
            if let serverURL { APIKeychain.removeWidgetSessionCookie(for: serverURL) }
            lastWidgetSessionCookie = nil
        }
        let cpu = widgetNumber(in: telemetryData?["cpu"], keys: ["pct", "cpuPercent", "usagePercent", "utilization"])
        let memory = widgetNumber(in: telemetryData?["memory"], keys: ["usedPct", "memoryPercent", "usagePercent", "utilization"])
        let latestNetwork: Any? = telemetryData?["network"] ?? networkStatus
        let receiveBps = widgetNumber(in: latestNetwork, keys: ["rxBps", "receiveBps", "downloadBps"])
        let transmitBps = widgetNumber(in: latestNetwork, keys: ["txBps", "transmitBps", "uploadBps"])
        let downloadMbps = receiveBps.map { $0 * 8 / 1_000_000 }
            ?? widgetNumber(in: latestNetwork, keys: ["downloadMbps", "rxMbps"])
        let uploadMbps = transmitBps.map { $0 * 8 / 1_000_000 }
            ?? widgetNumber(in: latestNetwork, keys: ["uploadMbps", "txMbps"])
        let version = widgetString(in: [systemMeta, systemStatus, versionInfo], keys: ["installedVersion", "quickboxVersion", "currentVersion"])
        let title = streamingSessions.first(where: { $0.isPlaying && !$0.isPaused })?.title
        let snapshot = QADWidgetSnapshot(
            updatedAt: now,
            serverName: serverName ?? (serverHost.isEmpty ? "QAD" : serverHost),
            isConnected: isConnected,
            isDemo: isDemoMode,
            quickBoxVersion: version,
            cpuPercent: cpu,
            memoryPercent: memory,
            rootDiskPercent: widgetRootDiskPercent(),
            activeStreams: streamingSessions.filter { $0.isPlaying && !$0.isPaused }.count,
            nowPlayingTitle: title,
            downloadMbps: downloadMbps,
            uploadMbps: uploadMbps
        )

        guard let defaults = widgetDefaults,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: QADWidgetSnapshot.storageKey)
        if forceTimelineReload || now.timeIntervalSince(lastWidgetTimelineReloadAt) >= 5 * 60 {
            WidgetCenter.shared.reloadAllTimelines()
            lastWidgetTimelineReloadAt = now
        }
    }

    private func widgetNumber(in value: Any?, keys: [String]) -> Double? {
        guard let value else { return nil }
        let wanted = Set(keys.map { $0.lowercased() })
        if let dictionary = value as? [String: Any] {
            for (key, raw) in dictionary where wanted.contains(key.lowercased()) {
                if let number = raw as? NSNumber { return number.doubleValue }
                if let text = raw as? String, let number = Double(text) { return number }
            }
            for child in dictionary.values {
                if let found = widgetNumber(in: child, keys: keys) { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = widgetNumber(in: child, keys: keys) { return found }
            }
        }
        return nil
    }

    private func widgetString(in roots: [Any?], keys: [String]) -> String? {
        let wanted = Set(keys.map { $0.lowercased() })
        for root in roots.compactMap({ $0 }) {
            if let value = widgetFindString(in: root, keys: wanted) { return value }
        }
        return nil
    }

    private func widgetFindString(in value: Any, keys: Set<String>) -> String? {
        if let dictionary = value as? [String: Any] {
            for (key, raw) in dictionary where keys.contains(key.lowercased()) {
                if let text = raw as? String, !text.isEmpty { return text }
            }
            for child in dictionary.values {
                if let found = widgetFindString(in: child, keys: keys) { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = widgetFindString(in: child, keys: keys) { return found }
            }
        }
        return nil
    }

    private func widgetRootDiskPercent() -> Double? {
        func findRootMount(_ value: Any) -> [String: Any]? {
            if let dictionary = value as? [String: Any] {
                for (key, child) in dictionary where key.lowercased() == "mounts" {
                    if let rows = child as? [[String: Any]], let root = rows.first(where: {
                        (($0["mount_point"] as? String) ?? ($0["mountPoint"] as? String)) == "/"
                    }) { return root }
                }
                for child in dictionary.values {
                    if let found = findRootMount(child) { return found }
                }
            } else if let array = value as? [Any] {
                for child in array {
                    if let found = findRootMount(child) { return found }
                }
            }
            return nil
        }

        guard let mount = systemStatus.flatMap(findRootMount),
              let usedText = mount["used"] as? String,
              let totalText = mount["total"] as? String,
              let used = widgetDiskQuantity(usedText),
              let total = widgetDiskQuantity(totalText), total > 0 else { return nil }
        return min(max(used / total * 100, 0), 100)
    }

    private func widgetDiskQuantity(_ text: String) -> Double? {
        let scanner = Scanner(string: text)
        guard let value = scanner.scanDouble() else { return nil }
        let unit = text.drop(while: { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }).uppercased()
        let power: Double = unit.hasPrefix("TB") ? 4 : unit.hasPrefix("GB") ? 3 : unit.hasPrefix("MB") ? 2 : unit.hasPrefix("KB") ? 1 : 0
        return value * pow(1024, power)
    }

    private func clearTrends() {
        cpuTrend = []
        memoryTrend = []
        swapTrend = []
        networkDownloadTrend = []
        networkUploadTrend = []
    }

    private func appendTrend(_ value: Double?, to values: inout [Double]) {
        guard let value, value.isFinite else { return }
        values.append(value)
        if values.count > 36 { values.removeFirst(values.count - 36) }
    }

    private func findTelemetryNumber(in object: Any, keys: [String]) -> Double? {
        let wanted = Set(keys.map { $0.lowercased().filter(\.isLetter) })
        if let dictionary = object as? [String: Any] {
            for (key, value) in dictionary where wanted.contains(key.lowercased().filter(\.isLetter)) {
                if let number = value as? NSNumber { return number.doubleValue }
                if let text = value as? String, let number = Double(text) { return number }
            }
            for value in dictionary.values {
                if let found = findTelemetryNumber(in: value, keys: keys) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = findTelemetryNumber(in: value, keys: keys) { return found }
            }
        }
        return nil
    }

    func refreshNetwork() async {
        guard let serverURL, !networkRefreshInProgress, !Task.isCancelled else { return }
        guard let key = APIKeychain.readKey(for: serverURL) else {
            networkError = "Add your QuickBox read API key in Settings to view network data."
            return
        }
        let currentConnection = connectionID
        let currentReadSettings = readSettingsID
        networkRefreshInProgress = true
        defer {
            if currentConnection == connectionID && currentReadSettings == readSettingsID { networkRefreshInProgress = false }
        }
        logDiagnostic("Network", "Refreshing network details")
        let api = QuickboxAPI(baseURL: serverURL, readAPIKey: key)
        do {
            let status = try await api.fetchObject(path: "/api/system/status")
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            guard let network = status.first(where: { $0.key.caseInsensitiveCompare("network") == .orderedSame })?.value as? [String: Any] else {
                throw QuickboxError.message("The system status response did not include network interface details.")
            }
            systemStatus = status
            networkStatus = network
            networkError = nil
            logDiagnostic("Network", "Network details loaded from /api/system/status")
            await refreshNetworkPerformance(using: api)
        } catch {
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            networkError = error.localizedDescription
            logDiagnostic("Network", diagnosticMessage(for: error), level: "error")
            if (error as? QuickboxError)?.statusCode == 401 {
                disconnect()
                errorMessage = error.localizedDescription
            }
        }
    }

    func refreshNetworkPerformance() async {
        guard !isDemoMode, let serverURL else { return }
        guard let key = APIKeychain.readKey(for: serverURL) else {
            networkPerformanceError = "Add your QuickBox read API key in Settings to view speed-test results."
            hasLoadedNetworkPerformance = true
            return
        }
        await refreshNetworkPerformance(using: QuickboxAPI(baseURL: serverURL, readAPIKey: key))
    }

    private func refreshNetworkPerformance(using api: QuickboxAPI) async {
        guard !isRefreshingNetworkPerformance, !Task.isCancelled else { return }
        let currentConnection = connectionID
        let currentReadSettings = readSettingsID
        isRefreshingNetworkPerformance = true
        defer {
            if currentConnection == connectionID && currentReadSettings == readSettingsID { isRefreshingNetworkPerformance = false }
        }
        networkPerformanceError = nil
        var failures: [String] = []

        async let latestResponse = api.fetchObject(path: "/api/network/results/latest")
        async let historyResponse = api.fetchObject(path: "/api/admin/network/results?range=7d&limit=50")
        async let scheduleResponse = api.fetchObject(path: "/api/admin/network/schedule")

        do {
            let latest = try await latestResponse
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            if latest["data"] is NSNull {
                latestNetworkTest = nil
            } else {
                latestNetworkTest = (latest["result"] as? [String: Any])
                    ?? (latest["latest"] as? [String: Any])
                    ?? (latest["test"] as? [String: Any])
                    ?? latest
            }
            logDiagnostic("Network performance", "Latest speed-test result loaded")
        } catch {
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            failures.append("Latest result: \(error.localizedDescription)")
            logDiagnostic("Network performance", diagnosticMessage(for: error), level: "warning")
        }

        do {
            let history = try await historyResponse
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            networkTestHistory = (history["results"] as? [[String: Any]])
                ?? (history["items"] as? [[String: Any]])
                ?? (history["rows"] as? [[String: Any]])
                ?? (history["history"] as? [[String: Any]])
                ?? []
            logDiagnostic("Network performance", "Loaded \(networkTestHistory.count) speed-test history entries")
        } catch {
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            failures.append("History: \(error.localizedDescription)")
            logDiagnostic("Network performance", diagnosticMessage(for: error), level: "warning")
        }

        do {
            let schedule = try await scheduleResponse
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            networkTestSchedule = schedule["schedule"] as? [String: Any] ?? schedule
            logDiagnostic("Network performance", "Read scheduled speed-test settings")
        } catch {
            guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
            failures.append("Schedule: \(error.localizedDescription)")
            logDiagnostic("Network performance", diagnosticMessage(for: error), level: "warning")
        }

        networkPerformanceError = failures.isEmpty ? nil : failures.joined(separator: " · ")
        hasLoadedNetworkPerformance = true
        publishWidgetSnapshot(forceTimelineReload: true)
    }

    func saveReadAPIKey(_ key: String?) {
        guard let serverURL else {
            hasReadAPIKey = false
            logDiagnostic("Settings", "Could not save read API key because no server is selected", level: "error")
            return
        }
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty {
            let status = APIKeychain.saveReadKey(trimmed, for: serverURL)
            readAPIKeySaveStatus = status
            // saveReadKey performs its own read-back verification. A second
            // immediate query here can report a false negative on iPadOS even
            // though Keychain has successfully stored the item.
            hasReadAPIKey = status == errSecSuccess
            logDiagnostic(
                "Settings",
                hasReadAPIKey ? "Read API key saved and verified in Keychain" : "Read API key Keychain save failed (status \(status))",
                level: hasReadAPIKey ? "info" : "error"
            )
        } else {
            APIKeychain.remove(for: serverURL)
            hasReadAPIKey = false
            readAPIKeySaveStatus = nil
            logDiagnostic("Settings", "Read API key removed from Keychain", level: "warning")
        }
        readSettingsID = UUID()
        isRefreshingSystem = false
        networkRefreshInProgress = false
        isRefreshingNetworkPerformance = false
        systemStatus = nil
        systemInventory = nil
        systemMeta = nil
        versionInfo = nil
        telemetryData = nil
        cpuTrend = []
        stopTelemetry()
        networkStatus = nil
        systemError = nil
        networkError = nil
        systemNotice = nil
        publishWidgetSnapshot(forceTimelineReload: true)
        if hasReadAPIKey {
            startTelemetry()
            let currentConnection = connectionID
            let currentReadSettings = readSettingsID
            Task {
                await refreshSystem()
                guard isCurrentConnection(currentConnection), currentReadSettings == readSettingsID else { return }
                await refreshNetwork()
            }
        }
    }

    func refreshReadAPIKeyStatus() {
        hasReadAPIKey = serverURL.map { APIKeychain.readKey(for: $0) != nil } ?? false
    }

    func perform(_ action: ServiceAction, on app: QuickboxApp) async {
        guard !isDemoMode else { return }
        guard !app.isBuiltInDashboardModule else {
            errorMessage = "Web Console is built into QuickBox. Enable or disable it in QuickBox Settings, then open it from System > Web Console."
            return
        }
        guard !app.isWireGuard else {
            errorMessage = "WireGuard is managed through QuickBox VPN Control. Use that panel to manage the VPN configuration, peers, and app routing."
            return
        }
        guard let serverURL else { return }
        let currentConnection = connectionID
        do {
            let api = QuickboxAPI(baseURL: serverURL, csrfTokenStore: csrfTokenStore)
            if csrfTokenStore.token == nil {
                _ = await api.fetchBrandingLogo()
            }
            guard isCurrentConnection(currentConnection) else { return }
            if userID == nil {
                let fetchedUserID = try await api.fetchCurrentUserID()
                guard isCurrentConnection(currentConnection) else { return }
                userID = fetchedUserID
            }
            guard let userID else {
                errorMessage = "QuickBox did not provide a numeric user ID for this service action. Sign out and back in, then retry."
                return
            }
            try await api.service(appID: app.id, action: action, userID: userID)
            try await Task.sleep(for: .seconds(1))
            guard isCurrentConnection(currentConnection) else { return }
            await refresh(afterService: true)
        } catch {
            guard isCurrentConnection(currentConnection) else { return }
            if app.isBuiltInDashboardModule {
                errorMessage = "Web Console is built into QuickBox and is not controlled as a per-user service. Manage it in QuickBox Settings."
                logDiagnostic("Applications", "Web Console is a built-in QuickBox module, not a user-installed service", level: "warning")
            } else if case let QuickboxError.http(_, body) = error,
               body?.contains("APP_NOT_INSTALLED") == true {
                serviceUnavailableAppIDs.insert(app.id)
                errorMessage = "QuickBox reports \(app.label) is not installed for the signed-in user, so its service cannot be started here."
                logDiagnostic("Applications", "Service action unavailable: \(app.id) is not installed for the signed-in user", level: "warning")
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resetConnectionRefreshes() {
        connectionID = UUID()
        csrfTokenStore = QuickboxCSRFTokenStore()
        lastWidgetSessionCookie = nil
        telemetryPage = nil
        stopTelemetry()
        applicationsRequestID = nil
        isLoading = false
        isRefreshingSystem = false
        isRefreshingStreaming = false
        isRefreshingAnalytics = false
        networkRefreshInProgress = false
        isRefreshingNetworkPerformance = false
        streamingAnalyticsOverview = nil
        streamingAnalyticsTopUsers = []
        streamingAnalyticsTopTitles = []
        streamingAnalyticsRecentPlays = []
        streamingAnalyticsStreamTypes = nil
        streamingAnalyticsTimeSeries = nil
        streamingAnalyticsError = nil
        streamingAnalyticsUpdatedAt = nil
        latestNetworkTest = nil
        networkTestHistory = []
        networkTestSchedule = nil
        networkPerformanceError = nil
        hasLoadedNetworkPerformance = false
    }

    func disconnect() {
        resetConnectionRefreshes()
        if let serverURL {
            if let cookies = HTTPCookieStorage.shared.cookies(for: serverURL) {
                cookies.forEach(HTTPCookieStorage.shared.deleteCookie)
            }
            APIKeychain.removeWidgetSessionCookie(for: serverURL)
        }
        widgetDefaults?.removeObject(forKey: QADWidgetSnapshot.serverURLKey)
        serverURL = nil
        userID = nil
        serviceUnavailableAppIDs = []
        isDemoMode = false
        apps = []
        serverHost = ""
        serverName = nil
        streamingSessions = []
        streamingStats = nil
        latestArrivals = []
        whatsNewArrivals = []
        streamingError = nil
        hasLoadedStreaming = false
        isRefreshingStreaming = false
        systemStatus = nil
        systemInventory = nil
        systemMeta = nil
        versionInfo = nil
        telemetryData = nil
        clearTrends()
        telemetryUpdatedAt = nil
        streamingUpdatedAt = nil
        telemetryEventNames = []
        telemetryError = nil
        networkStatus = nil
        systemError = nil
        networkError = nil
        systemNotice = nil
        logoURL = nil
        hasReadAPIKey = false
        isConnected = false
        errorMessage = nil
        publishWidgetSnapshot(forceTimelineReload: true)
    }
}

private struct QuickboxApp: Identifiable {
    let id: String
    let label: String
    let active: Bool
    let failed: Bool
    let version: String?
    let updateAvailable: Bool
    let availableVersion: String?
    let webURL: String?
    let serverBaseURL: URL
    let port: String
    let apiURL: String?
    let apiKey: String?

    init?(json: [String: Any], baseURL: URL) {
        guard let id = json["appId"] as? String ?? json["id"] as? String else { return nil }
        self.id = id
        self.label = json["label"] as? String ?? json["name"] as? String ?? id.capitalized
        self.active = json["active"] as? Bool ?? json["running"] as? Bool ?? false
        self.failed = json["failed"] as? Bool ?? false
        self.version = json["version"] as? String
        let updateInfo = json["update"] as? [String: Any]
            ?? json["updates"] as? [String: Any]
            ?? json["updateInfo"] as? [String: Any]
            ?? [:]
        let available = Self.firstBool(in: [json, updateInfo], keys: ["updateAvailable", "hasUpdate", "isUpdateAvailable", "available"])
        let currentVersion = Self.firstString(in: [json, updateInfo], keys: ["installedVersion", "currentVersion", "version"])
        let nextVersion = Self.firstString(in: [json, updateInfo], keys: ["availableVersion", "latestVersion", "updateVersion", "targetVersion"])
        self.availableVersion = nextVersion
        self.updateAvailable = available ?? (currentVersion != nil && nextVersion != nil && currentVersion != nextVersion)
        let presentation = json["presentation"] as? [String: Any] ?? [:]
        let apiInfo = json["api"] as? [String: Any]
            ?? json["apiInfo"] as? [String: Any]
            ?? json["apiDetails"] as? [String: Any]
            ?? [:]
        let launchURL = json["url"] as? String
            ?? json["webUrl"] as? String
            ?? json["accessUrl"] as? String
            ?? json["launchUrl"] as? String
            ?? json["launchURL"] as? String
            ?? presentation["url"] as? String
            ?? presentation["webUrl"] as? String
        self.webURL = launchURL.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL.absoluteString }
        self.serverBaseURL = baseURL

        let apiURLString = Self.firstString(in: [json, apiInfo, presentation], keys: ["apiUrl", "apiURL", "apiBaseUrl", "apiBaseURL", "apiEndpoint"])
        self.apiURL = apiURLString.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL.absoluteString }

        let reportedPort = Self.firstString(in: [json, apiInfo, presentation], keys: ["port", "webPort", "httpPort", "listenPort"])
            ?? Self.firstNumberString(in: [json, apiInfo, presentation], keys: ["port", "webPort", "httpPort", "listenPort"])
        let resolvedAppURL = self.webURL.flatMap(URL.init(string:)) ?? baseURL
        self.port = reportedPort ?? String(resolvedAppURL.port ?? (resolvedAppURL.scheme?.lowercased() == "http" ? 80 : 443))

        self.apiKey = Self.firstString(in: [json, apiInfo], keys: ["apiKey", "api_key", "apiToken", "api_token", "apiSecret", "api_secret"])
            ?? Self.firstString(in: [apiInfo], keys: ["key", "token", "secret"])
    }

    var webLink: URL? { webURL.flatMap { URL(string: $0) } }
    var isWireGuard: Bool {
        id.lowercased().filter { $0.isLetter || $0.isNumber } == "wireguard"
    }
    var isWSDashboard: Bool {
        id.lowercased().filter { $0.isLetter || $0.isNumber } == "wsdashboard"
    }
    var isPlex: Bool {
        id.lowercased().filter { $0.isLetter || $0.isNumber } == "plex"
    }
    var controlPanelHint: String? {
        if isBuiltInDashboardModule { return "Built-in · manage in QuickBox" }
        if isWireGuard { return "Managed in VPN Control" }
        return nil
    }
    var isBuiltInDashboardModule: Bool {
        id.lowercased().filter { $0.isLetter || $0.isNumber } == "webconsole"
    }
    var isQuickboxManaged: Bool {
        let normalizedID = id.lowercased().filter { $0.isLetter || $0.isNumber }
        return isBuiltInDashboardModule || isWireGuard || normalizedID == "letsencrypt" || normalizedID == "lecert"
    }

    private static func firstBool(in dictionaries: [[String: Any]], keys: [String]) -> Bool? {
        for dictionary in dictionaries {
            for key in keys {
                if let value = dictionary[key] as? Bool { return value }
                if let value = dictionary[key] as? NSNumber { return value.boolValue }
            }
        }
        return nil
    }

    private static func firstString(in dictionaries: [[String: Any]], keys: [String]) -> String? {
        for dictionary in dictionaries {
            for key in keys {
                if let value = dictionary[key] as? String, !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func firstNumberString(in dictionaries: [[String: Any]], keys: [String]) -> String? {
        for dictionary in dictionaries {
            for key in keys {
                if let value = dictionary[key] as? NSNumber { return value.stringValue }
            }
        }
        return nil
    }
}

private struct QuickboxStreamingStats {
    let activeSessions: Int
    let pausedSessions: Int
    let transcodingSessions: Int
    let directPlaySessions: Int

    init(json: [String: Any]) {
        activeSessions = Self.integer(json["activeSessions"])
        pausedSessions = Self.integer(json["pausedSessions"])
        transcodingSessions = Self.integer(json["transcodingSessions"])
        directPlaySessions = Self.integer(json["directPlaySessions"])
    }

    private static func integer(_ value: Any?) -> Int {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return 0
    }
}

private struct QuickboxStreamingSession: Identifiable {
    let id: String
    let title: String
    let user: String?
    let deviceName: String?
    let deviceSymbol: String
    let client: String?
    let ipAddress: String?
    let isPrivateIP: Bool
    let location: String?
    let isp: String?
    let serverType: String
    let mediaType: String?
    let year: String?
    let playMethod: String?
    let isPaused: Bool
    let isPlaying: Bool
    let isTranscoding: Bool?
    let thumbnailURL: URL?
    let positionText: String?
    let durationText: String?
    let remainingText: String?
    let progressText: String?
    let progressFraction: Double?
    let bitrateText: String?
    let videoText: String?
    let audioText: String?
    let mediaSummary: String?
    let mediaBackdropURL: URL?
    let seriesThumbnailURL: URL?
    let seriesBackdropURL: URL?
    let mediaRuntimeText: String?
    let mediaSeasonCount: Int?
    let mediaEpisodeCount: Int?
    let isEpisode: Bool
    let seriesTitle: String?
    let episodeTitle: String?
    let seasonEpisodeText: String?
    let tvdbID: String?
    let seasonNumber: Int?
    let episodeNumber: Int?

    init(json: [String: Any], baseURL: URL) {
        let media = json["mediaDetails"] as? [String: Any] ?? json["item"] as? [String: Any] ?? [:]
        let device = json["device"] as? [String: Any] ?? [:]
        let progress = json["progress"] as? [String: Any] ?? [:]
        let original = json["originalMedia"] as? [String: Any] ?? [:]
        let transcoding = json["transcoding"] as? [String: Any] ?? [:]
        let geo = json["geo"] as? [String: Any] ?? [:]
        let episode = json["episode"] as? [String: Any] ?? json["currentEpisode"] as? [String: Any]
            ?? media["episode"] as? [String: Any] ?? media["currentEpisode"] as? [String: Any] ?? [:]
        let series = json["series"] as? [String: Any] ?? json["show"] as? [String: Any]
            ?? media["series"] as? [String: Any] ?? media["show"] as? [String: Any] ?? [:]
        id = Self.string(json, keys: ["sessionId", "id", "sessionKey"]) ?? UUID().uuidString
        title = Self.string(media, keys: ["title", "name"])
            ?? Self.string(json, keys: ["title", "itemName", "name"])
            ?? "Unknown title"
        let type = Self.string(media, keys: ["type", "mediaType"]) ?? Self.string(json, keys: ["mediaType", "type"])
        isEpisode = type?.localizedCaseInsensitiveContains("episode") == true
        seriesTitle = Self.string(json, keys: ["seriesTitle", "seriesName", "showTitle", "showName", "grandparentTitle", "grandparentName"])
            ?? Self.string(media, keys: ["seriesTitle", "seriesName", "showTitle", "showName", "grandparentTitle", "grandparentName"])
            ?? Self.string(series, keys: ["title", "name"])
            ?? (isEpisode ? Self.string(media, keys: ["title", "name"]) : nil)
        episodeTitle = Self.string(episode, keys: ["title", "name", "episodeTitle", "episodeName"])
            ?? Self.string(json, keys: ["episodeTitle", "episodeName"])
            ?? Self.string(media, keys: ["episodeTitle", "episodeName"])
        let seasonNumber = Self.integer(episode["seasonNumber"]) ?? Self.integer(episode["parentIndexNumber"])
            ?? Self.integer(media["seasonNumber"]) ?? Self.integer(media["parentIndexNumber"]) ?? Self.integer(media["season"])
            ?? Self.integer(json["seasonNumber"]) ?? Self.integer(json["parentIndexNumber"]) ?? Self.integer(json["season"])
            ?? Self.integer(media["parentIndex"])
        let episodeNumber = Self.integer(episode["episodeNumber"]) ?? Self.integer(episode["indexNumber"])
            ?? Self.integer(media["episodeNumber"]) ?? Self.integer(media["indexNumber"]) ?? Self.integer(media["episode"])
            ?? Self.integer(json["episodeNumber"]) ?? Self.integer(json["indexNumber"]) ?? Self.integer(json["episode"])
            ?? Self.integer(media["episodeIndex"])
        let episodeCode = [seasonNumber.map { String(format: "S%02d", $0) }, episodeNumber.map { String(format: "E%02d", $0) }]
            .compactMap { $0 }.joined()
        seasonEpisodeText = episodeCode.isEmpty ? nil : episodeCode
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        tvdbID = Self.string(json, keys: ["seriesTvdbId", "tvdbId"])
            ?? Self.string(media, keys: ["seriesTvdbId", "tvdbId"])
        let episodeSummary = Self.string(episode, keys: ["overview", "summary", "description", "plot", "synopsis"])
            ?? Self.string(json, keys: ["episodeOverview", "episodeSummary", "episodeDescription", "episodePlot"])
            ?? Self.string(media, keys: ["episodeOverview", "episodeSummary", "episodeDescription", "episodePlot"])
        let showSummary = Self.string(series, keys: ["overview", "summary", "description", "plot", "synopsis", "tagline"])
            ?? Self.string(media, keys: ["overview", "summary", "description", "plot", "synopsis", "tagline"])
            ?? Self.string(json, keys: ["overview", "summary", "description", "plot", "synopsis"])
        mediaSummary = isEpisode ? (episodeSummary ?? showSummary) : showSummary
        if let backdropPath = Self.string(media, keys: ["backdropUrl", "backgroundUrl", "fanartUrl", "artworkUrl", "backdrop"])
            ?? Self.string(json, keys: ["backdropUrl", "backgroundUrl", "fanartUrl", "artworkUrl", "backdrop"]) {
            mediaBackdropURL = URL(string: backdropPath, relativeTo: baseURL)?.absoluteURL
        } else {
            mediaBackdropURL = nil
        }
        if let posterPath = Self.string(series, keys: ["thumbnailUrl", "thumbUrl", "posterUrl", "poster"])
            ?? Self.string(media, keys: ["seriesThumbnailUrl", "showThumbnailUrl", "seriesPosterUrl", "showPosterUrl"]) {
            seriesThumbnailURL = URL(string: posterPath, relativeTo: baseURL)?.absoluteURL
        } else {
            seriesThumbnailURL = nil
        }
        if let backdropPath = Self.string(series, keys: ["backdropUrl", "backgroundUrl", "fanartUrl", "artworkUrl", "backdrop"])
            ?? Self.string(media, keys: ["seriesBackdropUrl", "showBackdropUrl", "seriesFanartUrl", "showFanartUrl"]) {
            seriesBackdropURL = URL(string: backdropPath, relativeTo: baseURL)?.absoluteURL
        } else {
            seriesBackdropURL = nil
        }
        mediaRuntimeText = Self.string(episode, keys: ["runtimeText", "formattedRuntime", "runtime", "duration"])
            ?? Self.string(media, keys: ["runtimeText", "formattedRuntime"])
            ?? Self.string(progress, keys: ["formattedDuration"])
            ?? Self.string(media, keys: ["runtime", "duration"])
            ?? Self.string(json, keys: ["runtimeText", "formattedRuntime", "runtime", "duration"])
        mediaSeasonCount = Self.integer(media["seasonCount"]) ?? Self.integer(media["totalSeasons"])
        mediaEpisodeCount = Self.integer(media["episodeCount"]) ?? Self.integer(media["totalEpisodes"])
        user = Self.string(json, keys: ["userName", "username"])
            ?? Self.string(media, keys: ["user"])
        deviceName = Self.string(device, keys: ["customName", "deviceName"])
            ?? Self.string(media, keys: ["device"])
            ?? Self.string(json, keys: ["deviceName"])
        let clientPlatform = Self.string(device, keys: ["platform", "clientName"])
            ?? Self.string(json, keys: ["client", "clientName"])
        deviceSymbol = Self.deviceSymbol(name: deviceName, platform: clientPlatform)
        let clientVersion = Self.string(device, keys: ["clientVersion"])
        client = Self.joined([clientPlatform, clientVersion])
        ipAddress = Self.string(device, keys: ["ipAddress"])
            ?? Self.string(geo, keys: ["ipAddress"])
        serverType = Self.string(json, keys: ["serverType", "server", "source"]) ?? "media"
        mediaType = type
        year = Self.string(media, keys: ["year"])
        playMethod = Self.string(json, keys: ["playMethod", "transcodeType", "playbackMethod"])
        isPaused = Self.boolean(json["isPaused"]) ?? false
        isPlaying = Self.boolean(json["isPlaying"]) ?? (Self.string(json, keys: ["canonicalState"])?.lowercased() == "playing")
        isPrivateIP = Self.boolean(geo["isPrivate"]) ?? Self.isPrivateIPAddress(ipAddress)
        let explicitLocation = Self.string(geo, keys: ["location", "displayLocation", "label"])
        let locationParts = [
            Self.string(geo, keys: ["city"]),
            Self.string(geo, keys: ["region", "regionName"]),
            Self.string(geo, keys: ["countryName", "country"])
        ].compactMap { $0 }
        location = explicitLocation ?? (locationParts.isEmpty ? nil : locationParts.joined(separator: ", "))
        isp = Self.string(geo, keys: ["isp", "provider", "organization", "org"])
        isTranscoding = Self.boolean(transcoding["isTranscoding"])
        let thumb = Self.string(json, keys: ["thumbnailUrl", "thumbUrl", "posterUrl"])
        if let thumb {
            thumbnailURL = URL(string: thumb, relativeTo: baseURL)?.absoluteURL
        } else if let itemID = Self.string(media, keys: ["itemId", "id"]) {
            var components = URLComponents(url: baseURL.appending(path: "/api/streaming/thumbnail/\(itemID)"), resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "server", value: serverType), URLQueryItem(name: "type", value: "Primary"), URLQueryItem(name: "maxWidth", value: "300")]
            thumbnailURL = components?.url
        } else {
            thumbnailURL = nil
        }
        positionText = Self.string(progress, keys: ["formattedPosition"])
        durationText = Self.string(progress, keys: ["formattedDuration"])
        remainingText = Self.string(progress, keys: ["formattedRemaining"])
        let percentage = Self.number(progress["percentComplete"])
        progressText = percentage.map { "\(Int($0.rounded()))%" }
        progressFraction = percentage.map { min(max($0 / 100, 0), 1) }
        bitrateText = Self.formatBitrate(Self.number(original["bitrate"]))
        let width = Self.string(original, keys: ["videoWidth"])
        let height = Self.string(original, keys: ["videoHeight"])
        let resolution = [width, height].compactMap { $0 }.joined(separator: " × ")
        let codec = Self.string(original, keys: ["videoCodec"])
        videoText = Self.joined([codec, resolution.isEmpty ? nil : resolution])
        let audioCodec = Self.string(original, keys: ["audioCodec"])
        let audioLayout = Self.string(original, keys: ["audioChannelLayout"])
        let audioLanguage = Self.string(original, keys: ["audioLanguage"])
        audioText = Self.joined([audioCodec, audioLayout, audioLanguage])
    }

    private static func string(_ object: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = object[key] as? String, !value.isEmpty { return value }
            if let value = object[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    private static func boolean(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private static func formatBitrate(_ bitsPerSecond: Double?) -> String? {
        guard let bitsPerSecond else { return nil }
        return "\((bitsPerSecond / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Mbps"
    }

    private static func joined(_ values: [String?]) -> String? {
        let value = values.compactMap { $0 }.joined(separator: " · ")
        return value.isEmpty ? nil : value
    }

    private static func deviceSymbol(name: String?, platform: String?) -> String {
        let value = "\(name ?? "") \(platform ?? "")".lowercased()
        if value.contains("iphone") { return "iphone" }
        if value.contains("ipad") { return "ipad" }
        if value.contains("apple tv") || value.contains("appletv") { return "appletv" }
        if value.contains("mac") || value.contains("windows") || value.contains("desktop") { return "laptopcomputer" }
        if value.contains("android") || value.contains("phone") { return "smartphone" }
        if value.contains("roku") || value.contains("fire tv") || value.contains("chromecast") || value.contains("tv") { return "tv" }
        if value.contains("web") || value.contains("browser") { return "globe" }
        return "display"
    }

    private static func isPrivateIPAddress(_ address: String?) -> Bool {
        guard let address = address?.lowercased(), !address.isEmpty else { return false }
        if address == "::1" || address.hasPrefix("fe80:") || address.hasPrefix("fc") || address.hasPrefix("fd") {
            return true
        }
        let octets = address.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        let first = octets[0]
        let second = octets[1]
        return first == 10
            || first == 127
            || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 168)
            || (first == 169 && second == 254)
            || (first == 100 && (64...127).contains(second))
    }
}

private struct QuickboxLatestArrival: Identifiable {
    let id: String
    let title: String
    let type: String
    let seriesID: String?
    let tvdbID: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let year: Int?
    let serverType: String
    let thumbnailURL: URL?
    let backdropURL: URL?
    let summary: String?
    let runtimeText: String?
    let seasonCount: Int?
    let episodeCount: Int?
    let detailSubtitle: String?
    let episodeTitle: String?
    let isNowPlaying: Bool
    let addedAt: Date?
    let premiereDate: Date?
    private let sourceJSON: [String: Any]
    private let sourceBaseURL: URL?

    var displayTitle: String { title }

    var detailDisplayTitle: String {
        return title
    }

    var displayType: String {
        if isNowPlaying { return "Now Playing" }
        let normalizedType = type.lowercased()
        if normalizedType.contains("season") { return "TV Season" }
        if normalizedType.contains("episode") { return "TV Episode" }
        return type
    }

    var isMovie: Bool {
        let normalizedType = type.lowercased()
        return normalizedType.contains("movie") || normalizedType.contains("film")
            || normalizedType.contains("boxset") || normalizedType.contains("collection")
    }

    init(json: [String: Any], baseURL: URL) {
        sourceJSON = json
        sourceBaseURL = baseURL
        let rawID = json["id"] as? String ?? (json["id"] as? NSNumber)?.stringValue ?? UUID().uuidString
        let server = json["serverType"] as? String ?? "media"
        id = "\(server)-\(rawID)"
        let rawTitle = json["title"] as? String ?? "Untitled"
        type = json["type"] as? String ?? "Media"
        seriesID = Self.string(json, keys: ["seriesId", "seriesID", "parentSeriesId"])
        tvdbID = Self.string(json, keys: ["seriesTvdbId", "tvdbId"])
        seasonNumber = Self.integer(json, keys: ["seasonNumber", "season", "parentIndexNumber", "seasonIndex"])
        episodeNumber = Self.integer(json, keys: ["episodeNumber", "episode", "episodeIndex", "indexNumber", "index"])
        let normalizedType = type.lowercased()
        let parentTitle = Self.parentTitle(json)
        isNowPlaying = false
        title = (normalizedType.contains("season") || normalizedType.contains("episode"))
            ? (parentTitle ?? rawTitle)
            : rawTitle
        year = json["year"] as? Int ?? (json["year"] as? NSNumber)?.intValue
        serverType = server
        let path = Self.string(json, keys: ["thumbnailUrl", "thumbUrl", "posterUrl", "poster"])
        thumbnailURL = path.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
        let backdrop = Self.string(json, keys: ["backdropUrl", "backgroundUrl", "fanartUrl", "artworkUrl", "backdrop"])
        backdropURL = backdrop.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
        if normalizedType.contains("episode") {
            summary = Self.string(json, keys: ["episodeOverview", "episodeSummary", "episodeDescription", "episodePlot", "overview", "summary", "description", "plot", "synopsis"])
        } else {
            summary = Self.string(json, keys: ["overview", "summary", "description", "plot", "synopsis", "tagline"])
        }
        runtimeText = Self.runtime(json)
        seasonCount = Self.integer(json, keys: ["seasonCount", "seasonsCount", "totalSeasons", "season_count"])
            ?? (json["seasons"] as? [Any])?.count
        episodeCount = Self.integer(json, keys: ["episodeCount", "episodesCount", "totalEpisodes", "episode_count"])
        if normalizedType.contains("episode") {
            let season = seasonNumber
            let episode = episodeNumber
            episodeTitle = Self.string(json, keys: ["episodeTitle", "episodeName"])
                ?? (parentTitle != nil && rawTitle != title ? rawTitle : nil)
            let numbering = [season.map { String(format: "S%02d", $0) }, episode.map { String(format: "E%02d", $0) }]
                .compactMap { $0 }.joined(separator: " · ")
            let subtitle = numbering
            detailSubtitle = subtitle.isEmpty ? nil : subtitle
        } else if normalizedType.contains("season") {
            let season = Self.integer(json, keys: ["seasonNumber", "parentIndexNumber", "index", "indexNumber", "seasonIndex"])
            episodeTitle = nil
            detailSubtitle = parentTitle == nil ? nil : season.map { "Season \($0)" } ?? rawTitle
        } else {
            episodeTitle = nil
            detailSubtitle = nil
        }
        addedAt = Self.parseDate(json["addedAt"] as? String)
        premiereDate = Self.parseDate(json["premiereDate"] as? String)
    }

    func addingParentSeries(_ series: QuickboxLatestArrival) -> QuickboxLatestArrival {
        guard let sourceBaseURL else { return self }
        var json = sourceJSON
        json["seriesName"] = series.title
        json["seriesId"] = series.seriesID
        json["parentTitle"] = series.title
        return QuickboxLatestArrival(json: json, baseURL: sourceBaseURL)
    }

    init(streamingSession session: QuickboxStreamingSession) {
        id = "streaming-\(session.id)"
        title = session.isEpisode ? (session.seriesTitle ?? session.title) : session.title
        type = session.mediaType ?? "Media"
        year = session.year.flatMap(Int.init)
        serverType = session.serverType
        thumbnailURL = session.thumbnailURL ?? session.seriesThumbnailURL
        backdropURL = session.mediaBackdropURL ?? session.seriesBackdropURL
        summary = session.mediaSummary
        runtimeText = session.mediaRuntimeText
        seasonCount = session.mediaSeasonCount
        episodeCount = session.mediaEpisodeCount
        detailSubtitle = session.isEpisode ? session.seasonEpisodeText : nil
        episodeTitle = session.isEpisode ? session.episodeTitle : nil
        isNowPlaying = true
        addedAt = nil
        premiereDate = nil
        seriesID = nil
        tvdbID = session.tvdbID
        seasonNumber = session.seasonNumber
        episodeNumber = session.episodeNumber
        sourceJSON = [:]
        sourceBaseURL = nil
    }

    private static func parentTitle(_ object: [String: Any]) -> String? {
        if let title = string(object, keys: [
            "seriesName", "seriesTitle", "seriesDisplayTitle", "showName", "showTitle", "showDisplayTitle",
            "parentTitle", "parentName", "parentItemTitle", "parentItemName",
            "grandparentTitle", "grandparentName", "grandparentItemTitle", "grandparentItemName"
        ]) {
            return title
        }
        for key in ["series", "show", "parent", "grandparent", "parentItem", "seriesItem", "showItem", "grandparentItem", "parentMedia"] {
            guard let value = object.first(where: { normalized($0.key) == normalized(key) })?.value else { continue }
            if let title = value as? String, !title.isEmpty {
                return title
            }
            if let nested = value as? [String: Any],
               let title = string(nested, keys: ["seriesTitle", "showTitle", "title", "name", "label"]) {
                return title
            }
        }
        return nil
    }

    private static func string(_ object: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let entry = object.first(where: { normalized($0.key) == normalized(key) }),
               let text = entry.value as? String, !text.isEmpty { return text }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = string(nested, keys: keys) { return found }
        }
        return nil
    }

    private static func integer(_ object: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let entry = object.first(where: { normalized($0.key) == normalized(key) }) {
                if let number = entry.value as? NSNumber { return number.intValue }
                if let text = entry.value as? String, let number = Int(text) { return number }
            }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = integer(nested, keys: keys) { return found }
        }
        return nil
    }

    private static func runtime(_ object: [String: Any]) -> String? {
        let keys = ["runtime", "runtimeMinutes", "durationMinutes", "duration", "durationSeconds", "runtimeMs"]
        for key in keys {
            guard let entry = object.first(where: { normalized($0.key) == normalized(key) }) else { continue }
            if let text = entry.value as? String, !text.isEmpty {
                if let amount = Double(text) { return formatRuntime(amount, key: entry.key) }
                return text
            }
            if let number = entry.value as? NSNumber { return formatRuntime(number.doubleValue, key: entry.key) }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = runtime(nested) { return found }
        }
        return nil
    }

    private static func formatRuntime(_ value: Double, key: String) -> String? {
        let key = normalized(key)
        let minutes = key.contains("millisecond") || key.hasSuffix("ms") ? value / 60_000
            : (key.contains("second") || value > 600 ? value / 60 : value)
        guard let totalMinutes = Int(exactly: minutes.rounded()), totalMinutes >= 0 else { return nil }
        let hours = totalMinutes / 60
        let remaining = totalMinutes % 60
        if hours == 0 { return "\(remaining) min" }
        if remaining == 0 { return "\(hours) hr" }
        return "\(hours) hr \(remaining) min"
    }

    private static func normalized(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        return fractionalDateFormatter.date(from: value)
            ?? standardDateFormatter.date(from: value)
            ?? dateOnlyFormatter.date(from: value)
    }

    private static let fractionalDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let standardDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private struct QuickboxAPI {
    let baseURL: URL
    private let readAPIKey: String?
    private let csrfTokenStore: QuickboxCSRFTokenStore

    init(baseURL: URL, readAPIKey: String? = nil, csrfTokenStore: QuickboxCSRFTokenStore = QuickboxCSRFTokenStore()) {
        self.baseURL = baseURL
        self.readAPIKey = readAPIKey
        self.csrfTokenStore = csrfTokenStore
    }

    func login(username: String, password: String, remember: Bool) async throws -> Int? {
        let body: [String: Any] = [
            "username": username,
            "password": password,
            "remember": remember
        ]
        let data = try await request(path: "/api/auth/login", method: "POST", body: body)
        let response = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        guard response["ok"] as? Bool == true else {
            if response["requires2FA"] as? Bool == true || response["twoFactorRequired"] as? Bool == true {
                throw QuickboxError.message("This account requires a 2FA step. The login screen needs 2FA support before it can finish signing in.")
            }
            throw QuickboxError.message("QuickBox did not accept the login. Check the username and password.")
        }
        let user = response["user"] as? [String: Any] ?? [:]
        return Self.numericID(user["id"])
    }

    func fetchCurrentUserID() async throws -> Int? {
        let object = try await fetchObject(path: "/api/me")
        let user = object["user"] as? [String: Any] ?? object
        return Self.numericID(user["id"])
    }

    func fetchApps() async throws -> [QuickboxApp] {
        let data = try await request(path: "/api/me/apps", method: "GET")
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let payload = root["data"] as? [String: Any] ?? root
        let rows = payload["apps"] as? [[String: Any]] ?? []
        return rows.compactMap { QuickboxApp(json: $0, baseURL: baseURL) }
    }

    func fetchStreamingSessions() async throws -> (sessions: [QuickboxStreamingSession], stats: QuickboxStreamingStats?, enabled: Bool?) {
        let payload = try await fetchObject(path: "/api/streaming/sessions")
        let rows = payload["sessions"] as? [[String: Any]] ?? []
        var stats = payload["stats"] as? [String: Any]
        if stats == nil { stats = try? await fetchObject(path: "/api/streaming/sessions/stats") }
        let enabled = payload["enabled"] as? Bool
        return (rows.map { QuickboxStreamingSession(json: $0, baseURL: baseURL) }, stats.map(QuickboxStreamingStats.init(json:)), enabled)
    }

    func fetchLatestArrivals() async throws -> [QuickboxLatestArrival] {
        let payload = try await fetchObject(path: "/api/streaming/latest-arrivals")
        let rows = payload["items"] as? [[String: Any]] ?? []
        return rows.map { QuickboxLatestArrival(json: $0, baseURL: baseURL) }
    }

    func fetchStreamingLibrary() async throws -> (recentlyAdded: [QuickboxLatestArrival], whatsNew: [QuickboxLatestArrival]) {
        let payload = try await fetchObject(path: "/api/streaming/library")
        func items(in key: String) -> [QuickboxLatestArrival] {
            let group = payload[key] as? [String: Any] ?? [:]
            let rows = (group["movies"] as? [[String: Any]] ?? []) + (group["tv"] as? [[String: Any]] ?? [])
            return rows.map { QuickboxLatestArrival(json: $0, baseURL: baseURL) }
        }
        return (items(in: "recentlyAdded"), items(in: "whatsNew"))
    }

    func matchingSeries(for arrival: QuickboxLatestArrival, in items: [QuickboxLatestArrival]) -> QuickboxLatestArrival? {
        guard arrival.type.localizedCaseInsensitiveContains("season") else { return nil }
        let seriesIDFromItem = arrival.seriesID
        if let seriesIDFromItem,
           let match = items.first(where: {
               $0.serverType.caseInsensitiveCompare(arrival.serverType) == .orderedSame
                   && $0.seriesID == seriesIDFromItem
                   && $0.title != arrival.title
           }) {
            return match
        }
        guard let backdropURL = arrival.backdropURL,
              let components = URLComponents(url: backdropURL, resolvingAgainstBaseURL: true),
              let tag = components.queryItems?.first(where: { $0.name == "tag" })?.value,
              let marker = tag.range(of: "/library/metadata/") else { return nil }
        let parentID = tag[marker.upperBound...].prefix(while: { $0.isNumber })
        guard !parentID.isEmpty else { return nil }
        return items.first {
            $0.serverType.caseInsensitiveCompare(arrival.serverType) == .orderedSame
                && $0.seriesID == String(parentID)
                && $0.title != arrival.title
        }
    }

    func fetchObject(path: String) async throws -> [String: Any] {
        let data = try await request(path: path, method: "GET")
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        if let data = root["data"] as? [String: Any] { return data }
        if let status = root.first(where: { $0.key.caseInsensitiveCompare("status") == .orderedSame })?.value as? [String: Any] { return status }
        if let metrics = root["metrics"] as? [String: Any] { return metrics }
        return root.filter { $0.key != "ok" }
    }

    func streamTelemetry(path: String, onEvent: @escaping @MainActor (String, [String: Any]) -> Void) async throws {
        let url = URL(string: path, relativeTo: baseURL)?.absoluteURL ?? baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let readAPIKey { request.setValue(readAPIKey, forHTTPHeaderField: "X-API-Key") }
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw QuickboxError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw QuickboxError.http(http.statusCode, nil) }
        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "unknown"
        onEvent("connected", ["httpStatus": http.statusCode, "contentType": contentType])
        guard contentType.lowercased().contains("text/event-stream") else {
            throw QuickboxError.message("Expected an SSE response, but QuickBox returned Content-Type: \(contentType).")
        }

        var eventName = "message"
        var dataLines: [String] = []
        for try await rawLine in bytes.lines {
            // AsyncLineSequence may leave the carriage return from CRLF endings in the
            // returned string. Normalize it so a blank SSE separator flushes the event.
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty {
                if !dataLines.isEmpty {
                    await deliverSSE(eventName: eventName, lines: dataLines, onEvent: onEvent)
                    dataLines = []
                }
                eventName = "message"
            } else if line.hasPrefix("event:") {
                if !dataLines.isEmpty {
                    await deliverSSE(eventName: eventName, lines: dataLines, onEvent: onEvent)
                    dataLines = []
                }
                eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("id:") {
                if !dataLines.isEmpty {
                    await deliverSSE(eventName: eventName, lines: dataLines, onEvent: onEvent)
                    dataLines = []
                    eventName = "message"
                }
            } else if line.hasPrefix("data:") {
                dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        if !dataLines.isEmpty { await deliverSSE(eventName: eventName, lines: dataLines, onEvent: onEvent) }
        if !Task.isCancelled { throw QuickboxError.message("The QuickBox telemetry stream ended.") }
    }

    private func deliverSSE(eventName: String, lines: [String], onEvent: @escaping @MainActor (String, [String: Any]) -> Void) async {
        let message = lines.joined(separator: "\n")
        guard let data = message.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let envelope = root["data"] as? [String: Any] ?? root["metrics"] as? [String: Any] ?? root["telemetry"] as? [String: Any] ?? root["payload"] as? [String: Any] ?? root
        let payload = envelope["sample"] as? [String: Any] ?? envelope
        onEvent(eventName, payload)
    }

    func fetchBrandingLogo() async -> URL? {
        guard let data = try? await request(path: "/api/admin/settings/branding", method: "GET"),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let settings = root["settings"] as? [String: Any] else { return nil }

        let candidates = [
            settings["resolvedFullLogoUrl"] as? String,
            settings["fullLogoUrl"] as? String,
            settings["resolvedCollapsedLogoUrl"] as? String,
            settings["collapsedLogoUrl"] as? String
        ]
        for candidate in candidates {
            guard let path = candidate, !path.isEmpty,
                  let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
                  url.scheme?.lowercased() == "https",
                  url.host?.lowercased() == baseURL.host?.lowercased() else { continue }
            return url
        }
        return nil
    }

    func service(appID: String, action: ServiceAction, userID: Int) async throws {
        let body: [String: Any] = ["appId": appID, "action": action.rawValue, "userId": userID]
        _ = try await request(path: "/api/admin/apps/service", method: "POST", body: body)
    }

    private static func numericID(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private func request(path: String, method: String, body: [String: Any]? = nil) async throws -> Data {
        let url = URL(string: path, relativeTo: baseURL)?.absoluteURL ?? baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let readAPIKey { request.setValue(readAPIKey, forHTTPHeaderField: "X-API-Key") }
        if !["GET", "HEAD", "OPTIONS"].contains(method.uppercased()), let csrfToken = csrfTokenStore.token {
            request.setValue(csrfToken, forHTTPHeaderField: "X-CSRF-Token")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw QuickboxError.invalidResponse }
        let responseCSRFToken = http.value(forHTTPHeaderField: "X-CSRF-Token") ?? Self.csrfToken(in: data)
        if let responseCSRFToken { csrfTokenStore.update(responseCSRFToken) }
        guard (200..<300).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 }
            throw QuickboxError.http(http.statusCode, detail)
        }
        return data
    }

    private static func csrfToken(in data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let token = root["csrfToken"] as? String, !token.isEmpty { return token }
        for key in ["data", "result"] {
            if let nested = root[key] as? [String: Any],
               let token = nested["csrfToken"] as? String, !token.isEmpty {
                return token
            }
        }
        return nil
    }
}

private enum QuickboxError: LocalizedError {
    case invalidResponse
    case http(Int, String?)
    case message(String)
    var statusCode: Int? {
        if case let .http(code, _) = self { return code }
        return nil
    }
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "The server returned an invalid response."
        case let .http(code, detail): return "QuickBox returned HTTP \(code)." + (detail.map { " \($0)" } ?? " Check the server address and your sign-in.")
        case let .message(text): return text
        }
    }
}
