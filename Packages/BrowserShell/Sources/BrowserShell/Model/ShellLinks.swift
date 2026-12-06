import Foundation
import Marfa

/// The links an item can be shared by.
enum ShellLinks {
    /// The item's web address when the Marfa has given one, else its link into this app, or `nil` for an ID no link can
    /// name.
    static func share(instanceID: String, itemID: String, web: URL?) -> URL? {
        web ?? ItemAppLink(instanceID: instanceID, itemID: itemID)?.url
    }
}
