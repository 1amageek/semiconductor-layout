import Foundation

public struct LayoutDocument: Identifiable, Hashable, Sendable, Codable {
    public var metadata: [String: String] = [:]
    public var coordinatePolicy: LayoutCoordinatePolicy = .nearest
    public let id: UUID
    public var name: String
    public var units: LayoutUnits
    public var cells: [LayoutCell]
    public var topCellID: UUID?

    public init(
        id: UUID = UUID(),
        name: String,
        units: LayoutUnits = .defaultUnits,
        cells: [LayoutCell] = [],
        topCellID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.units = units
        self.cells = cells
        self.topCellID = topCellID
    }

    public func cell(withID id: UUID) -> LayoutCell? {
        cells.first { $0.id == id }
    }

    public mutating func updateCell(_ cell: LayoutCell) {
        if let index = cells.firstIndex(where: { $0.id == cell.id }) {
            cells[index] = cell
        } else {
            cells.append(cell)
        }
    }
    public init(id: UUID = UUID(), name: String, units: LayoutUnits = .defaultUnits,
                cells: [LayoutCell] = [], topCellID: UUID? = nil,
                metadata: [String: String], coordinatePolicy: LayoutCoordinatePolicy = .nearest) {
        self.id = id
        self.name = name
        self.units = units
        self.cells = cells
        self.topCellID = topCellID
        self.metadata = metadata
        self.coordinatePolicy = coordinatePolicy
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, units, cells, topCellID, metadata, coordinatePolicy
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        units = try container.decode(LayoutUnits.self, forKey: .units)
        cells = try container.decode([LayoutCell].self, forKey: .cells)
        topCellID = try container.decodeIfPresent(UUID.self, forKey: .topCellID)
        metadata = try container.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
        coordinatePolicy = try container.decodeIfPresent(LayoutCoordinatePolicy.self, forKey: .coordinatePolicy) ?? .nearest
    }
}
