import Foundation
import LayoutTech
import TechIR
import Testing
@testable import LayoutIO

@Suite("Technology enclosure source admission", .timeLimit(.minutes(1)))
struct IRTechEnclosureAdmissionTests {
    @Test(arguments: [
        [IRTechLayerEnclosure(overhang1: 0.05, overhang2: 0.05)],
        [.init(overhang1: -0.01, overhang2: 0.03)],
        [.init(overhang1: 0.03, overhang2: 0.06, side: .above)],
        [.init(overhang1: 0, overhang2: 0, side: .below)],
        [.init(overhang1: 0.03, overhang2: 0.06, side: .above),
         .init(overhang1: 0.04, overhang2: 0.01, side: .above)]
    ])
    func retainedDeclarationsRefuseModel(_ declarations: [IRTechLayerEnclosure]) {
        let library = IRTechLibrary(layers: [
            IRTechLayerDef(name: "V1", type: .cut, gdsLayer: 2, enclosures: declarations)
        ])
        expectUnsupported(layer: "V1") { try IRTechLayoutConverter().importTechLibrary(library) }
    }

    @Test func unmappedLaterLayerRefusesBeforeScaleConversion() {
        let library = IRTechLibrary(dbuPerMicron: 0, layers: [
            IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1),
            IRTechLayerDef(name: "UNMAPPED", type: .cut,
                enclosures: [.init(overhang1: 0.05, overhang2: 0.05)])
        ], enclosureRules: [IRTechEnclosureRule(outerLayerName: "M1", innerLayerName: "UNMAPPED", minEnclosure: 0.05)])
        expectUnsupported(layer: "UNMAPPED") { try IRTechLayoutConverter().importTechLibrary(library) }
    }

    @Test(arguments: ["lef", "json"])
    func publicTechnologyLoaderRetainsSourceAndRefusesModel(_ format: String) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "enclosure-admission-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            do { try FileManager.default.removeItem(at: directory) }
            catch { Issue.record("Failed to remove owned enclosure fixture: \(error)") }
        }
        let url = directory.appending(path: "technology.\(format)")
        let declarations: [IRTechLayerEnclosure] = [
            .init(overhang1: 0, overhang2: 0, side: .below),
            .init(overhang1: 0.03, overhang2: 0.06, side: .above),
            .init(overhang1: 0.04, overhang2: 0.01, side: .above)
        ]
        if format == "lef" {
            try Data("VERSION 5.8 ; LAYER V1 TYPE CUT ; ENCLOSURE BELOW 0 0 ; ENCLOSURE ABOVE 0.03 0.06 ; ENCLOSURE ABOVE 0.04 0.01 ; END V1 END LIBRARY".utf8)
                .write(to: url)
        } else {
            let library = IRTechLibrary(layers: [IRTechLayerDef(name: "V1", type: .cut, enclosures: declarations)])
            try JSONEncoder().encode(library).write(to: url)
        }
        let converter = TechFormatConverter()
        let retained = try converter.loadIRTech(from: url)
        #expect(retained.layers[0].enclosures == declarations)
        #expect(retained.enclosureRules.isEmpty)
        expectUnsupported(layer: "V1") { try converter.loadTech(from: url) }
    }

    @Test func plainEmptyAndExplicitLegacyImportsRemainAvailable() throws {
        let converter = IRTechLayoutConverter()
        let empty = try converter.importTechLibrary(IRTechLibrary())
        #expect(empty.layers.isEmpty && empty.enclosureRules.isEmpty)
        let layers = [IRTechLayerDef(name: "M1", type: .routing, gdsLayer: 1),
                      IRTechLayerDef(name: "V1", type: .cut, gdsLayer: 2)]
        let plain = try converter.importTechLibrary(IRTechLibrary(layers: layers))
        #expect(plain.layers.count == 2 && plain.enclosureRules.isEmpty)
        let legacy = try converter.importTechLibrary(IRTechLibrary(layers: layers, enclosureRules: [
            IRTechEnclosureRule(outerLayerName: "M1", innerLayerName: "V1", minEnclosure: 0.05)
        ]))
        #expect(legacy.enclosureRules.count == 1)
        #expect(legacy.enclosureRules[0].outerLayer.name == "M1")
        #expect(legacy.enclosureRules[0].innerLayer.name == "V1")
        #expect(legacy.enclosureRules[0].minEnclosure == 0.05)
    }

    private func expectUnsupported(layer: String, _ operation: () throws -> LayoutTechDatabase) {
        do {
            _ = try operation()
            Issue.record("Retained source enclosure declarations must not produce a layout technology model.")
        } catch LayoutIOError.unsupportedTechnologyEnclosure(let actualLayer) {
            #expect(actualLayer == layer)
        } catch {
            Issue.record("Unexpected technology admission error: \(error)")
        }
    }
}
