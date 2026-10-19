import Testing
import LayoutCore
import LayoutTech
import LayoutVerify
import MaskGeometry

@Suite("DRC capture failure classification", .timeLimit(.minutes(1)))
struct LayoutDRCCaptureFailureTests {
    private let layer = LayoutLayerID(name: "M1", purpose: "drawing")
    private let tech = LayoutTechDatabase.sampleProcess()

    private func document(angled: Bool) -> LayoutDocument {
        let geometry: LayoutGeometry = angled
            ? .polygon(.init(points: [.init(x: 0, y: 0), .init(x: 2, y: 0), .init(x: 0, y: 2)]))
            : .rect(.init(origin: .zero, size: .init(width: 2, height: 2)))
        let cell = LayoutCell(name: "TOP", shapes: [.init(layer: layer, geometry: geometry)])
        return .init(name: "capture-failure", cells: [cell], topCellID: cell.id)
    }

    @Test func exactOnlyPreservesTypedCauseAndSpecificDiagnostic() throws {
        let input = document(angled: true)
        let service = LayoutDRCService()
        #expect(throws: LayoutConductorCaptureError.decompositionFailed(
            .unsupportedNonManhattanGeometry(polygonIndex: 0))) {
            try service.runChecked(document: input, tech: tech, geometryMode: .exactOnly)
        }
        let result = service.run(document: input, tech: tech, geometryMode: .exactOnly)
        #expect(result.violations.isEmpty)
        #expect(result.diagnostics.count == 1)
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.code == "drc.unsupported_exact_geometry")
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message.contains("unsupportedNonManhattanGeometry"))
        #expect(diagnostic.message.contains("non-rectilinear polygon"))
    }

    @Test func developmentModeKeepsItsOperationFailure() throws {
        let input = document(angled: true)
        let result = LayoutDRCService().run(document: input, tech: tech, geometryMode: .development)
        #expect(result.violations.isEmpty)
        #expect(result.diagnostics.count == 1)
        #expect(try #require(result.diagnostics.first).code == "drc.geometry_operation_failed")
    }

    @Test func supportedGeometryAndResourceRefusalRemainDistinct() throws {
        let input = document(angled: false)
        let service = LayoutDRCService()
        #expect(try service.runChecked(document: input, tech: tech, geometryMode: .exactOnly).diagnostics.isEmpty)
        let limits = LayoutConductorCaptureLimits(decomposition: .init(maximumInputEntries: 0,
            maximumEdgeProbes: RectilinearDecompositionLimits.default.maximumEdgeProbes,
            maximumOutputBands: RectilinearDecompositionLimits.default.maximumOutputBands))
        #expect(throws: LayoutConductorCaptureError.decompositionFailed(.limitExceeded(.inputEntries))) {
            try service.runChecked(document: input, tech: tech, geometryMode: .exactOnly, limits: limits)
        }
        let result = service.run(document: input, tech: tech, geometryMode: .exactOnly, limits: limits)
        #expect(result.violations.isEmpty)
        #expect(result.diagnostics.count == 1)
        #expect(try #require(result.diagnostics.first).code == "drc.geometry_operation_failed")
    }
}
