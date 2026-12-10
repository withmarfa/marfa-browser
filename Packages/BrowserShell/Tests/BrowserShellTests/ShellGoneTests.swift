import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Testing

@testable import BrowserShell

/// A sheet outlives the window that opened it: its window's shell is gone by the time it saves as it goes, so the save
/// must not depend on the shell.
@MainActor
struct ShellGoneTests {
    /// What a test keeps once the rig, and with it the window's shell, is gone.
    private struct Left {
        let backend: FakeBackend
        let unsaved: UnsavedText
        let told: ToldReports
        weak var shell: ShellModel?
    }

    private func left(_ rig: Rig) -> Left {
        let unsaved = rig.model.services.unsavedText
        return Left(backend: rig.backend, unsaved: unsaved, told: ToldReports(unsaved), shell: rig.model)
    }

    private func nameSheet(_ kind: NameSheetKind, text: String, refusal: String? = nil) throws -> (NameSheetModel, Left)
    {
        let rig = try Rig(world: [.make("a")], place: .collection("c1"))
        rig.backend.organiseRefusal = refusal
        rig.model.sync()
        let sheet = rig.model.sheets.nameSheetModel(for: kind)
        sheet.appear()
        sheet.text = text
        return (sheet, left(rig))
    }

    @Test(arguments: [
        NameSheetKind.saveAsView, .newCollection, .renameCollection(id: "c1", current: "Lisbon", version: 7),
        .addWebAddress,
    ])
    func aNameSheetSavesAfterItsShellHasGone(_ kind: NameSheetKind) async throws {
        let text = kind == .addWebAddress ? "https://example.com/a" : "Porto"
        let (sheet, left) = try nameSheet(kind, text: text)
        try #require(left.shell == nil, "The window's shell has gone.")

        await sheet.disappear()?.value

        let written =
            left.backend.savedViews.map(\.title) + left.backend.collectionsMade
            + left.backend.renamedCollections.map(\.title) + left.backend.addresses.map(\.absoluteString)
        #expect(written == [text])
        #expect(left.unsaved.count == 0)
        #expect(left.told.reports.isEmpty)
    }

    @Test func aNameSheetRefusedAfterItsShellHasGoneIsReportedWithItsText() async throws {
        let (sheet, left) = try nameSheet(.newCollection, text: "Porto", refusal: "No.")
        try #require(left.shell == nil)

        await sheet.disappear()?.value

        let report = try #require(left.told.reports.first)
        #expect(report.text == "Porto")
        #expect(report.failures == [.init(name: Words.newCollection, reason: "No.")])
        #expect(left.unsaved.count == 1)
    }

    private func changeType(refusal: String? = nil) async throws -> (ChangeTypeModel, Left) {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.backend.typeList = [
            TypeEntry(id: "app.plant", label: "Plant", plural: "Plants"),
            TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        ]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.marfa.catalog.read()
        rig.model.sync()
        let model = rig.model.sheets.changeTypeModel(for: ChangeTypeTarget(itemID: "a"))
        model.appear()
        for _ in 0..<200 where model.isReading || model.current == nil { try await Task.sleep(for: .milliseconds(10)) }
        model.selected = "app.plant"
        for _ in 0..<200 where model.isReading || model.fields.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.values["species"] = "Pteridium"
        rig.backend.organiseRefusal = refusal
        return (model, left(rig))
    }

    @Test func changeTypeChangesTheTypeAfterItsShellHasGone() async throws {
        let (model, left) = try await changeType()
        try #require(left.shell == nil)

        await model.disappear()?.value

        #expect(left.backend.changedTypes.first?.type == "app.plant")
        #expect(left.backend.changedTypes.first?.fields == ["species": "Pteridium"])
        #expect(left.unsaved.count == 0)
        #expect(left.told.reports.isEmpty)
    }

    @Test func changeTypeRefusedAfterItsShellHasGoneIsReportedWithWhatWasTyped() async throws {
        let (model, left) = try await changeType(refusal: "No.")
        try #require(left.shell == nil)

        await model.disappear()?.value

        let report = try #require(left.told.reports.first)
        #expect(report.text == "Species: Pteridium")
        #expect(report.failures.map(\.reason) == ["No."])
        #expect(left.unsaved.count == 1)
    }

    private func addTagSheet() async throws -> (TagPickerModel, Left) {
        let rig = try Rig(world: [.make("a"), .make("b")])
        let picker = await rig.model.sheets.tagPickerModel(for: TagSheetTarget(ids: ["a", "b"]))
        picker.query = "lisbon-2027"
        return (picker, left(rig))
    }

    @Test func aTagChosenOnTheAddTagSheetIsMadeAfterItsShellHasGone() async throws {
        let (picker, left) = try await addTagSheet()
        try #require(left.shell == nil)
        let row = try #require(picker.rows.first { $0.id == TagPickerModel.newID })

        await picker.choose(row)
        await picker.disappear()?.value

        #expect(left.backend.applied.map(\.1) == [["a", "b"]])
        #expect(picker.problem == nil)
        #expect(left.unsaved.count == 0)
        #expect(left.told.reports.isEmpty)
    }
}
