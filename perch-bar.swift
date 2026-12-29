import SwiftUI
import AppKit
import Darwin

struct Project: Identifiable, Equatable {
    let name: String
    let port: String
    let cat: String
    let up: Bool
    var park: Bool = true
    var id: String { name }
}

struct CatGroup: Identifiable {
    let cat: String
    let items: [Project]
    var id: String { cat }
}

struct PinnedApp: Identifiable, Equatable {
    let name: String
    let spec: String
    let park: Bool       // true = parked on disconnect; false = exempt (stays in place)
    var id: String { name }
}

func appIconImage(_ name: String) -> NSImage? {
    if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name }),
       let icon = running.icon { return icon }
    let fm = FileManager.default
    for base in ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"] {
        let path = base + "/" + name + ".app"
        if fm.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
    }
    return nil
}

struct Agent: Identifiable, Equatable {
    let name: String
    let status: String   // working | blocked | idle
    let dir: String
    var id: String { name }
    var color: Color {
        switch status {
        case "working": return .green
        case "blocked": return .red
        default:        return .secondary
        }
    }
}

final class PerchModel: ObservableObject {
    @Published var projects: [Project] = []
    @Published var agents: [Agent] = []
    @Published var pinnedApps: [PinnedApp] = []
    @Published var parkOn = true
    @Published var loginOn = false
    @Published var laptopOnly = true
    @Published var waitingForAccess = false
    private var refreshStarted: Date?
    @Published var downText = "0"
    @Published var upText = "0"
    @Published var totalDown = "0 B"
    @Published var totalUp = "0 B"
    private var startRx: UInt64 = 0
    private var startTx: UInt64 = 0
    private var lastRx: UInt64 = 0
    private var lastTx: UInt64 = 0
    private var lastSample = Date()
    private var netTimer: Timer?
    @Published var downHistory: [Double] = []
    @Published var upHistory: [Double] = []
    @Published var latencyHistory: [Double] = []
    @Published var latencyText = "—"
    private var latencyTimer: Timer?
    private let perch = FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/perch"
    private let catOrder = ["metro", "landing", "web", "backend", "admin", "other"]
    private var timer: Timer?

    init() {
        updateApp()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.refresh() }
        let start = Self.netBytes(); lastRx = start.rx; lastTx = start.tx; startRx = start.rx; startTx = start.tx
        netTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.sampleNet() }
        measureLatency()
        latencyTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in self?.measureLatency() }
    }

    static func netBytes() -> (rx: UInt64, tx: UInt64) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, head != nil else { return (0, 0) }
        defer { freeifaddrs(head) }
        var ptr = head
        while let cur = ptr {
            defer { ptr = cur.pointee.ifa_next }
            let name = String(cString: cur.pointee.ifa_name)
            guard cur.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) else { continue }
            if name == "lo0" || name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("bridge") || name.hasPrefix("llw") { continue }
            if let raw = cur.pointee.ifa_data {
                let data = raw.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(data.ifi_ibytes)
                tx += UInt64(data.ifi_obytes)
            }
        }
        return (rx, tx)
    }

    static func rate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_000_000 { return String(format: "%.1fM", bytesPerSec / 1_000_000) }
        if bytesPerSec >= 1_000 { return String(format: "%.0fK", bytesPerSec / 1_000) }
        return "0"
    }

    static func bytes(_ n: UInt64) -> String {
        let d = Double(n)
        if d >= 1_000_000_000 { return String(format: "%.2f GB", d / 1_000_000_000) }
        if d >= 1_000_000 { return String(format: "%.1f MB", d / 1_000_000) }
        if d >= 1_000 { return String(format: "%.0f KB", d / 1_000) }
        return "\(n) B"
    }

    func sampleNet() {
        let now = Date()
        let elapsed = max(now.timeIntervalSince(lastSample), 0.1)
        let cur = Self.netBytes()
        let dRx = cur.rx >= lastRx ? Double(cur.rx - lastRx) : 0
        let dTx = cur.tx >= lastTx ? Double(cur.tx - lastTx) : 0
        lastRx = cur.rx; lastTx = cur.tx; lastSample = now
        let d = Self.rate(dRx / elapsed)
        let u = Self.rate(dTx / elapsed)
        downHistory.append(dRx / elapsed); if downHistory.count > 40 { downHistory.removeFirst() }
        upHistory.append(dTx / elapsed); if upHistory.count > 40 { upHistory.removeFirst() }
        if d != downText { downText = d }
        if u != upText { upText = u }
        let sd = Self.bytes(lastRx >= startRx ? lastRx - startRx : 0)
        let su = Self.bytes(lastTx >= startTx ? lastTx - startTx : 0)
        if sd != totalDown { totalDown = sd }
        if su != totalUp { totalUp = su }
    }

    func measureLatency() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/sbin/ping")
            proc.arguments = ["-c", "1", "-W", "1000", "1.1.1.1"]
            let pipe = Pipe(); proc.standardOutput = pipe; proc.standardError = FileHandle.nullDevice
            do { try proc.run() } catch { return }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            proc.waitUntilExit()
            var ms = -1.0
            if let r = out.range(of: "time=") {
                let rest = out[r.upperBound...]
                if let sp = rest.firstIndex(of: " ") { ms = Double(rest[..<sp]) ?? -1 }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if ms >= 0 {
                    self.latencyText = String(format: "%.0f ms", ms)
                    self.latencyHistory.append(ms)
                    if self.latencyHistory.count > 40 { self.latencyHistory.removeFirst() }
                } else { self.latencyText = "—" }
            }
        }
    }

    var running: [Project] { projects.filter { $0.up } }
    var blockedAgents: Int { agents.filter { $0.status == "blocked" }.count }

    var barText: String {
        let count = running.count
        let prefix = count > 0 ? "\(count)  " : ""
        let warn = blockedAgents > 0 ? "⚠\(blockedAgents)  " : ""
        return warn + prefix + "↓\(downText) ↑\(upText)"
    }

    var grouped: [CatGroup] {
        var byCat: [String: [Project]] = [:]
        for project in projects { byCat[project.cat, default: []].append(project) }
        return byCat.keys
            .sorted { (catOrder.firstIndex(of: $0) ?? 99) < (catOrder.firstIndex(of: $1) ?? 99) }
            .map { CatGroup(cat: $0, items: byCat[$0] ?? []) }
    }

    private func process(_ args: [String]) -> Process {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: perch)
        proc.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        proc.environment = env
        return proc
    }

    private func capture(_ args: [String]) -> String {
        let proc = process(args)
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func fire(_ args: [String]) {
        let proc = process(args)
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }

    func refresh() {
        if let started = refreshStarted {
            let blocked = Date().timeIntervalSince(started) > 6
            if blocked != waitingForAccess { waitingForAccess = blocked }
            return
        }
        refreshStarted = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let list = self.capture(["list", "--plain"])
            let park = self.capture(["set", "park"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let login = self.capture(["set", "login"]).trimmingCharacters(in: .whitespacesAndNewlines) == "on"
            let laptop = self.capture(["set", "laptop"]).trimmingCharacters(in: .whitespacesAndNewlines) != "off"
            let agentList = self.capture(["agents", "--plain"])
            let appList = self.capture(["apps", "--plain"])
            let parsed: [Project] = list.split(separator: "\n").compactMap { line in
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard fields.count >= 4 else { return nil }
                return Project(name: fields[0], port: fields[1], cat: fields[3], up: fields[2] == "up", park: fields.count >= 5 ? fields[4] != "off" : true)
            }
            let parsedAgents: [Agent] = agentList.split(separator: "\n").compactMap { line in
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard fields.count >= 2 else { return nil }
                return Agent(name: fields[0], status: fields[1], dir: fields.count >= 3 ? fields[2] : "")
            }
            let parsedApps: [PinnedApp] = appList.split(separator: "\n").compactMap { line in
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard fields.count >= 3 else { return nil }
                return PinnedApp(name: fields[0], spec: fields[1], park: fields[2] != "off")
            }
            DispatchQueue.main.async {
                self.refreshStarted = nil
                if self.waitingForAccess { self.waitingForAccess = false }
                if parsed != self.projects { self.projects = parsed }
                if parsedAgents != self.agents { self.agents = parsedAgents }
                if parsedApps != self.pinnedApps { self.pinnedApps = parsedApps }
                let on = park != "off"
                if on != self.parkOn { self.parkOn = on }
                if login != self.loginOn { self.loginOn = login }
                if laptop != self.laptopOnly { self.laptopOnly = laptop }
            }
        }
    }

    func setPark(_ on: Bool) {
        parkOn = on
        fire(["set", "park", on ? "on" : "off"])
    }

    func setLogin(_ on: Bool) {
        loginOn = on
        fire(["set", "login", on ? "on" : "off"])
    }

    func setLaptopOnly(_ on: Bool) {
        laptopOnly = on
        fire(["set", "laptop", on ? "on" : "off"])
    }

    func updateApp() {
        fire(["bar", "update"])
    }

    func setAppPark(_ app: String, _ on: Bool) {
        if let idx = pinnedApps.firstIndex(where: { $0.name == app }) {
            let existing = pinnedApps[idx]
            pinnedApps[idx] = PinnedApp(name: existing.name, spec: existing.spec, park: on)
        }
        fire(["apps", "park", app, on ? "on" : "off"])
    }

    func setProjectPark(_ name: String, _ on: Bool) {
        if let idx = projects.firstIndex(where: { $0.name == name }) {
            var updated = projects[idx]
            updated.park = on
            projects[idx] = updated
        }
        fire(["apps", "park", name, on ? "on" : "off"])
    }

    func act(_ args: [String]) {
        fire(args)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.refresh() }
    }
}

struct HoverRow<Content: View>: View {
    let action: () -> Void
    let content: () -> Content
    @State private var hovering = false

    init(action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
        .onHover { hovering = $0 }
    }
}

struct IconButton: View {
    let symbol: String
    let tip: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 26, height: 22)
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.14 : 0.06)))
        .onHover { hovering = $0 }
        .help(tip)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color
    var filled: Bool = false
    var maxValue: Double = 1

    var body: some View {
        GeometryReader { geo in
            let maxV = max(maxValue, 1)
            let n = max(values.count - 1, 1)
            let pts: [CGPoint] = values.enumerated().map { idx, v in
                CGPoint(x: geo.size.width * CGFloat(idx) / CGFloat(n),
                        y: geo.size.height * (1 - CGFloat(min(v / maxV, 1))) )
            }
            if pts.count > 1 {
                if filled {
                    Path { path in
                        path.move(to: CGPoint(x: pts.first!.x, y: geo.size.height))
                        for pt in pts { path.addLine(to: pt) }
                        path.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.30), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                }
                Path { path in
                    path.move(to: pts.first!)
                    for pt in pts.dropFirst() { path.addLine(to: pt) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            }
        }
    }
}

struct PerchPanel: View {
    @EnvironmentObject var model: PerchModel
    @State private var contentHeight: CGFloat = 0
    @State private var screenHeight: CGFloat = 0
    @State var pane = DetailPane.running
    @State var paneOpen = false
    @State var search = ""
    @FocusState var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    let panelWidth: CGFloat = 344
    private let previewLimit = 3

    var body: some View {
        HStack(spacing: 0) {
            mainPane
                .opacity(paneOpen ? 0 : 1)
                .disabled(paneOpen)
                .accessibilityHidden(paneOpen)
            detailPane
                .opacity(paneOpen ? 1 : 0)
                .disabled(!paneOpen)
                .accessibilityHidden(!paneOpen)
        }
        .offset(x: paneOpen ? -panelWidth : 0)
        .frame(width: panelWidth, height: panelHeight, alignment: .leading)
        .clipped()
        .background(LaptopLock(locked: model.laptopOnly) { height in
            if height != screenHeight { screenHeight = height }
        })
        .onAppear { model.refresh() }
        .onDisappear { closePane(animated: false) }
    }

    var panelHeight: CGFloat? {
        contentHeight > 0 && screenHeight > 0 ? min(contentHeight, screenHeight) : nil
    }

    var mainPane: some View {
        ScrollView(.vertical) {
            content.background(GeometryReader { proxy in
                Color.clear.preference(key: PanelHeightKey.self, value: proxy.size.height)
            })
        }
        .scrollIndicators(contentHeight > screenHeight ? .automatic : .hidden)
        .scrollDisabled(contentHeight <= screenHeight)
        .frame(width: panelWidth)
        .onPreferenceChange(PanelHeightKey.self) { height in
            if height > 0 { contentHeight = height }
        }
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            divider
            networkCard
            NetHealthView()
                .padding(.top, 9)
            divider
            runningSection
            divider
            agentsSection
            divider
            startSection
            divider
            parkToggle
            divider
            footer
        }
        .padding(14)
        .frame(width: panelWidth)
    }

    var divider: some View { Divider().padding(.vertical, 9) }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "bird.fill").font(.title3).foregroundStyle(.tint)
            Text("perch").font(.system(size: 15, weight: .bold))
            Spacer()
            Text(model.running.isEmpty ? "idle" : "\(model.running.count) running")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(model.running.isEmpty ? Color.secondary.opacity(0.15) : Color.green.opacity(0.18)))
                .foregroundStyle(model.running.isEmpty ? Color.secondary : Color.green)
        }
    }

    func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(.secondary)
            .tracking(0.7)
            .padding(.horizontal, 10)
            .padding(.bottom, 3)
    }

    var netScale: Double { max((model.downHistory + model.upHistory).max() ?? 1, 1) }
    var latencyColor: Color {
        guard let last = model.latencyHistory.last else { return .secondary }
        return last < 60 ? .green : (last < 150 ? .orange : .red)
    }

    var networkCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("NETWORK").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.secondary).tracking(0.7)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(latencyColor)
                    Text(model.latencyText).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(latencyColor)
                }
            }
            ZStack {
                Sparkline(values: model.downHistory, color: .blue, filled: true, maxValue: netScale)
                Sparkline(values: model.upHistory, color: .green, filled: false, maxValue: netScale)
                if model.downHistory.count < 2 {
                    Text("sampling…").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .frame(height: 46)
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.045)))
            HStack(spacing: 0) {
                netStat(symbol: "arrow.down", color: .blue, rate: model.downText, total: model.totalDown)
                Rectangle().fill(Color.primary.opacity(0.09)).frame(width: 1, height: 30)
                netStat(symbol: "arrow.up", color: .green, rate: model.upText, total: model.totalUp)
            }
        }
    }

    func netStat(symbol: String, color: Color, rate: String, total: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
                Text(rate + "/s").font(.system(size: 15, weight: .semibold).monospacedDigit())
            }
            Text(total + " total").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    var runningSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            sectionTitle("RUNNING")
            if model.waitingForAccess {
                Text("Waiting for macOS. If it asks whether Perch may use your Documents folder, click Allow.")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            } else if model.running.isEmpty {
                Text("No servers running")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            } else {
                ForEach(model.running.prefix(previewLimit)) { runningRow($0) }
                if model.running.count > previewLimit {
                    MoreRow(title: "View all \(model.running.count) running") { open(.running) }
                }
            }
        }
    }

    var agentsSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                sectionTitle("AGENTS")
                Spacer()
                if model.blockedAgents > 0 {
                    Text("\(model.blockedAgents) blocked")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.red.opacity(0.18)))
                        .foregroundStyle(.red)
                        .padding(.trailing, 10)
                }
            }
            if model.agents.isEmpty {
                Text("No agents running")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            } else {
                ForEach(model.agents.prefix(previewLimit)) { agentRow($0) }
                if model.agents.count > previewLimit {
                    MoreRow(title: "View all \(model.agents.count) agents") { open(.agents) }
                }
                HoverRow(action: { model.act(["cockpit"]) }) {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack").foregroundStyle(.tint)
                        Text("Open cockpit").font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Text("all agents · one terminal").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var startSection: some View {
        MoreRow(title: "Start a project", symbol: "play.circle", count: model.projects.count) { open(.projects) }
    }

    var parkToggle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { model.parkOn }, set: { model.setPark($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Park windows when a monitor unplugs").font(.system(size: 12.5, weight: .medium))
                    Text("Hides any managed window — terminals and pinned apps — that gets dumped onto the laptop screen, and restores it on reconnect.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Button { model.act(["gui"]) } label: {
                Label("See how windows are organized", systemImage: "rectangle.3.group")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)

            parkExemptions
        }
        .padding(.horizontal, 10)
    }

    var parkExemptions: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("KEEP IN PLACE — turn one off so it isn't parked")
                .font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary).tracking(0.4)
                .padding(.top, 8)

            ForEach(model.pinnedApps.prefix(previewLimit)) { appRow($0) }
            if model.pinnedApps.count > previewLimit {
                MoreRow(title: "View all \(model.pinnedApps.count) apps") { open(.apps) }
            }
            MoreRow(title: "Terminals", symbol: "terminal.fill", count: model.running.count) { open(.terminals) }
        }
    }

    func exemptRow(name: String, subtitle: String, nsIcon: NSImage?, symbol: String,
                   isParked: Bool, toggle: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 9) {
            Group {
                if let icon = nsIcon { Image(nsImage: icon).resizable() }
                else { Image(systemName: symbol).resizable().scaledToFit().foregroundStyle(.secondary) }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(isParked ? subtitle : "stays in place on disconnect")
                    .font(.caption).foregroundStyle(isParked ? Color.secondary : Color.orange).lineLimit(1)
            }
            Spacer(minLength: 6)
            if !isParked {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.orange)
            }
            Toggle("", isOn: Binding(get: { isParked }, set: { on in toggle(on) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(isParked ? Color.primary.opacity(0.05) : Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(isParked ? Color.clear : Color.orange.opacity(0.35), lineWidth: 1))
    }

    var footer: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                footButton("Place all", "rectangle.3.group", ["place"])
                footButton("Favorites", "star", ["fav", "go"])
            }
            HStack(spacing: 6) {
                footButton("Dashboard", "globe", ["gui"])
                footButton("Stop all", "xmark.octagon", ["killall"], destructive: true)
            }
            Toggle("Open Perch at login", isOn: Binding(get: { model.loginOn }, set: { model.setLogin($0) }))
                .font(.caption)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .padding(.top, 3)
            Toggle("Open only on the laptop screen", isOn: Binding(get: { model.laptopOnly }, set: { model.setLaptopOnly($0) }))
                .font(.caption)
                .toggleStyle(.switch)
                .controlSize(.mini)
            Button { NSApp.terminate(nil) } label: {
                Text("Quit Perch").font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.top, 3)
        }
    }

    func footButton(_ label: String, _ symbol: String, _ args: [String], destructive: Bool = false) -> some View {
        Button { model.act(args) } label: {
            Label(label, systemImage: symbol)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(destructive ? .red : .accentColor)
    }
}

@main
struct PerchApp: App {
    @StateObject private var model = PerchModel()
    @StateObject private var net = NetHealth()

    var body: some Scene {
        MenuBarExtra {
            PerchPanel().environmentObject(model).environmentObject(net)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "bird.fill")
                Text(net.menuBarWarning + model.barText)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
        .menuBarExtraStyle(.window)
    }
}
