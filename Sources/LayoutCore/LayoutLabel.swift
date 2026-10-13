import Foundation

public struct LayoutLabel: Identifiable, Hashable, Sendable, Codable {
    public var transform: LayoutTransform = LayoutTransform()
    public var properties: [String: String] = [:]
    public var sourceProperties: [LayoutProperty] = []
    public let id: UUID
    public var text: String
    public var position: LayoutPoint
    public var layer: LayoutLayerID
    public var netID: UUID?

    public init(
        id: UUID = UUID(),
        text: String,
        position: LayoutPoint,
        layer: LayoutLayerID,
        netID: UUID? = nil
    ) {
        self.id = id
        self.text = text
        self.position = position
        self.layer = layer
        self.netID = netID
    }
    public init(id: UUID = UUID(), text: String, position: LayoutPoint, layer: LayoutLayerID,
                netID: UUID? = nil, transform: LayoutTransform,
                properties: [String: String]? = nil, sourceProperties: [LayoutProperty] = []) {
        self.id = id
        self.text = text
        self.position = position
        self.layer = layer
        self.netID = netID
        self.transform = transform
        self.properties = properties ?? LayoutProperty.projection(of: sourceProperties)
        self.sourceProperties = sourceProperties
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, position, layer, netID, transform, properties, sourceProperties
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        position = try container.decode(LayoutPoint.self, forKey: .position)
        layer = try container.decode(LayoutLayerID.self, forKey: .layer)
        netID = try container.decodeIfPresent(UUID.self, forKey: .netID)
        transform = try container.decodeIfPresent(LayoutTransform.self, forKey: .transform) ?? LayoutTransform()
        properties = try container.decodeIfPresent([String: String].self, forKey: .properties) ?? [:]
        sourceProperties = try container.decodeIfPresent([LayoutProperty].self, forKey: .sourceProperties) ?? []
    }

    /// Composes the text's linear pose while mapping its anchor through a hierarchy.
    public func transformed(by transforms: [LayoutTransform]) -> LayoutLabel {
        var result = self
        for outer in transforms.reversed() {
            result.position = outer.apply(to: result.position)
            let reflected = outer.mirrorX != outer.mirrorY
            let outerAngle = outer.rotationDegrees + (outer.mirrorX ? 180 : 0)
            let innerAngle = result.transform.rotationDegrees + (result.transform.mirrorX ? 180 : 0)
            result.transform = LayoutTransform(
                rotationDegrees: outerAngle + (reflected ? -innerAngle : innerAngle),
                magnification: outer.magnification * result.transform.magnification,
                mirrorY: reflected != (result.transform.mirrorX != result.transform.mirrorY))
        }
        return result
    }
}
