import SwiftUI

struct IslandView: View {
    nonisolated static let space = "island"
    @Environment(Island.self) private var island

    var body: some View {
        let shape = island.shape
        ZStack(alignment: .top) {
            Silhouette(shape: shape)
            ZStack(alignment: .top) { content }
                .frame(width: shape.size.width, height: shape.size.height, alignment: .top)
                .clipped()
        }
        // In full screen the notch is on its own again.
        .opacity(island.isFullScreen && island.mode == .resting ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
        .foregroundStyle(Palette.night.text)
    }

    @ViewBuilder private var content: some View {
        switch island.mode {
        case .resting: EmptyView()
        case .live(let live): LiveContent(live: live).transition(.opacity)
        case .alert(let session):
            SessionRow(session: session).padding(.horizontal, 10).padding(.top, island.notch.height + 2).transition(.opacity)
        case .open: OpenContent().transition(.opacity)
        }
    }
}

/// Black, with the top corners curving into the edge of the screen like the notch's own.
private struct Silhouette: View {
    let shape: IslandShape

    var body: some View {
        let body = shape.body ?? shape.top
        let isDetached = body.width > shape.top.width // below the menu bar, or over a full-screen app
        ZStack(alignment: .top) {
            if isDetached {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .frame(width: body.width, height: body.height - shape.top.height)
                    .padding(.top, shape.top.height)
                Rectangle().frame(width: shape.top.width, height: shape.top.height + 8)
            } else {
                UnevenRoundedRectangle(bottomLeadingRadius: shape.radius, bottomTrailingRadius: shape.radius, style: .continuous)
                    .frame(width: body.width, height: body.height)
            }
            if shape.top.width > 0, !isDetached {
                HStack(spacing: body.width) {
                    Ear().frame(width: 7, height: 7)
                    Ear().scaleEffect(x: -1).frame(width: 7, height: 7)
                }
            }
        }
        .foregroundStyle(.black)
    }
}

nonisolated private struct Ear: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: rect.maxX, y: 0))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addQuadCurve(to: .zero, control: CGPoint(x: rect.maxX, y: 0))
        }
    }
}

private struct LiveContent: View {
    let live: IslandState.Live
    @Environment(Island.self) private var island

    var body: some View {
        HStack(spacing: 0) {
            Group {
                switch live {
                case .needsYou(let session), .finished(let session): AppIconRow(apps: [session.icon])
                case .music: Cover(size: 20)
                }
            }
            .frame(width: IslandShape.wing)
            Spacer(minLength: 0)
            Group {
                switch live {
                case .needsYou: Circle().fill(Palette.night.attention).frame(width: 8, height: 8)
                case .finished: Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.night.accent)
                case .music: PlayingBars(isPlaying: island.track?.isPlaying ?? false).frame(width: 16, height: 14)
                }
            }
            .frame(width: IslandShape.wing)
        }
        .frame(width: island.notch.width + 2 * island.wing, height: island.notch.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch live {
        case .needsYou(let session): "\(session.title) needs you"
        case .finished(let session): "\(session.title) has finished"
        case .music: "Playing \(island.track?.title ?? "")"
        }
    }
}

private struct OpenContent: View {
    @Environment(Island.self) private var island

    var body: some View {
        VStack(spacing: 0) {
            ForEach(island.sessions) { SessionRow(session: $0) }
            if !island.sessions.isEmpty, island.track != nil {
                Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 10).frame(height: IslandShape.dividerHeight)
            }
            if let track = island.track { Player(track: track) }
        }
        .padding(.horizontal, 12).padding(.top, island.notch.height + 6)
        .frame(width: IslandShape.openWidth)
    }
}

private struct SessionRow: View {
    let session: Agents.Session
    @Environment(Island.self) private var island
    @Environment(Clock.self) private var clock

    var body: some View {
        HStack(spacing: 10) {
            AppIconRow(apps: [session.icon]).frame(width: 28, height: 28).background(Palette.night.disc, in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.title)
                Text("\(session.reason ?? session.product) · \(AgentTiles.age(since: session.since, now: max(clock.now, session.since)))")
                    .font(.system(size: 11)).foregroundStyle(Palette.night.textMuted)
            }
            Spacer(minLength: 0)
            Circle().fill(session.state == .needsYou ? Palette.night.attention : Palette.night.accent).frame(width: 7, height: 7)
        }
        .padding(.horizontal, 10)
        .frame(height: IslandShape.sessionHeight)
        .background(island.pointed == .session(session.id) ? Palette.night.hover : .clear, in: .rect(cornerRadius: 16, style: .continuous))
        .target(.session(session.id), in: island)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

private struct Player: View {
    let track: NowPlaying.Track

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Cover(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                    if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundStyle(Palette.night.textMuted) }
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    PlayerButton(target: .previous, symbol: "backward.fill", size: 14, name: "Previous")
                    PlayerButton(target: .playPause, symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 19, name: track.isPlaying ? "Pause" : "Play")
                    PlayerButton(target: .next, symbol: "forward.fill", size: 14, name: "Next")
                }
            }
            .frame(height: 44)
            TimelineView(.periodic(from: .now, by: track.isPlaying ? 1 : 3600)) { timeline in
                let position = track.position(at: timeline.date)
                HStack(spacing: 8) {
                    Text(Self.time(position))
                    if let duration = track.duration {
                        GeometryReader { space in
                            Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) {
                                Capsule().fill(Palette.night.accent).frame(width: space.size.width * min(position / duration, 1))
                            }
                        }
                        .frame(height: 4)
                        Text(Self.time(duration))
                    } else {
                        Spacer()
                    }
                }
                .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.night.textMuted)
            }
            .frame(height: 12)
        }
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 10)
        .frame(height: IslandShape.playerHeight)
    }

    private var subtitle: String? {
        let app = track.app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }?.deletingPathExtension().lastPathComponent
        let parts = [track.artist, app].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    nonisolated static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "" }
        let total = Int(max(seconds, 0)), rest = String(format: "%02d", total % 60)
        return total < 3600 ? "\(total / 60):\(rest)" : "\(total / 3600):\(String(format: "%02d", total / 60 % 60)):\(rest)"
    }
}

private struct PlayerButton: View {
    let target: Island.Target
    let symbol: String
    let size: CGFloat
    let name: String
    @Environment(Island.self) private var island

    var body: some View {
        Image(systemName: symbol).font(.system(size: size))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 34, height: 34)
            .background(island.pointed == target ? Palette.night.hover : .clear, in: .circle)
            .target(target, in: island)
            .accessibilityLabel(name).accessibilityAddTraits(.isButton)
    }
}

/// The cover, or the app's icon if there is none.
private struct Cover: View {
    let size: CGFloat
    @Environment(Island.self) private var island

    var body: some View {
        Group {
            if let cover = island.cover {
                Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill)
            } else if let url = island.track?.app.flatMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Four bars that move while something plays. Core Animation runs them, which costs Mirage nothing.
private struct PlayingBars: NSViewRepresentable {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        for (index, height) in [6.0, 12, 8, 14].enumerated() {
            let bar = CALayer()
            bar.backgroundColor = NSColor(Palette.night.accent).cgColor
            bar.cornerRadius = 1.25
            bar.frame = CGRect(x: Double(index) * 4.5, y: (14 - height) / 2, width: 2.5, height: height)
            view.layer?.addSublayer(bar)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        for (index, bar) in (view.layer?.sublayers ?? []).enumerated() {
            guard isPlaying, !reduceMotion else {
                bar.removeAllAnimations()
                continue
            }
            guard bar.animation(forKey: "play") == nil else { continue }
            let move = CABasicAnimation(keyPath: "transform.scale.y")
            (move.fromValue, move.toValue) = (0.4, 14 / bar.bounds.height)
            move.duration = [0.42, 0.33, 0.5, 0.38][index % 4]
            move.autoreverses = true
            move.repeatCount = .infinity
            move.isRemovedOnCompletion = false
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(move, forKey: "play")
        }
    }
}

private extension View {
    /// Tells the island where this is, measured from the middle of the top edge. The window handles the clicks.
    func target(_ target: Island.Target, in island: Island) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(IslandView.space)).offsetBy(dx: -IslandPanel.size.width / 2, dy: 0) } action: {
            island.targets[target] = $0
        }
        .onDisappear { island.targets[target] = nil }
    }
}
