import SwiftUI

enum DetailPane {
    case running, projects, terminals, agents, apps

    var title: String {
        switch self {
        case .running: return "Running"
        case .projects: return "Start a project"
        case .terminals: return "Terminals to park"
        case .agents: return "Agents"
        case .apps: return "Apps to park"
        }
    }

    var searchPrompt: String {
        switch self {
        case .running, .projects: return "Search by name, port or type"
        case .terminals: return "Search terminals"
        case .agents: return "Search by name or status"
        case .apps: return "Search apps"
        }
    }

    var emptyText: String {
        switch self {
        case .running: return "No servers running"
        case .projects: return "No projects registered"
        case .terminals: return "No open terminals"
        case .agents: return "No agents running"
        case .apps: return "No pinned apps"
        }
    }
}

struct MoreRow: View {
    let title: String
    var symbol: String?
    var count: Int?
    let action: () -> Void

    var body: some View {
        HoverRow(action: action) {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Text(title).font(.system(size: 12.5, weight: .medium))
                Spacer()
                if let count {
                    Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }
}

extension PerchPanel {
    var slide: Animation? { reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.9) }

    func open(_ target: DetailPane) {
        search = ""
        pane = target
        withAnimation(slide) { paneOpen = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { searchFocused = paneOpen }
    }

    func closePane(animated: Bool = true) {
        searchFocused = false
        withAnimation(animated ? slide : nil) { paneOpen = false }
    }

    func matches(_ values: String...) -> Bool {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || values.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    var foundRunning: [Project] { model.running.filter { matches($0.name, $0.port, $0.cat) } }
    var foundAgents: [Agent] { model.agents.filter { matches($0.name, $0.status) } }
    var foundApps: [PinnedApp] { model.pinnedApps.filter { matches($0.name) } }
    var foundGroups: [CatGroup] {
        model.grouped.compactMap { group in
            let items = group.items.filter { matches($0.name, $0.port, $0.cat) }
            return items.isEmpty ? nil : CatGroup(cat: group.cat, items: items)
        }
    }

    var paneTotal: Int {
        switch pane {
        case .running, .terminals: return model.running.count
        case .projects: return model.projects.count
        case .agents: return model.agents.count
        case .apps: return model.pinnedApps.count
        }
    }

    var paneHasResults: Bool {
        switch pane {
        case .running, .terminals: return !foundRunning.isEmpty
        case .projects: return !foundGroups.isEmpty
        case .agents: return !foundAgents.isEmpty
        case .apps: return !foundApps.isEmpty
        }
    }

    var detailPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            paneHeader
            searchField
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 3) {
                    if paneHasResults {
                        paneRows
                    } else {
                        Text(paneTotal == 0 ? pane.emptyText : "Nothing matches “\(search)”")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
            }
            .id(pane)
        }
        .padding(14)
        .frame(width: panelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    var paneHeader: some View {
        ZStack {
            Text(pane.title).font(.system(size: 14, weight: .bold))
            HStack {
                Button { closePane() } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.vertical, 5).padding(.trailing, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(paneTotal)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
            TextField(pane.searchPrompt, text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.07)))
    }

    @ViewBuilder var paneRows: some View {
        switch pane {
        case .running: ForEach(foundRunning) { runningRow($0) }
        case .agents: ForEach(foundAgents) { agentRow($0) }
        case .apps: ForEach(foundApps) { appRow($0) }
        case .terminals: ForEach(foundRunning) { terminalRow($0) }
        case .projects:
            ForEach(foundGroups) { group in
                sectionTitle(group.cat.uppercased()).padding(.top, 6)
                ForEach(group.items) { projectRow($0) }
            }
        }
    }

    func runningRow(_ project: Project) -> some View {
        HStack(spacing: 10) {
            Circle().fill(Color.green).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(project.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .help(project.name)
                Text("\(project.port)  ·  \(project.cat)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            IconButton(symbol: "arrow.clockwise", tip: "Restart in its tab") { model.act([project.name]) }
            IconButton(symbol: "safari", tip: "Open in browser") { model.act(["open", project.name]) }
            IconButton(symbol: "stop.fill", tip: "Stop") { model.act(["stop", project.name]) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.045)))
    }

    func agentRow(_ agent: Agent) -> some View {
        HStack(spacing: 10) {
            Circle().fill(agent.color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(agent.name).font(.system(size: 13, weight: .semibold))
                Text(agent.status).font(.caption).foregroundStyle(agent.status == "blocked" ? .red : .secondary)
            }
            Spacer()
            IconButton(symbol: "rectangle.stack", tip: "Open cockpit (all agents in one terminal)") { model.act(["cockpit"]) }
            IconButton(symbol: "arrow.clockwise", tip: "Restart this agent") { model.act(["agent", "restart", agent.name]) }
            IconButton(symbol: "stop.fill", tip: "Stop") { model.act(["agent", "stop", agent.name]) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(agent.status == "blocked" ? Color.red.opacity(0.08) : Color.primary.opacity(0.045)))
    }

    func projectRow(_ project: Project) -> some View {
        HoverRow(action: { model.act([project.name]) }) {
            HStack(spacing: 10) {
                Circle().fill(project.up ? Color.green : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
                Text(project.name).font(.system(size: 12.5))
                Spacer()
                if project.port != "-" {
                    Text(project.port).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }

    func appRow(_ app: PinnedApp) -> some View {
        exemptRow(name: app.name, subtitle: "app · display \(app.spec)", nsIcon: appIconImage(app.name),
                  symbol: "app.dashed", isParked: app.park) { model.setAppPark(app.name, $0) }
    }

    func terminalRow(_ project: Project) -> some View {
        exemptRow(name: project.name, subtitle: "terminal · \(project.cat)", nsIcon: nil,
                  symbol: "terminal.fill", isParked: project.park) { model.setProjectPark(project.name, $0) }
    }
}
