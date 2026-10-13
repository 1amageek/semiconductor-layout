import Foundation

public struct LayoutPin: Identifiable, Hashable, Sendable, Codable {
    public var sourceProperties: [LayoutProperty] = []
    public let id: UUID
    public var name: String
    public var position: LayoutPoint
    public var size: LayoutSize
    public var layer: LayoutLayerID
    public var netID: UUID?
    public var role: LayoutPinRole
    /// Declared source direction, independent of device role; unspecified native pins remain nil.
    public var direction: LayoutPinDirection?

    public init(
        id: UUID = UUID(),
        name: String,
        position: LayoutPoint,
        size: LayoutSize,
        layer: LayoutLayerID,
        netID: UUID? = nil,
        role: LayoutPinRole = .signal,
        direction: LayoutPinDirection? = nil
    ) {
        self.id = id
        self.name = name
        self.position = position
        self.size = size
        self.layer = layer
        self.netID = netID
        self.role = role
        self.direction = direction
    }

    public init(
        id: UUID = UUID(),
        name: String,
        position: LayoutPoint,
        size: LayoutSize,
        layer: LayoutLayerID,
        netID: UUID? = nil,
        role: LayoutPinRole = .signal,
        direction: LayoutPinDirection? = nil,
        sourceProperties: [LayoutProperty]
    ) {
        self.sourceProperties = sourceProperties
        self.id = id
        self.name = name
        self.position = position
        self.size = size
        self.layer = layer
        self.netID = netID
        self.role = role
        self.direction = direction
    }

    /// Returns world extents; arbitrary-angle pins remain axis-aligned envelopes.
    public func transformed(by transforms: [LayoutTransform]) -> LayoutPin {
        guard !transforms.isEmpty else { return self }
        var result = self
        var geometry = LayoutGeometry.rect(LayoutRect(
            origin: LayoutPoint(x: position.x - size.width / 2, y: position.y - size.height / 2),
            size: size
        ))
        for transform in transforms.reversed() {
            result.position = transform.apply(to: result.position)
            geometry = geometry.transformed(by: transform)
        }
        result.size = LayoutGeometryAnalysis.boundingBox(for: geometry).size
        return result
    }
    private enum CodingKeys: String, CodingKey {
        case id, name, position, size, layer, netID, role, direction, sourceProperties
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        position = try container.decode(LayoutPoint.self, forKey: .position)
        size = try container.decode(LayoutSize.self, forKey: .size)
        layer = try container.decode(LayoutLayerID.self, forKey: .layer)
        netID = try container.decodeIfPresent(UUID.self, forKey: .netID)
        role = try container.decode(LayoutPinRole.self, forKey: .role)
        direction = try container.decodeIfPresent(LayoutPinDirection.self, forKey: .direction)
        sourceProperties = try container.decodeIfPresent([LayoutProperty].self, forKey: .sourceProperties) ?? []
    }
}
