import Foundation
import LayoutTech
import TechIR
import Testing
@testable import LayoutIO

@Suite("Technology antenna source admission", .timeLimit(.minutes(1)))
struct IRTechAntennaAdmissionTests {
    @Test(arguments: [
        IRTechAntennaStatement.model(.oxide2),
        .ratio(kind: .diffusionArea, value: .scalar(0)),
        .ratio(kind: .diffusionSideArea, value: .scalar(12.5)),
        .ratio(kind: .diffusionArea, value: .piecewiseLinear([
            .init(diffusionAreaSquareMicrons: 0, ratio: 40),
            .init(diffusionAreaSquareMicrons: 0.125, ratio: 20)
        ]))
    ])
    func retainedStatementRefusesModel(_ statement: IRTechAntennaStatement) {
        let library = IRTechLibrary(layers: [
            IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1, antennaStatements: [statement])
        ])
        expectUnsupported(layer: "M1") { try IRTechLayoutConverter().importTechLibrary(library) }
    }

    @Test func unmappedLaterLayerRefusesBeforeScaleConversion() {
        let library = IRTechLibrary(dbuPerMicron: 0, layers: [
            IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1),
            IRTechLayerDef(name: "UNMAPPED", type: .routing,
                antennaStatements: [.model(.oxide1)])
        ], antennaRules: [IRTechAntennaRule(layerName: "M1", maxRatio: 400)])
        expectUnsupported(layer: "UNMAPPED") { try IRTechLayoutConverter().importTechLibrary(library) }
    }

    @Test(arguments: ["lef", "json"])
    func publicTechnologyLoaderRetainsSourceAndRefusesModel(_ format: String) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "antenna-admission-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            do { try FileManager.default.removeItem(at: directory) }
            catch { Issue.record("Failed to remove owned antenna fixture: \(error)") }
        }
        let url = directory.appending(path: "technology.\(format)")
        let statements: [IRTechAntennaStatement] = [.model(.oxide2), .ratio(kind: .diffusionArea, value: .scalar(100))]
        if format == "lef" {
            try Data("VERSION 5.8 ; LAYER M1 TYPE ROUTING ; ANTENNAMODEL OXIDE2 ; ANTENNADIFFAREARATIO 100 ; END M1 END LIBRARY".utf8)
                .write(to: url)
        } else {
            let library = IRTechLibrary(layers: [IRTechLayerDef(name: "M1", type: .routing, antennaStatements: statements)])
            try JSONEncoder().encode(library).write(to: url)
        }
        let converter = TechFormatConverter()
        let retained = try converter.loadIRTech(from: url)
        #expect(retained.layers[0].antennaStatements == statements)
        #expect(retained.antennaRules.isEmpty)
        expectUnsupported(layer: "M1") { try converter.loadTech(from: url) }
    }

    @Test func plainEmptyAndExplicitLegacyImportsRemainAvailable() throws {
        let converter = IRTechLayoutConverter()
        let empty = try converter.importTechLibrary(IRTechLibrary())
        #expect(empty.layers.isEmpty && empty.antennaRules.isEmpty)
        let plain = try converter.importTechLibrary(IRTechLibrary(layers: [
            IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1)
        ]))
        #expect(plain.layers.count == 1 && plain.layers[0].gdsLayer == 1 && plain.antennaRules.isEmpty)
        let legacy = try converter.importTechLibrary(IRTechLibrary(layers: [
            IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1)
        ], antennaRules: [IRTechAntennaRule(layerName: "M1", maxRatio: 400)]))
        #expect(legacy.antennaRules.count == 1)
        #expect(legacy.antennaRules[0].layerID.name == "M1")
        #expect(legacy.antennaRules[0].maxRatio == 400 && legacy.antennaRules[0].maxCumulativeRatio == nil)
    }

    private func expectUnsupported(layer: String, _ operation: () throws -> LayoutTechDatabase) {
        do {
            _ = try operation()
            Issue.record("Retained source antenna declarations must not produce a layout technology model.")
        } catch LayoutIOError.unsupportedTechnologyAntenna(let actualLayer) {
            #expect(actualLayer == layer)
        } catch {
            Issue.record("Unexpected technology admission error: \(error)")
        }
    }
}
