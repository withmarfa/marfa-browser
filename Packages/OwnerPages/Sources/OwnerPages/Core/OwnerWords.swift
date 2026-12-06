import Foundation
import Marfa

/// The words of the owner's pages that more than one model uses.
public enum OwnerWords {
    /// What a permission lets the app do, to finish "You haven’t allowed ...".
    public static func allowedTo(_ permission: InstancePermission) -> String {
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

    /// The title of a permission in a list of what an app or a key may do.
    public static func title(of permission: InstancePermission) -> String {
        switch permission {
        case .auditRead: String(localized: "Read the Audit Log", bundle: .module)
        case .backupsManage: String(localized: "Manage Backups", bundle: .module)
        case .blobsManage: String(localized: "Manage Files", bundle: .module)
        case .configManage: String(localized: "Change Settings", bundle: .module)
        case .connectorsManage: String(localized: "Manage Connectors", bundle: .module)
        case .grantsManage: String(localized: "Manage Apps", bundle: .module)
        case .instanceMaintain: String(localized: "Update and Maintain", bundle: .module)
        case .instanceRead: String(localized: "Read Server Status", bundle: .module)
        case .itemsPurge: String(localized: "Permanently Delete", bundle: .module)
        case .keysManage: String(localized: "Manage Keys", bundle: .module)
        case .keysMint: String(localized: "Make Keys", bundle: .module)
        case .schemaWrite: String(localized: "Change Types", bundle: .module)
        case .signInsManage: String(localized: "Manage Sign-Ins", bundle: .module)
        case .webhooksManage: String(localized: "Manage Webhooks", bundle: .module)
        }
    }

    /// How many of the owner's permissions something holds: "None", or "3 of 14".
    public static func permissionCount(_ held: Int, of total: Int = InstancePermission.allCases.count) -> String {
        held == 0
            ? String(localized: "None", bundle: .module) : String(localized: "\(held) of \(total)", bundle: .module)
    }

    /// When something was last used, in words: "Used today", or "Never used".
    public static func used(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date else { return String(localized: "Never used", bundle: .module) }
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Used today", bundle: .module) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return String(localized: "Used yesterday", bundle: .module)
        }
        let days = calendar.dateComponents([.day], from: date, to: now).day ?? 0
        if days > 0, days < 7 { return String(localized: "Used \(days) days ago", bundle: .module) }
        let day = date.formatted(.dateTime.day().month(.wide).year())
        return String(localized: "Used \(day)", bundle: .module)
    }
}
