import Foundation
import Testing
@testable import Mirage

@Test func aQuietToolDoesNotHoldUpAnother() async throws {
    let quiet = Pipe(), busy = Pipe()
    let waiting = Task { for await _ in Shell.lines(of: quiet.fileHandleForReading) {} }
    try await Task.sleep(for: .milliseconds(100))
    let start = Date()
    Task {
        try await Task.sleep(for: .seconds(3))
        try quiet.fileHandleForWriting.close()
    }
    try busy.fileHandleForWriting.write(contentsOf: Data("one\ntwo\nthr".utf8))
    try busy.fileHandleForWriting.write(contentsOf: Data("ee".utf8))
    try busy.fileHandleForWriting.close()
    var lines: [String] = []
    for await line in Shell.lines(of: busy.fileHandleForReading) { lines.append(String(decoding: line, as: UTF8.self)) }
    #expect(lines == ["one", "two", "three"])
    #expect(Date().timeIntervalSince(start) < 2)
    await waiting.value
}
