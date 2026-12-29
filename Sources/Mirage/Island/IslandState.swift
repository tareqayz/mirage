import Foundation

/// Decides what the island shows when. Only rules, no drawing, so that the tests can go through them.
nonisolated struct IslandState {
    typealias Session = Agents.Session

    enum Live: Equatable {
        case needsYou(Session)
        case finished(Session)
        case music
    }

    /// Shorter work isn't worth a message.
    static let longWork: TimeInterval = 60
    static let finishedTime: TimeInterval = 5
    static let alertTime: TimeInterval = 6
    static let pauseTime: TimeInterval = 10

    private var sessions: [String: Session] = [:]
    /// Since when each session has been at its task, including the times it waited for you.
    private var busySince: [String: Date] = [:]
    /// When each request was first seen. A session that asks again counts as a new request.
    private var requests: [String: (since: Date, seen: Date)] = [:]
    private var finished: (session: Session, until: Date)?
    private var isPlaying = false
    private var pausedAt = Date.distantPast

    mutating func update(_ next: [Session], at now: Date) {
        for session in next {
            let before = sessions[session.id]?.state
            if session.state == .idle {
                if let since = busySince.removeValue(forKey: session.id), before != nil, now.timeIntervalSince(since) >= Self.longWork {
                    finished = (session, now + Self.finishedTime)
                }
            } else if busySince[session.id] == nil {
                busySince[session.id] = session.since
            }
            if session.state != .needsYou {
                requests[session.id] = nil
            } else if requests[session.id]?.since != session.since {
                requests[session.id] = (session.since, now)
            }
        }
        sessions = Dictionary(next.map { ($0.id, $0) }) { first, _ in first }
        busySince = busySince.filter { sessions[$0.key] != nil }
        requests = requests.filter { sessions[$0.key] != nil }
        if let id = finished?.session.id, sessions[id]?.state != .idle { finished = nil }
    }

    mutating func update(isPlaying: Bool, hasTrack: Bool, at now: Date) {
        if self.isPlaying, !isPlaying { pausedAt = hasTrack ? now : .distantPast }
        self.isPlaying = isPlaying
    }

    /// The latest request first.
    private var waiting: Session? {
        requests.max { $0.value.seen < $1.value.seen }.flatMap { sessions[$0.key] }
    }

    func live(at now: Date) -> Live? {
        if let waiting { return .needsYou(waiting) }
        if let finished, now < finished.until { return .finished(finished.session) }
        return isPlaying || now < pausedAt + Self.pauseTime ? .music : nil
    }

    /// What may show over a full-screen app: a new request, for a few seconds.
    func alert(at now: Date) -> Session? {
        guard let waiting, let seen = requests[waiting.id]?.seen, now < seen + Self.alertTime else { return nil }
        return waiting
    }

    /// When the answers above change by themselves.
    func nextChange(after now: Date) -> Date? {
        let times = requests.values.map { $0.seen + Self.alertTime } + [finished?.until, isPlaying ? nil : pausedAt + Self.pauseTime].compactMap { $0 }
        return times.filter { $0 > now }.min()
    }
}

/// The black shape's size.
nonisolated struct IslandShape: Equatable {
    static let openWidth: CGFloat = 380
    static let alertWidth: CGFloat = 330
    static let wing: CGFloat = 40
    static let sessionHeight: CGFloat = 44
    static let dividerHeight: CGFloat = 17
    static let playerHeight: CGFloat = 84

    /// The part beside the camera, as high as the bar
    var top: CGSize
    /// The part that hangs below it, nil while closed
    var body: CGSize?
    var radius: CGFloat = 12

    var size: CGSize { CGSize(width: max(top.width, body?.width ?? 0), height: max(top.height, body?.height ?? 0)) }

    /// `point` is measured from the middle of the display's top edge.
    func contains(_ point: CGPoint) -> Bool {
        func isIn(_ size: CGSize) -> Bool { abs(point.x) <= size.width / 2 && point.y >= 0 && point.y <= size.height }
        // Below the menu bar the body starts under the top part.
        return isIn(top) || body.map { isIn($0) && (point.y >= top.height || top.width >= $0.width) } ?? false
    }

    /// How far the island may reach out on both sides without touching the bar's items, or 0 if that's too little to draw in.
    static func wing(leftGap: CGFloat, rightGap: CGFloat) -> CGFloat {
        min(leftGap, rightGap) - 8 >= wing ? wing : 0
    }

    static func openHeight(notch: CGFloat, sessions: Int, hasTrack: Bool) -> CGFloat {
        notch + 6 + CGFloat(sessions) * sessionHeight + (sessions > 0 && hasTrack ? dividerHeight : 0) + (hasTrack ? playerHeight : 0) + 12
    }
}
