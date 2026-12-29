import SwiftUI

/// The agents' sessions by state, and the apps of the agents that don't say what they're doing.
struct AgentTiles: View {
    @Environment(Agents.self) private var agents
    @Environment(Clock.self) private var clock
    @Environment(Dropdowns.self) private var dropdowns
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            group("Needs you", .needsYou, limit: 4)
            group("Working", .working, limit: 5)
            group("Idle", .idle, limit: 3)
            if agents.sessions.isEmpty {
                Tile { TileHeader("Agents") { Text("No sessions").fontWeight(.regular).foregroundStyle(theme.palette.textMuted) } }
            }
            if !agents.apps.isEmpty {
                Tile {
                    TileCaption(title: "Apps")
                    ForEach(agents.apps.prefix(6)) { app in
                        TileRow("app.\(app.id)", height: 32, act: {
                            dropdowns.close()
                            agents.open(app)
                        }) {
                            AgentDisc(app: app.name)
                            Text(app.name)
                            Spacer()
                            if app.isRunning { Text("Open").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted) }
                        }
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: agents.sessions)
        .task { agents.refresh() }
    }

    @ViewBuilder private func group(_ title: String, _ state: Agents.Session.State, limit: Int) -> some View {
        let sessions = agents.sessions.filter { $0.state == state }
        if !sessions.isEmpty {
            Tile {
                TileCaption(title: title, value: sessions.count > limit ? "\(sessions.count)" : "")
                ForEach(sessions.prefix(limit)) { session in
                    TileRow("session.\(session.id)", height: 44, act: {
                        dropdowns.close()
                        agents.open(session)
                    }) {
                        AgentDisc(app: session.icon)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.title)
                            Text(detail(session)).font(.system(size: 11)).fontWeight(.regular).foregroundStyle(theme.palette.textMuted)
                        }
                        Spacer(minLength: 0)
                        Circle().fill(color(state)).frame(width: 7, height: 7).accessibilityHidden(true)
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private func detail(_ session: Agents.Session) -> String {
        "\(session.reason ?? session.product) · \(Self.age(since: session.since, now: max(clock.now, session.since)))"
    }

    private func color(_ state: Agents.Session.State) -> Color {
        switch state {
        case .needsYou: theme.palette.attention
        case .working: theme.palette.accent
        case .idle: theme.palette.disc
        }
    }

    nonisolated static func age(since: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(since) / 60)
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes) min"
        case ..<1440: "\(minutes / 60) h"
        default: "\(minutes / 1440) d"
        }
    }
}

/// An agent's logo on a round disc.
private struct AgentDisc: View {
    let app: String
    @Environment(Theme.self) private var theme

    var body: some View {
        AppIconRow(apps: [app])
            .frame(width: 26, height: 26)
            .background(theme.palette.disc, in: .circle)
            .padding(.leading, -4)
    }
}
