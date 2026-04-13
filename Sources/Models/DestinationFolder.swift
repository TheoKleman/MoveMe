import Foundation

struct DestinationFolder: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var path: String

    var url: URL { URL(fileURLWithPath: path) }

    init(id: UUID = UUID(), name: String, path: String) {
        self.id = id
        self.name = name
        self.path = path
    }

    // Backwards compatibility: ignore "description" field from old persisted data
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        path = try container.decode(String.self, forKey: .path)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, path
    }
}
