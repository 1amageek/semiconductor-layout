import Foundation
import TechIR
import Testing
@testable import LayoutIO

@Suite("Technology cut rule source admission", .timeLimit(.minutes(1)))
struct IRTechCutRuleAdmissionTests {
    @Test(arguments: [
        ("V1", "TYPE CUT ; SPACING 0.22 ; SPACING 0.29 ADJACENTCUTS 3 WITHIN 0.311 ;"),
        ("M1", "TYPE ROUTING ; DIRECTION HORIZONTAL ; PITCH 0.4 ; WIDTH 0.2 ; MINIMUMCUT 2 WIDTH 1.4 ;"),
    ])
    func conditionalRuleRefusesTheModelAndStaysInTheSource(_ name: String, _ body: String) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cut-rule-\(UUID().uuidString).lef")
        try Data("VERSION 5.7 ; LAYER \(name) \(body) END \(name) END LIBRARY".utf8).write(to: url)
        defer {
            do { try FileManager.default.removeItem(at: url) } catch { Issue.record("Failed to remove the source: \(error)") }
        }
        let layer = try #require(TechFormatConverter().loadIRTech(from: url).layers.first)
        #expect(layer.adjacentCutSpacings.count + layer.minimumCuts.count == 1)
        #expect { _ = try TechFormatConverter().loadTech(from: url) } throws: { error in
            guard case LayoutIOError.unsupportedTechnologyCutRule(let refused) = error else { return false }
            return refused == name
        }
    }

    @Test func recommendationDoesNotRefuseTheModel() throws {
        let layer = IRTechLayerDef(name: "V1", type: .cut, gdsLayer: 2, preferredEnclosures: [.init(.init(overhang1: 0.05, overhang2: 0.05))])
        #expect(try IRTechLayoutConverter().importTechLibrary(IRTechLibrary(layers: [layer])).layers.count == 1)
    }
}
