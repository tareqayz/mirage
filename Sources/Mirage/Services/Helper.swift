import AppKit
import Observation

/// "Mirage Helper", a shortcut in the Shortcuts app. macOS gives other apps no way to switch Focus or Low Power Mode, but
/// Shortcuts can. Mirage writes the shortcut, macOS signs it, and you add it with one click.
///
/// What it does depends on its input: "focus?" answers with the name of the current Focus, "on:<id>" and "off:<id>" switch
/// one, "lowpower:on" and "lowpower:off" switch Low Power Mode. The Focus action can't take its Focus from a variable, so
/// there is a branch for each.
@Observable final class Helper {
    /// Shortcuts names a shortcut after its file.
    nonisolated static let name = "Mirage Helper"
    private(set) var isInstalled = false

    func check() async {
        let list = await Shell.run("/usr/bin/shortcuts", ["list"])
        guard list.status == 0 else { return }
        isInstalled = list.text.split(separator: "\n").contains { $0 == Self.name }
    }

    /// Returns what the shortcut answered, or nil if it failed.
    func run(_ input: String) async -> String? {
        guard isInstalled else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "mirage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let question = folder.appending(path: "input.txt"), answer = folder.appending(path: "output.txt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(input.utf8).write(to: question)
        } catch { return nil }
        let result = await Shell.run("/usr/bin/shortcuts", ["run", Self.name, "-i", question.path, "-o", answer.path, "--output-type", "public.plain-text"], timeout: 30)
        guard result.status == 0 else { return nil }
        return (try? String(contentsOf: answer, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Opens the shortcut in the Shortcuts app, which asks whether to add it. Then waits up to two minutes for that.
    func install(_ modes: [Focus.Mode]) async -> Bool {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mirage-helper")
        let unsigned = folder.appending(path: "unsigned.shortcut"), signed = folder.appending(path: "\(Self.name).shortcut")
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: Self.shortcut(modes), format: .binary, options: 0).write(to: unsigned)
        } catch { return false }
        let result = await Shell.run("/usr/bin/shortcuts", ["sign", "-i", unsigned.path, "-o", signed.path], timeout: 60)
        guard result.status == 0, FileManager.default.fileExists(atPath: signed.path) else { return false }
        NSWorkspace.shared.open(signed)
        for _ in 0..<40 where !isInstalled {
            try? await Task.sleep(for: .seconds(3))
            await check()
        }
        return isInstalled
    }

    nonisolated static func shortcut(_ modes: [Focus.Mode]) -> [String: Any] {
        func action(_ name: String, _ parameters: [String: Any]) -> [String: Any] {
            ["WFWorkflowActionIdentifier": "is.workflow.actions.\(name)", "WFWorkflowActionParameters": parameters]
        }
        func output(_ id: String, _ name: String) -> [String: Any] {
            ["WFSerializationType": "WFTextTokenString",
             "Value": ["string": "\u{FFFC}", "attachmentsByRange": ["{0, 1}": ["Type": "ActionOutput", "OutputUUID": id, "OutputName": name]]] as [String: Any]]
        }
        let input = UUID().uuidString, current = UUID().uuidString
        func when(_ value: String, _ body: [[String: Any]]) -> [[String: Any]] {
            let group = UUID().uuidString
            let variable: [String: Any] = ["WFSerializationType": "WFTextTokenAttachment",
                                           "Value": ["Type": "ActionOutput", "OutputUUID": input, "OutputName": "Updated Text"]]
            return [action("conditional", ["GroupingIdentifier": group, "WFControlFlowMode": 0, "WFCondition": 4, "WFConditionalActionString": value,
                                           "WFInput": ["Type": "Variable", "Variable": variable] as [String: Any]])]
                + body + [action("conditional", ["GroupingIdentifier": group, "WFControlFlowMode": 2])]
        }
        func set(_ mode: Focus.Mode, _ isOn: Bool) -> [String: Any] {
            var parameters: [String: Any] = ["Enabled": isOn ? 1 : 0]
            // Do Not Disturb is what the action does without a Focus.
            if mode.id != Focus.Mode.doNotDisturb.id { parameters["FocusModes"] = ["Identifier": mode.id, "DisplayString": mode.name] }
            return action("dnd.set", parameters)
        }
        var actions = [action("text.trimwhitespace", ["UUID": input, "WFInput": [
            "WFSerializationType": "WFTextTokenString",
            "Value": ["string": "\u{FFFC}", "attachmentsByRange": ["{0, 1}": ["Type": "ExtensionInput"]]] as [String: Any]] as [String: Any]])]
        actions += when("focus?", [action("dnd.getfocus", ["UUID": current]), action("output", ["WFOutput": output(current, "Focus")])])
        for mode in modes {
            actions += when("on:\(mode.id)", [set(mode, true)])
            actions += when("off:\(mode.id)", [set(mode, false)])
        }
        actions += when("lowpower:on", [action("lowpowermode.set", ["OnValue": true])])
        actions += when("lowpower:off", [action("lowpowermode.set", ["OnValue": false])])
        return [
            "WFWorkflowClientVersion": "2607.0.4", "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": 2071128575, "WFWorkflowIconGlyphNumber": 59782],
            "WFWorkflowImportQuestions": [String](), "WFWorkflowTypes": [String](), "WFQuickActionSurfaces": [String](),
            "WFWorkflowHasShortcutInputVariables": true,
            "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFGenericFileContentItem"],
            "WFWorkflowOutputContentItemClasses": ["WFStringContentItem"], "WFWorkflowActions": actions,
        ]
    }
}
