import Foundation

public struct LayoutVia: Identifiable, Hashable, Sendable, Codable {
    public var sourceProperties: [LayoutProperty] = []
    public let id: UUID
    public var viaDefinitionID: String
    public var position: LayoutPoint
    public var netID: UUID?
    public var properties: [String: String]
    /// Outermost-first transforms of definition-local geometry, before placement translation.
    public let geometryTransforms: [LayoutTransform]

    public init(
        id: UUID = UUID(),
        viaDefinitionID: String,
        position: LayoutPoint,
        netID: UUID? = nil,
        geometryTransforms: [LayoutTransform] = [],
        properties: [String: String] = [:]
    ) {
        self.id = id
        self.viaDefinitionID = viaDefinitionID
        self.position = position
        self.netID = netID
        self.geometryTransforms = geometryTransforms
        self.properties = properties
    }

    public init(
        id: UUID = UUID(),
        viaDefinitionID: String,
        position: LayoutPoint,
        netID: UUID? = nil,
        geometryTransforms: [LayoutTransform] = [],
        properties: [String: String]? = nil,
        sourceProperties: [LayoutProperty]
    ) {
        self.sourceProperties = sourceProperties
        self.id = id
        self.viaDefinitionID = viaDefinitionID
        self.position = position
        self.netID = netID
        self.geometryTransforms = geometryTransforms
        self.properties = properties ?? LayoutProperty.projection(of: sourceProperties)
    }

    /// Preserves the complete footprint when moving through an instance hierarchy.
    public func transformed(by transforms: [LayoutTransform]) -> LayoutVia {
        var transformedPosition = position
        for transform in transforms.reversed() {
            transformedPosition = transform.apply(to: transformedPosition)
        }
        let linearTransforms = transforms.compactMap { transform -> LayoutTransform? in
            if transform.rotationDegrees.truncatingRemainder(dividingBy: 360) == 0,
               transform.magnification == 1, !transform.mirrorX, !transform.mirrorY { return nil }
            var linear = transform
            linear.translation = .zero
            return linear
        }
        return LayoutVia(
            id: id, viaDefinitionID: viaDefinitionID, position: transformedPosition,
            netID: netID, geometryTransforms: linearTransforms + geometryTransforms, properties: properties, sourceProperties: sourceProperties
        )
    }

    public func geometry(forLocalRect rect: LayoutRect) -> LayoutGeometry {
        if geometryTransforms.isEmpty {
            return .rect(LayoutRect(origin: rect.origin.translated(by: position), size: rect.size))
        }
        var geometry = LayoutGeometry.rect(rect)
        for transform in geometryTransforms.reversed() {
            geometry = geometry.transformed(by: transform)
        }
        return geometry.transformed(by: LayoutTransform(translation: position))
    }

    private enum CodingKeys: String, CodingKey {
        case sourceProperties, id, viaDefinitionID, position, netID, geometryTransforms, properties
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceProperties = try container.decodeIfPresent([LayoutProperty].self, forKey: .sourceProperties) ?? []
        id = try container.decode(UUID.self, forKey: .id)
        viaDefinitionID = try container.decode(String.self, forKey: .viaDefinitionID)
        position = try container.decode(LayoutPoint.self, forKey: .position)
        netID = try container.decodeIfPresent(UUID.self, forKey: .netID)
        geometryTransforms = try container.decode([LayoutTransform].self, forKey: .geometryTransforms)
        properties = try container.decode([String: String].self, forKey: .properties)
    }
}
