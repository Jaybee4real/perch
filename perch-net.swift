import SwiftUI
import AppKit
import Network
import IOKit.ps
import UserNotifications

enum NetState: Equatable {
    case checking, online, offline, vpnNoInternet, signIn

    var title: String {
        switch self {
        case .checking: return "Checking…"
        case .online: return "Online"
        case .offline: return "Offline"
        case .vpnNoInternet: return "VPN on, no internet"
        case .signIn: return "Sign-in needed"
        }
    }

    var color: Color {
        switch self {
        case .checking: return .secondary
        case .online: return .green
        case .signIn: return .orange
        case .offline, .vpnNoInternet: return .red
        }
    }

    var isProblem: Bool { self != .checking && self != .online }

    var alertBody: String {
        switch self {
        case .offline: return "No connection could be reached."
        case .vpnNoInternet: return "Your VPN is connected, but nothing is reaching the internet."
        case .signIn: return "This network wants you to sign in first."
        case .checking, .online: return ""
        }
    }
}

enum ProbeResult { case reachable, signIn, unreachable }

struct NetJudge {
    static let failuresBeforeProblem = 2
    private(set) var failures = 0

    mutating func judge(_ result: ProbeResult, current: NetState, viaVPN: Bool) -> NetState {
        switch result {
        case .reachable:
            failures = 0
            return .online
        case .signIn:
            failures = 0
            return .signIn
        case .unreachable:
            failures += 1
            guard failures >= Self.failuresBeforeProblem else { return current }
            return viaVPN ? .vpnNoInternet : .offline
        }
    }

    mutating func reset() { failures = 0 }
}

struct NetRoute: Equatable {
    var connected = false
    var name = ""
    var label = "—"
    var viaVPN = false

    init() {}

    init(_ path: NWPath) {
        connected = path.status == .satisfied
        guard let first = path.availableInterfaces.first else { return }
        name = first.name
        viaVPN = ["utun", "ipsec", "ppp", "tun", "tap"].contains { first.name.hasPrefix($0) }
        if viaVPN { label = "VPN"; return }
        switch first.type {
        case .wifi: label = "Wi-Fi"
        case .wiredEthernet: label = "Ethernet"
        case .cellular: label = "Cellular"
        default: label = first.name
        }
    }
}

enum NetProbe {
    private static let signInCheck = URL(string: "http://captive.apple.com/hotspot-detect.html")!
    private static let fallbacks = [
        URL(string: "https://www.gstatic.com/generate_204")!,
        URL(string: "https://cloudflare.com/cdn-cgi/trace")!,
    ]

    static func session(timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = timeout
        return URLSession(configuration: config)
    }

    static func run() async -> ProbeResult {
        let session = session(timeout: 4)
        defer { session.finishTasksAndInvalidate() }
        var sawSignInPage = false
        if let (data, response) = try? await session.data(from: signInCheck),
           (response as? HTTPURLResponse)?.statusCode == 200 {
            if String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("success") { return .reachable }
            sawSignInPage = true
        }
        for url in fallbacks {
            if let (_, response) = try? await session.data(from: url),
               let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) { return .reachable }
        }
        return sawSignInPage ? .signIn : .unreachable
    }

    static func publicIP() async -> String? {
        let session = session(timeout: 5)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: URL(string: "https://api.ipify.org")!),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let address = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return IPv4Address(address) != nil || IPv6Address(address) != nil ? address : nil
    }

    static func downloadMbps() async -> Double? {
        let session = session(timeout: 30)
        defer { session.finishTasksAndInvalidate() }
        let started = Date()
        guard let (data, response) = try? await session.data(from: URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Double(data.count) * 8 / Date().timeIntervalSince(started) / 1_000_000
    }
}

struct DataUsage {
    private static let storeKey = "dataUsageByDay"
    private static let daysKept = 400
    private(set) var byDay: [String: UInt64]

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: NSNumber] ?? [:]
        byDay = saved.mapValues(\.uint64Value)
    }

    static func dayKey(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    mutating func add(_ bytes: UInt64, on date: Date = Date()) {
        byDay[Self.dayKey(date), default: 0] += bytes
    }

    func today(_ date: Date = Date()) -> UInt64 { byDay[Self.dayKey(date)] ?? 0 }

    func month(_ date: Date = Date()) -> UInt64 {
        let prefix = String(Self.dayKey(date).prefix(7))
        return byDay.filter { $0.key.hasPrefix(prefix) }.values.reduce(0, +)
    }

    mutating func save() {
        for day in byDay.keys.sorted().dropLast(Self.daysKept) { byDay[day] = nil }
        UserDefaults.standard.set(byDay.mapValues { NSNumber(value: $0) }, forKey: Self.storeKey)
    }
}

@MainActor
final class NetHealth: ObservableObject {
    @Published private(set) var state = NetState.checking
    @Published private(set) var route = NetRoute()
    @Published private(set) var publicIP: String?
    @Published private(set) var speedMbps: Double?
    @Published private(set) var isTestingSpeed = false
    @Published private(set) var usedToday = ""
    @Published private(set) var usedThisMonth = ""
    @AppStorage("netAlerts") var alertsOn = true
    @AppStorage("netChime") var chimeOn = true

    private static let alertID = "perch.internet"
    private static let settleTime: TimeInterval = 20
    private static let chimeVolume: Float = 0.35
    private let monitor = NWPathMonitor()
    private var judge = NetJudge()
    private var usage = DataUsage()
    private var lastBytes: UInt64?
    private var quietUntil = Date().addingTimeInterval(NetHealth.settleTime)
    private var announcedProblem = false
    private var probeLoop: Task<Void, Never>?
    private var chime: NSSound?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let route = NetRoute(path)
            Task { @MainActor in self?.routeChanged(route) }
        }
        monitor.start(queue: DispatchQueue(label: "perch.net.path"))
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.wokeUp() }
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recordUsage() }
        }
        recordUsage()
        restartProbing()
    }

    var menuBarWarning: String { state.isProblem ? "⚠ \(state.title)  " : "" }

    private func routeChanged(_ newRoute: NetRoute) {
        guard newRoute != route else { return }
        route = newRoute
        publicIP = nil
        restartProbing()
    }

    private func wokeUp() {
        quietUntil = Date().addingTimeInterval(Self.settleTime)
        state = .checking
        restartProbing()
    }

    private func restartProbing() {
        probeLoop?.cancel()
        judge.reset()
        probeLoop = Task { [weak self] in
            while !Task.isCancelled {
                let result = await NetProbe.run()
                guard !Task.isCancelled, let self else { return }
                self.apply(result)
                try? await Task.sleep(nanoseconds: self.secondsUntilNextProbe * 1_000_000_000)
            }
        }
    }

    private var secondsUntilNextProbe: UInt64 {
        if judge.failures > 0 || state.isProblem { return 4 }
        return Self.onBattery ? 25 : 10
    }

    private static var onBattery: Bool {
        IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }

    private func apply(_ result: ProbeResult) {
        let next = judge.judge(result, current: state, viaVPN: route.viaVPN)
        if next != state { state = next }
        announceIfNeeded()
    }

    private func announceIfNeeded() {
        if state == .online, announcedProblem {
            announcedProblem = false
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.alertID])
            announce(title: "Back online", body: "Your internet is working again.", sound: "Glass")
        } else if state.isProblem, !announcedProblem, Date() > quietUntil {
            announcedProblem = true
            announce(title: state.title, body: state.alertBody, sound: "Basso")
        }
    }

    private func announce(title: String, body: String, sound: String) {
        if chimeOn {
            chime = NSSound(named: sound)
            chime?.volume = Self.chimeVolume
            chime?.play()
        }
        guard alertsOn else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.alertID, content: content, trigger: nil))
    }

    func panelOpened() {
        guard publicIP == nil else { return }
        Task { publicIP = await NetProbe.publicIP() }
    }

    func testSpeed() {
        guard !isTestingSpeed else { return }
        isTestingSpeed = true
        Task {
            speedMbps = await NetProbe.downloadMbps()
            isTestingSpeed = false
        }
    }

    private func recordUsage() {
        let counters = PerchModel.netBytes()
        let total = counters.rx + counters.tx
        if let lastBytes, total > lastBytes {
            usage.add(total - lastBytes)
            usage.save()
        }
        lastBytes = total
        usedToday = PerchModel.bytes(usage.today())
        usedThisMonth = PerchModel.bytes(usage.month())
    }
}

struct NetHealthView: View {
    @EnvironmentObject var net: NetHealth

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Circle().fill(net.state.color).frame(width: 8, height: 8)
                Text(net.state.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(net.route.connected ? net.route.label : "Not connected").font(.caption).foregroundStyle(.secondary)
            }
            detail("Public IP", net.publicIP ?? "—", selectable: true)
            detail("Data used", "\(net.usedToday) today · \(net.usedThisMonth) this month")
            HStack {
                Text("Download speed").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let speed = net.speedMbps, !net.isTestingSpeed {
                    Text(String(format: "%.0f Mbps", speed)).font(.caption.weight(.medium).monospacedDigit())
                }
                Button(net.isTestingSpeed ? "Testing…" : "Test") { net.testSpeed() }
                    .controlSize(.mini)
                    .disabled(net.isTestingSpeed)
                    .help("Downloads 25 MB")
            }
            toggle("Alert me when the internet drops", $net.alertsOn)
            toggle("Play a quiet chime", $net.chimeOn)
        }
        .onAppear { net.panelOpened() }
    }

    private func detail(_ name: String, _ value: String, selectable: Bool = false) -> some View {
        HStack {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Spacer()
            if selectable {
                Text(value).font(.caption.weight(.medium).monospacedDigit()).textSelection(.enabled)
            } else {
                Text(value).font(.caption.weight(.medium).monospacedDigit())
            }
        }
    }

    private func toggle(_ name: String, _ isOn: Binding<Bool>) -> some View {
        HStack {
            Text(name).font(.caption)
            Spacer()
            Toggle(name, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}
