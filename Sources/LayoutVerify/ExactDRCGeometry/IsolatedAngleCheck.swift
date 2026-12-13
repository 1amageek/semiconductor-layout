import LayoutCore
import LayoutTech
import MaskGeometry

/// A single isolated polygon cannot have a connectivity conflict. Admit
/// only the complete angle-only deck so other checks retain full capture.
struct IsolatedAngleCheck {
    let shape: LayoutShape
    let step: Double
    private let points: [LayoutPoint]
    private let scale: Double

    init?(capture: LayoutHierarchySnapshot, tech: LayoutTechDatabase) {
        guard capture.occurrences.count == 1, capture.shapes.count == 1,
              capture.pins.isEmpty, capture.vias.isEmpty,
              let shape = capture.shapes.first, shape.netID == nil,
              case .polygon(let polygon) = shape.geometry,
              tech.layers.count == 1, tech.layers.first?.id == shape.layer,
              tech.grid.isFinite, tech.grid > 0,
              let step = tech.layerRules.first?.allowedAngleStepDegrees,
              step == 45 || step == 90 else { return nil }
        let rule = LayoutLayerRuleSet(layerID: shape.layer, minWidth: 0, minSpacing: 0,
            minArea: 0, minDensity: 0, maxDensity: 1, allowedAngleStepDegrees: step)
        guard tech == LayoutTechDatabase(units: tech.units, grid: tech.grid,
            layers: tech.layers, vias: [], layerRules: [rule]) else { return nil }
        self.step = step
        self.shape = shape
        points = polygon.points
        scale = capture.units.scale.databaseUnitsPerMicrometer
    }

    func firstViolation(
        limits: LayoutConductorCaptureLimits, isCancelled: () -> Bool
    ) throws -> LayoutSegment? {
        let count = points.count - (points.first == points.last ? 1 : 0)
        let invalid = ExactDRCGeometryError.unsupportedGeometry(sourceID: shape.id)
        guard count >= 3 else { throw invalid }
        let bounds = limits.decomposition
        guard limits.maximumTechnologyRecords >= 0, limits.maximumFootprints >= 0,
              limits.maximumContactProbes >= 0, bounds.maximumInputEntries >= 0,
              bounds.maximumOutputBands >= 0, bounds.maximumEdgeProbes >= 0 else {
            throw LayoutConductorCaptureError.invalidLimits
        }
        guard limits.maximumTechnologyRecords >= 2 else {
            throw LayoutConductorCaptureError.limitExceeded(.technologyRecords)
        }
        guard limits.maximumFootprints > 0 else {
            throw LayoutConductorCaptureError.limitExceeded(.footprints)
        }
        guard bounds.maximumInputEntries > 0 else {
            throw LayoutConductorCaptureError.decompositionFailed(.limitExceeded(.inputEntries))
        }
        guard bounds.maximumEdgeProbes / count >= count - 2 else {
            throw LayoutConductorCaptureError.decompositionFailed(.limitExceeded(.edgeProbes))
        }
        var vertices: [(x: Int64, y: Int64)] = []
        vertices.reserveCapacity(count)
        for point in points.prefix(count) {
            if isCancelled() { throw ExactDRCGeometryError.cancelled }
            let x = try ExactDRCGeometry.coordinate(point.x, dbu: scale, sourceID: shape.id)
            let y = try ExactDRCGeometry.coordinate(point.y, dbu: scale, sourceID: shape.id)
            vertices.append((Int64(x), Int64(y)))
        }

        var positive: Bool?
        var violation: LayoutSegment?
        for i in vertices.indices {
            if isCancelled() { throw ExactDRCGeometryError.cancelled }
            let j = (i + 1) % count
            let a = vertices[i]
            let dx = vertices[j].x - a.x
            let dy = vertices[j].y - a.y
            // Strict supporting half-planes also reject self-intersecting stars.
            for k in vertices.indices where k != i && k != j {
                let x = vertices[k].x - a.x
                let y = vertices[k].y - a.y
                let cross = Int128(dx) * Int128(y) - Int128(dy) * Int128(x)
                guard cross != 0 else { throw invalid }
                if let positive, positive != (cross > 0) { throw invalid }
                positive = cross > 0
            }
            if violation == nil, dx != 0, dy != 0, step == 90 || abs(dx) != abs(dy) {
                violation = LayoutSegment(start: points[i], end: points[j])
            }
        }
        return violation
    }
}
