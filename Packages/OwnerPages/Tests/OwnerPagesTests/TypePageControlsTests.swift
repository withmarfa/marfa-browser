import BrowserCore
import Marfa
import Testing

@testable import OwnerPages

/// The write controls of the type pages are held to `schema.write`, and the field draft and icon choices behave.
@Suite struct TypePageControlsTests {
    private let withoutWrite = LentGrants(held: [.instanceRead], scopes: nil)
    private let withWrite = LentGrants(held: [.schemaWrite], scopes: nil)

    /// Every type-page write control needs `schema.write`.
    ///
    /// The controls are New Type, the words, the icon, the fields and their add row, the feed window and Delete Type.
    /// Without the permission each is held back with the not-allowed tip, and with it each may act.
    @Test func everyTypeWriteControlNeedsSchemaWrite() {
        let tip = Words.permissionNotAllowedTo(Words.allowedTo(.schemaWrite))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: .schemaWrite, grants: withoutWrite) == tip)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: .schemaWrite, grants: withWrite) == nil)
    }

    /// A page that cannot reach its Marfa holds every write back with the offline line, whatever the grants.
    @Test func typeWritesWaitWhileTheMarfaIsNotAnswering() {
        #expect(
            OwnerWriteGate.blockedTip(for: .notAnswering(lastAnswered: nil), needs: .schemaWrite, grants: withWrite)
                == Words.failureOffline.string)
    }

    @Test func aChoiceFieldNeedsAChoice() {
        var draft = NewFieldDraft()
        draft.name = "light"
        draft.kind = "enum"
        #expect(!draft.isValid)
        draft.choices = " shade, part sun ,, full sun"
        #expect(draft.isValid)
        #expect(draft.choiceList == ["shade", "part sun", "full sun"])
    }

    @Test func aFieldNameIsALowerCaseIdentifier() {
        var draft = NewFieldDraft()
        draft.name = "Pot size"
        #expect(!draft.isValid)
        draft.name = "pot_size"
        #expect(draft.isValid)
    }

    @Test func theIconChoicesKeepTheTypesOwnIconFirstWhenItIsNotListed() {
        let listed = TypeIconChoice.options(current: "lucide:sprout")
        #expect(listed == TypeIconChoice.lucide)
        let other = TypeIconChoice.options(current: "simple-icons:github")
        #expect(other.first == "simple-icons:github")
        #expect(other.count == TypeIconChoice.lucide.count + 1)
        #expect(TypeIconChoice.name(of: "simple-icons:github") == "github")
    }
}
