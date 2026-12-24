import BrowserCore
import Testing

struct JSONPointerTests {
    @Test(arguments: [
        ("/properties/title", ["properties", "title"]), ("/tags/1", ["tags", "1"]), ("/a~1b/~01", ["a/b", "~1"]),
        ("/properties/", ["properties", ""]), ("limit", ["limit"]), ("", []),
    ])
    func aPointerLeadsThroughItsUnescapedSteps(pointer: String, steps: [String]) {
        #expect(JSONPointer.steps(pointer) == steps)
    }
}
