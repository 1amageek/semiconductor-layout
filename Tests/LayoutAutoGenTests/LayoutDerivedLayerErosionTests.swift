import Foundation
import LayoutCore
import LayoutTech
import LayoutVerify
import Testing

@Suite("Derived layer union erosion")
struct LayoutDerivedLayerErosionTests {
    private let metal = LayoutLayerID(name: "MET1", purpose: "drawing")
    private let core = LayoutLayerID(name: "core", purpose: "derived")

    private func shape(_ x: Double, _ y: Double, _ width: Double, _ height: Double, net: UUID? = nil) -> LayoutShape {
        let rect = LayoutRect(origin: LayoutPoint(x: x, y: y), size: LayoutSize(width: width, height: height))
        return LayoutShape(layer: metal, netID: net, geometry: .rect(rect))
    }

    private func shrink(_ shapes: [LayoutShape], by radius: Double) -> [LayoutShape] {
        let rule = LayoutDerivedLayerRule(
            id: "core", targetLayer: core, sourceLayers: [metal], operation: .shrink, operationDistance: radius
        )
        return LayoutDerivedLayerMaterializer().materializedShapes(for: rule, in: LayoutCell(name: "plate", shapes: shapes))
    }

    @Test func splitPlateKeepsContributorsAndConflictingNetsRemainUnassigned() throws {
        let first = UUID()
        let left = shape(0, 0, 2, 4, net: first)
        let right = shape(2, 0, 2, 4, net: first)
        let inputs = [left, right]
        let derived = shrink(inputs, by: 1.5)
        try #require(derived.count == 1)
        #expect(derived[0].geometry == shape(1.5, 1.5, 1, 1).geometry)
        #expect(derived[0].netID == first)
        let ids = try #require(derived[0].properties["derivedSourceShapeIDs"])
        #expect(Set(ids.split(separator: ",").map(String.init)) == [left.id.uuidString, right.id.uuidString])
        #expect(shrink([right, left], by: 1.5) == derived)
        let conflict = shape(1, 0, 2, 4, net: UUID())
        let combined = shrink([left, conflict, right], by: 1.5)
        try #require(combined.count == 1)
        #expect(combined[0].netID == nil)
        #expect(shrink([left, right], by: 2).isEmpty)
        #expect(shrink([left, shape(2.005, 0, 2, 4)], by: 1.5).isEmpty)
        #expect(shrink([left], by: .infinity).isEmpty)
        #expect(shrink([left], by: 0).first?.geometry == left.geometry)
    }

    @Test func everySmallMaskMatchesIndependentSquareContainment() throws {
        for mask in 0..<512 {
            let inputs = (0..<9).filter { mask & (1 << $0) != 0 }.map {
                shape(Double($0 % 3), Double($0 / 3), 1, 1)
            }
            let result = shrink(inputs, by: 0.5)
            let rectangles = try result.map { shape in
                guard case .rect(let rect) = shape.geometry else {
                    throw ErosionError.nonRectangular
                }
                return rect
            }
            for y in 1...2 {
                for x in 1...2 {
                    let block = 0b11011 << (3 * (y - 1) + x - 1)
                    let covered = rectangles.filter {
                        $0.minX < Double(x) && Double(x) < $0.maxX && $0.minY < Double(y) && Double(y) < $0.maxY
                    }
                    try #require(covered.count == (mask & block == block ? 1 : 0), "Mask \(mask) at \(x),\(y)")
                }
            }
        }
    }

    @Test func incrementalUpdateOpensAndClosesGapWithoutStaleMarkers() throws {
        let left = shape(0, 0, 2, 4)
        let right = shape(2, 0, 2, 4)
        let cell = LayoutCell(name: "plate", shapes: [left, right])
        let document = LayoutDocument(name: cell.name, cells: [cell], topCellID: cell.id)
        let tech = LayoutTechDatabase(
            grid: 0.005,
            layers: [metal, core].enumerated().map { index, layer in
                LayoutLayerDefinition(
                    id: layer, displayName: layer.name, gdsLayer: index + 1, gdsDatatype: 0,
                    color: LayoutColor(red: 0.3, green: 0.5, blue: 0.9)
                )
            },
            vias: [],
            layerRules: [
                LayoutLayerRuleSet(layerID: metal, minWidth: 0, minSpacing: 0, minArea: 0, minDensity: 0, maxDensity: 1)
            ],
            derivedLayerRules: [
                LayoutDerivedLayerRule(
                    id: "core", targetLayer: core, sourceLayers: [metal], operation: .shrink, operationDistance: 1.5
                )
            ],
            forbiddenLayerRules: [
                LayoutForbiddenLayerRule(id: "large", layer: core, reason: "Large plate detected")
            ]
        )
        let direct = try LayoutDRCService().runChecked(document: document, tech: tech)
        try #require(direct.violations.map(\.kind) == [.forbiddenLayer])
        let session = try IncrementalDRCSession(document: document, tech: tech)
        #expect(session.currentResult.violations.map(\.ruleID) == direct.violations.map(\.ruleID))
        var moved = right
        moved.geometry = shape(2.005, 0, 2, 4).geometry
        let opened = try session.apply(LayoutEditDelta(updatedShapes: [moved]))
        #expect(opened.result.violations.isEmpty)
        #expect(opened.staleKinds.isEmpty)
        let closed = try session.apply(LayoutEditDelta(updatedShapes: [right]))
        #expect(closed.result.violations.map(\.ruleID) == direct.violations.map(\.ruleID))
        #expect(closed.staleKinds.isEmpty)
    }

    @Test func rectangularMarginsKeepTheirAxesAcrossEncoding() throws {
        let cell = LayoutCell(name: "top", shapes: [shape(0, 0, 2, 4), shape(2, 0, 2, 4)])
        for (x, y) in [(1.5, 0.5), (0.5, 1.5), (0, 0.5), (0.5, 0)] {
            let rule = LayoutDerivedLayerRule(
                id: "erosion", targetLayer: core, sourceLayers: [metal], operation: .shrinkXY,
                operationDistance: y, operationWidth: x
            )
            let bytes = try JSONEncoder().encode(rule)
            let decoded = try JSONDecoder().decode(LayoutDerivedLayerRule.self, from: bytes)
            #expect(decoded == rule)
            let markers = LayoutDerivedLayerMaterializer().materializedShapes(for: decoded, in: cell)
            #expect(markers.map(\.geometry) == [shape(x, y, 4 - 2 * x, 4 - 2 * y).geometry])
        }
    }

    @Test func invalidRectangularMarginsBlockBothDRCPaths() throws {
        let cell = LayoutCell(name: "plate")
        let document = LayoutDocument(name: cell.name, cells: [cell], topCellID: cell.id)
        for x: Double? in [nil, -1, .infinity, 0.0005] {
            let rule = LayoutDerivedLayerRule(
                id: "invalid", targetLayer: core, sourceLayers: [metal], operation: .shrinkXY,
                operationDistance: 0.5, operationWidth: x
            )
            let tech = LayoutTechDatabase(layers: [], vias: [], layerRules: [], derivedLayerRules: [rule])
            for incremental in [false, true] {
                do {
                    if incremental {
                        _ = try IncrementalDRCSession(document: document, tech: tech)
                    } else {
                        _ = try LayoutDRCService().runChecked(document: document, tech: tech)
                    }
                    Issue.record("Invalid erosion was accepted")
                } catch LayoutDRCServiceError.unsupportedDerivedGeometry(let diagnostics) {
                    #expect(diagnostics.map(\.code) == ["drc.invalid_rectangular_shrink"])
                }
            }
        }
    }

    private enum ErosionError: Error {
        case nonRectangular
    }
}
