import Foundation
import Marfa

/// The words of the owner's pages that more than one model uses.
enum OwnerWords {
    /// What a permission lets the app do, to finish "You haven’t allowed ...".
    static func allowedTo(_ permission: InstancePermission) -> String {
        switch permission {
        case .auditRead: String(localized: "reading the audit log", bundle: .module)
        case .backupsManage: String(localized: "managing backups", bundle: .module)
        case .blobsManage: String(localized: "managing stored files", bundle: .module)
        case .configManage: String(localized: "changing settings", bundle: .module)
        case .connectorsManage: String(localized: "managing connectors", bundle: .module)
        case .grantsManage: String(localized: "managing other apps’ access", bundle: .module)
        case .instanceMaintain: String(localized: "updating and maintaining your Marfa", bundle: .module)
        case .instanceRead: String(localized: "reading your Marfa’s health", bundle: .module)
        case .itemsPurge: String(localized: "deleting for good", bundle: .module)
        case .keysManage: String(localized: "managing every key", bundle: .module)
        case .keysMint: String(localized: "making keys", bundle: .module)
        case .schemaWrite: String(localized: "changing types", bundle: .module)
        case .signInsManage: String(localized: "managing your sign-ins", bundle: .module)
        case .webhooksManage: String(localized: "managing webhooks", bundle: .module)
        }
    }
}
