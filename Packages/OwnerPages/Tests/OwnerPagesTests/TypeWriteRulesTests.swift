import BrowserCore
import Marfa
import Testing

@testable import OwnerPages

/// The rules the type pages hold their writes to: the `schema.write` gate, the offline line, the field and icon choices,
/// and the grammar a new type's name must follow.
///
/// These check the gate's decision for the permission the type controls name, not the controls themselves; a control's
/// `ownerWriteControl(needs:)` is what applies it.
@Suite struct TypeWriteRulesTests {
    private let withoutWrite = LentGrants(held: [.instanceRead], scopes: nil)
    private let withWrite = LentGrants(held: [.schemaWrite], scopes: nil)

    /// Without `schema.write` the gate holds a type write back with the not-allowed tip, and with it the write may act.
    @Test func aTypeWriteNeedsSchemaWrite() {
        let tip = Words.permissionNotAllowedTo(Words.allowedTo(.schemaWrite))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite], grants: withoutWrite) == tip)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite], grants: withWrite) == nil)
    }

    /// A page that cannot reach its Marfa holds every write back with the offline line, whatever the grants.
    @Test func typeWritesWaitWhileTheMarfaIsNotAnswering() {
        #expect(
            OwnerWriteGate.blockedTip(for: .notAnswering(lastAnswered: nil), needs: [.schemaWrite], grants: withWrite)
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

    @Test func aNameAllowsHyphensAndUnderscoresInItsParts() {
        #expect(NewTypeDraft.isValidName("my-type"))
        #expect(NewTypeDraft.isValidName("my_type"))
        #expect(NewTypeDraft.isValidName("plant.fern-leaf.stem_2"))
    }

    @Test func aPartStartsWithALetterAndADigitIsAllowedAfterIt() {
        #expect(NewTypeDraft.isValidName("plant2"))
        #expect(!NewTypeDraft.isValidName("1plant"))
        #expect(!NewTypeDraft.isValidName("plant.2fern"))
        #expect(!NewTypeDraft.isValidName("-plant"))
        #expect(!NewTypeDraft.isValidName("_plant"))
    }

    @Test func aNameHasNoEmptyPartAndNoUpperCaseLetters() {
        #expect(!NewTypeDraft.isValidName("plant..fern"))
        #expect(!NewTypeDraft.isValidName("plant."))
        #expect(!NewTypeDraft.isValidName("Plant"))
        #expect(!NewTypeDraft.isValidName("plant/fern"))
    }

    /// The whole identifier is at most 128 characters, `user.` included, so a name is at most 123.
    @Test func theWholeIdentifierIsAtMost128CharactersWithUserInFront() {
        let longest = String(repeating: "a", count: 123)
        #expect(NewTypeDraft(name: longest, label: "Long").isValid)
        #expect(NewTypeDraft(name: longest, label: "Long").type.id.count == 128)
        #expect(!NewTypeDraft(name: longest + "a", label: "Long").isValid)
    }
}
