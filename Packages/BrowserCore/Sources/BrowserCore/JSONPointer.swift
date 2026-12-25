import Foundation

/// The JSON pointers (RFC 6901) a Marfa names the faults of a refusal by, such as `/properties/title`.
public enum JSONPointer {
    /// The member names and indexes `pointer` leads through, or none where it names the whole of what was sent.
    ///
    /// A fault in a query parameter or a header has its bare name, which is the one step.
    public static func steps(_ pointer: String) -> [String] {
        guard pointer.hasPrefix("/") else { return pointer.isEmpty ? [] : [pointer] }
        return pointer.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map {
            $0.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
        }
    }
}
