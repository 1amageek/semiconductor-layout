import LayoutCore
import LayoutTech
import LayoutVerify
import MaskGeometry
import Testing

@Suite("Exact isolated polygon angle", .timeLimit(.minutes(1)))
struct IsolatedAngleCheckTests {
    private let metal = LayoutLayerID(name: "MET", purpose: "drawing")

    private func deck(step: Double = 45, width: Double = 0) -> LayoutTechDatabase {
        let layer = LayoutLayerDefinition(id: metal, displayName: "MET", gdsLayer: 68, gdsDatatype: 20, color: .gray)
        let rules = LayoutLayerRuleSet(layerID: metal, minWidth: width, minSpacing: 0, minArea: 0,
            minDensity: 0, maxDensity: 1, allowedAngleStepDegrees: step)
        return LayoutTechDatabase(grid: 0.005, layers: [layer], vias: [], layerRules: [rules])
    }

    private func document(_ points: [LayoutPoint], twice: Bool = false) -> LayoutDocument {
        let geometry = LayoutGeometry.polygon(.init(points: points))
        var cell = LayoutCell(name: "TOP", shapes: [.init(layer: metal, geometry: geometry)])
        if twice { cell.shapes.append(.init(layer: metal, geometry: geometry)) }
        return LayoutDocument(name: "test", cells: [cell], topCellID: cell.id)
    }

    private let triangle = [LayoutPoint(x: -1, y: 0), LayoutPoint(x: 1, y: 0), LayoutPoint(x: 1, y: 2)]

    @Test func closingEdgeAndBothWindings() throws {
        for points in [triangle, Array(triangle.reversed()), triangle + [triangle[0]]] {
            let source = document(points)
            let result = try LayoutDRCService().runChecked(document: source, tech: deck())
            #expect(!result.hasErrors)
            #expect(result.sourceHierarchy?.shapes.first?.id == source.cells.first?.shapes.first?.id)
            let blocked = try LayoutDRCService().runChecked(document: source, tech: deck(step: 90))
            #expect(blocked.violations.map(\.ruleID) == ["layer.MET.drawing.angle"])
        }
    }

    @Test func oneUnitMissAndLargeDeterminant() throws {
        let start = LayoutPoint(x: -2_000_000, y: -2_000_000)
        let corner = LayoutPoint(x: 2_000_000, y: -2_000_000)
        let end = LayoutPoint(x: 2_000_000, y: 1_999_999.999)
        let source = document([start, corner, end])
        let result = try LayoutDRCService().runChecked(document: source, tech: deck())
        let violation = try #require(result.violations.first)
        #expect(violation.ruleID == "layer.MET.drawing.angle")
        #expect(violation.shapeIDs == source.cells[0].shapes.map(\.id))
        #expect(violation.required == 45)
    }

    @Test func onlyAnIndependentAngleCanUseTheEdgePath() {
        let service = LayoutDRCService()
        let source = document(triangle)
        for input in [document(triangle, twice: true), document(triangle + [triangle[1]]),
                      document(triangle + [.init(x: 0.0001, y: 1.5)]),
                      document([.zero, .init(x: 2, y: 2), .init(x: 0, y: 2), .init(x: 2, y: 0)])] {
            #expect(service.run(document: input, tech: deck(), geometryMode: .exactOnly).hasErrors)
        }
        #expect(service.run(document: source, tech: deck(width: 0.1), geometryMode: .exactOnly).hasErrors)
        #expect(service.run(document: source, tech: deck(), geometryMode: .exactOnly, isCancelled: { true }).hasErrors)
        let limited = LayoutConductorCaptureLimits(decomposition: .init(
            maximumInputEntries: 1, maximumEdgeProbes: 2, maximumOutputBands: 0))
        #expect(throws: LayoutConductorCaptureError.decompositionFailed(.limitExceeded(.edgeProbes))) {
            try service.runChecked(document: source, tech: deck(), limits: limited)
        }
        let exact = LayoutConductorCaptureLimits(decomposition: .init(
            maximumInputEntries: 1, maximumEdgeProbes: 3, maximumOutputBands: 0))
        #expect(!service.run(document: source, tech: deck(), geometryMode: .exactOnly, limits: exact).hasErrors)
    }
}
