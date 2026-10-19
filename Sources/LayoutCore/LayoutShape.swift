import Foundation

public struct LayoutShape: Identifiable, Hashable, Sendable, Codable {
    public var sourceProperties: [LayoutProperty] = []
    public let id: UUID
    public var layer: LayoutLayerID
    public var netID: UUID?
    public var geometry: LayoutGeometry
    public var properties: [String: String]

    public init(
        id: UUID = UUID(),
        layer: LayoutLayerID,
        netID: UUID? = nil,
        geometry: LayoutGeometry,
        properties: [String: String] = [:]
    ) {
        self.id = id
        self.layer = layer
        self.netID = netID
        self.geometry = geometry
        self.properties = properties
    }

    public init(
        id: UUID = UUID(),
        layer: LayoutLayerID,
        netID: UUID? = nil,
        geometry: LayoutGeometry,
        properties: [String: String]? = nil,
        sourceProperties: [LayoutProperty]
    ) {
        self.sourceProperties = sourceProperties
        self.id = id
        self.layer = layer
        self.netID = netID
        self.geometry = geometry
        self.properties = properties ?? LayoutProperty.projection(of: sourceProperties)
    }

    private enum CodingKeys: String, CodingKey {
        case sourceProperties, id, layer, netID, geometry, properties
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceProperties = try container.decodeIfPresent([LayoutProperty].self, forKey: .sourceProperties) ?? []
        id = try container.decode(UUID.self, forKey: .id)
        layer = try container.decode(LayoutLayerID.self, forKey: .layer)
        netID = try container.decodeIfPresent(UUID.self, forKey: .netID)
        geometry = try container.decode(LayoutGeometry.self, forKey: .geometry)
        properties = try container.decode([String: String].self, forKey: .properties)
    }
}
