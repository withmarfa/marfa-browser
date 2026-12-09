import Marfa

/// Whether two texts hold the same UTF-8 bytes.
///
/// Swift's `String ==` compares by canonical equivalence, so `e` with an accent and the composed `é` are equal there. A test
/// of text held byte for byte compares with this, never with `==`.
func sameBytes(_ left: String?, _ right: String?) -> Bool {
    switch (left, right) {
    case (nil, nil): true
    case (let left?, let right?): left.utf8.elementsEqual(right.utf8)
    default: false
    }
}

/// The string a JSON value holds, or `nil` when it holds anything else.
func string(of value: JSONValue?) -> String? {
    guard case .string(let text)? = value else { return nil }
    return text
}
