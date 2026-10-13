import LayoutCore
import LayoutIR

/// Applies the existing native-to-GDS exchange contract before the generic codec.
struct GDSLayoutProjection {
    static func library(_ exported: IRLibrary, from document: LayoutDocument) throws -> IRLibrary {
        guard exported.cells.count == document.cells.count else {
            throw LayoutIOError.conversionFailed("GDS projection requires matching canonical cells")
        }
        var result = exported
        for index in result.cells.indices {
            let cell = document.cells[index]
            guard result.cells[index].name == cell.name else {
                throw LayoutIOError.conversionFailed("GDS projection requires matching canonical cell order")
            }
            // Canonical editor-only cell fields are excluded by the established
            // exchange profile. Raw standard CELL records are never excluded;
            // the codec must reject any remaining unrepresentable source scope.
            let sourceKeys = LayoutProperty.projection(of: cell.sourceProperties).keys
            let sourceValues = cell.properties.filter { sourceKeys.contains($0.key) }
            result.cells[index].properties = LayoutProperty.reconciled(cell.sourceProperties, with: sourceValues)
                .map { IRProperty(attribute: $0.attribute, value: $0.value) }
        }
        return result
    }
}
