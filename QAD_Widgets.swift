import SwiftUI
import WidgetKit
import Security
import Foundation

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

    static var empty: QADWidgetSnapshot {
        QADWidgetSnapshot(
            updatedAt: .now,
            serverName: "QAD",
            isConnected: false,
            isDemo: false,
            quickBoxVersion: nil,
            cpuPercent: nil,
            memoryPercent: nil,
            rootDiskPercent: nil,
            activeStreams: 0,
            nowPlayingTitle: nil,
            downloadMbps: nil,
            uploadMbps: nil
        )
    }
}

private enum QADWidgetStyle {
    static let background = Color(red: 0.035, green: 0.055, blue: 0.10)
    static let panel = Color(red: 0.065, green: 0.095, blue: 0.15)
    static let muted = Color(red: 0.58, green: 0.65, blue: 0.75)
    static let green = Color(red: 0.10, green: 0.72, blue: 0.53)
    static let cyan = Color(red: 0.22, green: 0.76, blue: 0.94)
}

private struct QADWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: QADWidgetSnapshot
    let nextRefreshAt: Date
}

private enum QADWidgetRefreshKind {
    case server
    case streaming
    case network

    var refreshInterval: TimeInterval {
        switch self {
        case .streaming: 5 * 60
        case .network: 10 * 60
        case .server: 15 * 60
        }
    }
}

private struct QADWidgetProvider: TimelineProvider {
    let refreshKind: QADWidgetRefreshKind

    func placeholder(in context: Context) -> QADWidgetEntry {
        QADWidgetEntry(date: .now, snapshot: .empty, nextRefreshAt: .now.addingTimeInterval(refreshKind.refreshInterval))
    }

    func getSnapshot(in context: Context, completion: @escaping (QADWidgetEntry) -> Void) {
        completion(QADWidgetEntry(date: .now, snapshot: loadSnapshot(), nextRefreshAt: .now.addingTimeInterval(refreshKind.refreshInterval)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QADWidgetEntry>) -> Void) {
        Task {
            let cached = loadSnapshot()
            let refreshed = await QADWidgetRefresh.fetch(kind: refreshKind, cached: cached)
            let nextRefreshAt = Date().addingTimeInterval(refreshKind.refreshInterval)
            let entry = QADWidgetEntry(date: .now, snapshot: refreshed, nextRefreshAt: nextRefreshAt)
            completion(Timeline(entries: [entry], policy: .after(nextRefreshAt)))
        }
    }

    private func loadSnapshot() -> QADWidgetSnapshot {
        guard let data = UserDefaults(suiteName: QADWidgetSnapshot.appGroupID)?.data(forKey: QADWidgetSnapshot.storageKey),
              let snapshot = try? JSONDecoder().decode(QADWidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }
}

private struct QADWidgetFreshness: View {
    let entry: QADWidgetEntry
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 3 : 5) {
            HStack(spacing: 3) {
                if !compact { Image(systemName: "arrow.clockwise") }
                Text(compact ? "Age" : "Updated")
                Text(entry.snapshot.updatedAt, style: .relative)
            }
            .lineLimit(1)
            Spacer(minLength: 2)
            HStack(spacing: 3) {
                Image(systemName: "clock")
                Text("Next")
                Text(timerInterval: entry.date...entry.nextRefreshAt, countsDown: true, showsHours: false)
                    .monospacedDigit()
            }
            .lineLimit(1)
        }
        .font(.system(size: compact ? 8 : 10, weight: .medium, design: .rounded))
        .foregroundStyle(QADWidgetStyle.muted)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Widget data age and next refresh countdown")
    }
}

private enum QADWidgetRefresh {
    private static let keychainGroup = "EXAMPLETEA.com.example.qad"
    private static let readKeyService = "QuickboxCompanion.ReadAPIKey"
    private static let sessionService = "QuickboxCompanion.WidgetSession"

    static func fetch(kind: QADWidgetRefreshKind, cached: QADWidgetSnapshot) async -> QADWidgetSnapshot {
        guard !cached.isDemo,
              let defaults = UserDefaults(suiteName: QADWidgetSnapshot.appGroupID),
              let rawServer = defaults.string(forKey: QADWidgetSnapshot.serverURLKey),
              let server = URL(string: rawServer), server.scheme == "https",
              let apiKey = keychainValue(service: readKeyService, server: server),
              !apiKey.isEmpty else { return cached }

        var cpu = cached.cpuPercent
        var memory = cached.memoryPercent
        var rootDisk = cached.rootDiskPercent
        var activeStreams = cached.activeStreams
        var nowPlaying = cached.nowPlayingTitle
        var download = cached.downloadMbps
        var upload = cached.uploadMbps
        var version = cached.quickBoxVersion
        var serverName = cached.serverName
        var didRefresh = false

        switch kind {
        case .server:
            if let status = try? await getObject(path: "/api/system/status", server: server, apiKey: apiKey) {
                rootDisk = rootDiskUsage(in: status) ?? rootDisk
                didRefresh = true
            }
            if let meta = try? await getObject(path: "/api/system/meta", server: server, apiKey: apiKey) {
                version = findString(in: meta, keys: ["installedVersion", "quickboxVersion", "currentVersion"]) ?? version
                didRefresh = true
            }
            if let inventory = try? await getObject(path: "/api/system/inventory", server: server, apiKey: apiKey) {
                serverName = findString(in: inventory, keys: ["hostname", "hostName", "serverName", "name"]) ?? serverName
                didRefresh = true
            }
            if let events = try? await telemetry(server: server, apiKey: apiKey, wanted: ["cpu", "mem"]) {
                cpu = findNumber(in: events["cpu"], keys: ["pct", "cpuPercent", "usagePercent", "utilization"]) ?? cpu
                memory = findNumber(in: events["mem"], keys: ["usedPct", "memoryPercent", "usagePercent", "utilization"]) ?? memory
                didRefresh = didRefresh || !events.isEmpty
            }

        case .streaming:
            if let object = try? await getObject(path: "/api/streaming/sessions", server: server, apiKey: apiKey) {
                let sessions = object["sessions"] as? [[String: Any]] ?? []
                let playing = sessions.filter {
                    ($0["isPlaying"] as? Bool == true) && ($0["isPaused"] as? Bool != true)
                }
                activeStreams = playing.count
                nowPlaying = playing.first.flatMap { session in
                    let media = session["mediaDetails"] as? [String: Any] ?? [:]
                    return media["title"] as? String ?? session["title"] as? String
                }
                didRefresh = true
            }

        case .network:
            if let events = try? await telemetry(server: server, apiKey: apiKey, wanted: ["net"]),
               let sample = events["net"],
               let rx = findNumber(in: sample, keys: ["rxBps", "receiveBps", "downloadBps"]),
               let tx = findNumber(in: sample, keys: ["txBps", "transmitBps", "uploadBps"]) {
                download = rx * 8 / 1_000_000
                upload = tx * 8 / 1_000_000
                didRefresh = true
            }
        }

        guard didRefresh else { return cached }
        let snapshot = QADWidgetSnapshot(
            updatedAt: .now,
            serverName: serverName,
            isConnected: true,
            isDemo: false,
            quickBoxVersion: version,
            cpuPercent: cpu,
            memoryPercent: memory,
            rootDiskPercent: rootDisk,
            activeStreams: activeStreams,
            nowPlayingTitle: nowPlaying,
            downloadMbps: download,
            uploadMbps: upload
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: QADWidgetSnapshot.storageKey)
        }
        return snapshot
    }

    private static func getObject(path: String, server: URL, apiKey: String) async throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: server)?.absoluteURL else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        if let cookie = keychainValue(service: sessionService, server: server) {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        if let data = root["data"] as? [String: Any] { return data }
        if let status = root["status"] as? [String: Any] { return status }
        if let inventory = root["inventory"] as? [String: Any] { return inventory }
        return root.filter { $0.key != "ok" }
    }

    private static func telemetry(server: URL, apiKey: String, wanted: Set<String>) async throws -> [String: Any] {
        guard let url = URL(string: "/api/system/telemetry/stream", relativeTo: server)?.absoluteURL else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        if let cookie = keychainValue(service: sessionService, server: server) {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard contentType.localizedCaseInsensitiveContains("text/event-stream") else { throw URLError(.cannotParseResponse) }

        var eventName = "message"
        var dataLines: [String] = []
        var found: [String: Any] = [:]
        for try await rawLine in bytes.lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty {
                if let object = parseEvent(name: eventName, lines: dataLines), wanted.contains(eventName) {
                    found[eventName] = object
                    if wanted.isSubset(of: Set(found.keys)) { break }
                }
                eventName = "message"
                dataLines = []
            } else if line.hasPrefix("event:") {
                eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        return found
    }

    private static func parseEvent(name: String, lines: [String]) -> [String: Any]? {
        guard !lines.isEmpty, let data = lines.joined(separator: "\n").data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let sample = root["sample"] as? [String: Any] { return sample }
        if let data = root["data"] as? [String: Any] { return data }
        return root
    }

    private static func keychainValue(service: String, server: URL) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: server.absoluteString,
            kSecAttrAccessGroup as String: keychainGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func findNumber(in value: Any?, keys: [String]) -> Double? {
        guard let value else { return nil }
        let wanted = Set(keys.map { $0.lowercased() })
        if let dict = value as? [String: Any] {
            for (key, raw) in dict where wanted.contains(key.lowercased()) {
                if let number = raw as? NSNumber { return number.doubleValue }
                if let text = raw as? String, let number = Double(text) { return number }
            }
            for child in dict.values {
                if let result = findNumber(in: child, keys: keys) { return result }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let result = findNumber(in: child, keys: keys) { return result }
            }
        }
        return nil
    }

    private static func findString(in value: Any, keys: [String]) -> String? {
        let wanted = Set(keys.map { $0.lowercased() })
        if let dict = value as? [String: Any] {
            for (key, raw) in dict where wanted.contains(key.lowercased()) {
                if let text = raw as? String, !text.isEmpty { return text }
            }
            for child in dict.values {
                if let result = findString(in: child, keys: keys) { return result }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let result = findString(in: child, keys: keys) { return result }
            }
        }
        return nil
    }

    private static func rootDiskUsage(in value: Any) -> Double? {
        if let dict = value as? [String: Any] {
            if let mounts = dict.first(where: { $0.key.lowercased() == "mounts" })?.value as? [[String: Any]],
               let root = mounts.first(where: { (($0["mount_point"] as? String) ?? ($0["mountPoint"] as? String)) == "/" }),
               let used = quantity(root["used"]), let total = quantity(root["total"]), total > 0 {
                return min(max(used / total * 100, 0), 100)
            }
            for child in dict.values {
                if let found = rootDiskUsage(in: child) { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = rootDiskUsage(in: child) { return found }
            }
        }
        return nil
    }

    private static func quantity(_ value: Any?) -> Double? {
        guard let text = value as? String else { return (value as? NSNumber)?.doubleValue }
        let scanner = Scanner(string: text)
        guard let amount = scanner.scanDouble() else { return nil }
        let unit = text.drop(while: { $0.isNumber || $0 == "." || $0 == "," || $0.isWhitespace }).uppercased()
        let exponent = unit.hasPrefix("TB") ? 4 : unit.hasPrefix("GB") ? 3 : unit.hasPrefix("MB") ? 2 : unit.hasPrefix("KB") ? 1 : 0
        return amount * pow(1024, Double(exponent))
    }
}

private struct QADServerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QADWidgetEntry

    var body: some View {
        Group {
            if family == .systemSmall { smallView } else { mediumView }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(QADWidgetStyle.background)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            Text(entry.snapshot.serverName)
                .font(.headline.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
            HStack(spacing: 12) {
                smallMetric("CPU", value: entry.snapshot.cpuPercent, tint: QADWidgetStyle.green)
                smallMetric("RAM", value: entry.snapshot.memoryPercent, tint: QADWidgetStyle.cyan)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                Text(connectionCaption).font(.caption2).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
                QADWidgetFreshness(entry: entry, compact: true)
            }
        }
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                header
                Spacer()
                Text(entry.snapshot.serverName).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            }
            HStack(spacing: 10) {
                mediumMetric("CPU", value: entry.snapshot.cpuPercent, tint: QADWidgetStyle.green)
                mediumMetric("Memory", value: entry.snapshot.memoryPercent, tint: QADWidgetStyle.cyan)
                mediumMetric("Root disk", value: entry.snapshot.rootDiskPercent, tint: .orange)
            }
            Spacer(minLength: 0)
            VStack(spacing: 5) {
                HStack {
                    Label(connectionCaption, systemImage: entry.snapshot.isConnected ? "checkmark.circle.fill" : "minus.circle")
                        .foregroundStyle(entry.snapshot.isConnected ? QADWidgetStyle.green : QADWidgetStyle.muted)
                    Spacer()
                    if let version = entry.snapshot.quickBoxVersion {
                        Text(version).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
                    }
                }
                QADWidgetFreshness(entry: entry)
            }
            .font(.caption2)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "server.rack").foregroundStyle(QADWidgetStyle.green)
            Text("QAD").font(.caption.weight(.bold)).tracking(0.6).foregroundStyle(.white)
            Circle().fill(entry.snapshot.isConnected ? QADWidgetStyle.green : QADWidgetStyle.muted).frame(width: 6, height: 6)
        }
    }

    private var connectionCaption: String {
        guard entry.snapshot.isConnected else { return "Open QAD to connect" }
        return entry.snapshot.isDemo ? "Demo data" : "Server connected"
    }

    private func smallMetric(_ title: String, value: Double?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(QADWidgetStyle.muted)
            Text(value.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mediumMetric(_ title: String, value: Double?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).tracking(0.5).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
            Text(value.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(.white)
            ProgressView(value: min(max((value ?? 0) / 100, 0), 1)).tint(tint)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(QADWidgetStyle.panel, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct QADStreamingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QADWidgetEntry

    var body: some View {
        Group {
            if family == .systemSmall { smallView } else { mediumView }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(QADWidgetStyle.background)
        .privacySensitive()
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Streaming", systemImage: "play.rectangle.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(QADWidgetStyle.green)
            Text(entry.snapshot.serverName)
                .font(.caption2).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(entry.snapshot.activeStreams)").font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                Text(entry.snapshot.activeStreams == 1 ? "active stream" : "active streams")
                    .font(.caption2).foregroundStyle(QADWidgetStyle.muted)
            }
            if let title = entry.snapshot.nowPlayingTitle, entry.snapshot.activeStreams > 0 {
                Text(title).font(.caption.weight(.medium)).lineLimit(2)
            } else {
                Text(entry.snapshot.isConnected ? "Nothing playing" : "Open QAD to sync")
                    .font(.caption).foregroundStyle(QADWidgetStyle.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            QADWidgetFreshness(entry: entry, compact: true)
        }
    }

    private var mediumView: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Label("NOW PLAYING", systemImage: "play.fill")
                    .font(.caption2.weight(.bold)).tracking(0.5).foregroundStyle(QADWidgetStyle.green)
                Text("\(entry.snapshot.activeStreams)").font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                Text(entry.snapshot.activeStreams == 1 ? "active stream" : "active streams")
                    .font(.caption).foregroundStyle(QADWidgetStyle.muted)
                Spacer(minLength: 0)
                Text(entry.snapshot.serverName).font(.caption2).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
            }
            .frame(width: 105, alignment: .leading)

            Rectangle().fill(QADWidgetStyle.muted.opacity(0.18)).frame(width: 1)

            VStack(alignment: .leading, spacing: 8) {
                if entry.snapshot.activeStreams > 0, let title = entry.snapshot.nowPlayingTitle {
                    Text(title).font(.headline.weight(.semibold)).lineLimit(2)
                    Text(entry.snapshot.isDemo ? "Sample playback" : "Currently playing")
                        .font(.caption).foregroundStyle(QADWidgetStyle.muted)
                } else {
                    Text(entry.snapshot.isConnected ? "Nothing is playing" : "Open QAD to sync")
                        .font(.subheadline.weight(.medium)).foregroundStyle(QADWidgetStyle.muted)
                    Text("Active Plex, Emby, and Jellyfin sessions appear here.")
                        .font(.caption2).foregroundStyle(QADWidgetStyle.muted).lineLimit(3)
                }
                Spacer(minLength: 0)
                QADWidgetFreshness(entry: entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct QADNetworkWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QADWidgetEntry

    var body: some View {
        Group {
            if family == .systemSmall { smallView } else { mediumView }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(QADWidgetStyle.background)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Network", systemImage: "network")
                .font(.caption.weight(.semibold)).foregroundStyle(QADWidgetStyle.green)
            Text(entry.snapshot.serverName)
                .font(.caption2).foregroundStyle(QADWidgetStyle.muted).lineLimit(1)
            Spacer(minLength: 0)
            speedRow("Down", value: entry.snapshot.downloadMbps, tint: QADWidgetStyle.green)
            speedRow("Up", value: entry.snapshot.uploadMbps, tint: QADWidgetStyle.cyan)
            QADWidgetFreshness(entry: entry, compact: true)
        }
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Network activity", systemImage: "network")
                .font(.caption.weight(.semibold)).foregroundStyle(QADWidgetStyle.green)
            HStack(spacing: 12) {
                speedTile("Download", value: entry.snapshot.downloadMbps, icon: "arrow.down", tint: QADWidgetStyle.green)
                speedTile("Upload", value: entry.snapshot.uploadMbps, icon: "arrow.up", tint: QADWidgetStyle.cyan)
            }
            Spacer(minLength: 0)
            VStack(spacing: 5) {
                HStack {
                    Text(entry.snapshot.serverName).lineLimit(1)
                    Spacer()
                }
                QADWidgetFreshness(entry: entry)
            }
            .font(.caption2).foregroundStyle(QADWidgetStyle.muted)
        }
    }

    private func speedRow(_ title: String, value: Double?, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.caption2).foregroundStyle(QADWidgetStyle.muted)
            Spacer(minLength: 3)
            Text(value.map(formatSpeed) ?? "—").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    private func speedTile(_ title: String, value: Double?, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon).font(.caption2.weight(.semibold)).foregroundStyle(QADWidgetStyle.muted)
            Text(value.map(formatSpeed) ?? "—")
                .font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            Text("current throughput").font(.caption2).foregroundStyle(QADWidgetStyle.muted)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(QADWidgetStyle.panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private func formatSpeed(_ mbps: Double) -> String {
        if mbps >= 1_000 { return String(format: "%.1f Gbps", mbps / 1_000) }
        if mbps >= 1 { return String(format: "%.0f Mbps", mbps) }
        return String(format: "%.0f Kbps", mbps * 1_000)
    }
}

private struct QADServerWidget: Widget {
    let kind = "QADServerWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QADWidgetProvider(refreshKind: .server)) { entry in
            QADServerWidgetView(entry: entry)
                .containerBackground(for: .widget) { QADWidgetStyle.background }
                .environment(\.colorScheme, .dark)
                .widgetURL(URL(string: "qad://system"))
        }
        .configurationDisplayName("QAD Server")
        .description("QuickBox server status and system usage at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .containerBackgroundRemovable(false)
    }
}

private struct QADStreamingWidget: Widget {
    let kind = "QADStreamingWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QADWidgetProvider(refreshKind: .streaming)) { entry in
            QADStreamingWidgetView(entry: entry)
                .containerBackground(for: .widget) { QADWidgetStyle.background }
                .environment(\.colorScheme, .dark)
                .widgetURL(URL(string: "qad://streaming"))
        }
        .configurationDisplayName("QAD Streaming")
        .description("See how many streams are active and what is playing.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .containerBackgroundRemovable(false)
    }
}

private struct QADNetworkWidget: Widget {
    let kind = "QADNetworkWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QADWidgetProvider(refreshKind: .network)) { entry in
            QADNetworkWidgetView(entry: entry)
                .containerBackground(for: .widget) { QADWidgetStyle.background }
                .environment(\.colorScheme, .dark)
                .widgetURL(URL(string: "qad://network"))
        }
        .configurationDisplayName("QAD Network")
        .description("View recent server download and upload throughput.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .containerBackgroundRemovable(false)
    }
}

@main
struct QADWidgetsBundle: WidgetBundle {
    var body: some Widget {
        QADServerWidget()
        QADStreamingWidget()
        QADNetworkWidget()
    }
}

#Preview(as: .systemSmall) {
    QADServerWidget()
} timeline: {
    QADWidgetEntry(date: .now, snapshot: .empty, nextRefreshAt: .now.addingTimeInterval(15 * 60))
}

#Preview(as: .systemMedium) {
    QADStreamingWidget()
} timeline: {
    QADWidgetEntry(date: .now, snapshot: .empty, nextRefreshAt: .now.addingTimeInterval(5 * 60))
}
