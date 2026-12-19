import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes

/// The item counts by type, read from the copy.
struct CopyCounts: OwnerCountSource {
    let read: @Sendable (_ everyState: Bool) async throws -> [String: Int]

    func typeCounts(everyState: Bool) async throws -> [String: Int] { try await read(everyState) }
}

/// The tags in use, read from the copy.
protocol OwnerTagSource: Sendable {
    func tags() async throws -> TagReading
}

/// The tags in use, read from the copy.
struct CopyTags: OwnerTagSource {
    let read: @Sendable () async throws -> TagReading

    func tags() async throws -> TagReading { try await read() }
}

/// A type's whole definition, read from the Marfa the page is shown for, in the form a change sends back.
///
/// The Marfa answers a type as its definition with the revision it is at beside it. A change sends the definition
/// alone, so the answer is taken apart the same way: the definition is read as an update, and the revision is kept.
struct MarfaTypeDefinitions: TypeDefinitionSource {
    func definition(of id: String, on server: Server) async throws -> Components.Schemas.TypeDefinitionUpdate {
        let registered = try await Client(server).getType(path: .init(id: id)).ok.body.json
        let data = try JSONEncoder().encode(registered.value1)
        var update = try JSONDecoder().decode(Components.Schemas.TypeDefinitionUpdate.self, from: data)
        update.revision = registered.value2.revision
        return update
    }
}
