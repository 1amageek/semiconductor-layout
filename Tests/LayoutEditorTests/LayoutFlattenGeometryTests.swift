import Foundation
import LayoutTech
import LayoutCore
import Testing
@testable import LayoutEditor

@Suite("Editor flatten geometry", .timeLimit(.minutes(1)))
@MainActor
struct LayoutFlattenGeometryTests {
    @Test func editorFlattenRetainsViaPoseAndPinExtents() throws {
        let via = LayoutVia(viaDefinitionID: "VIA1", position: LayoutPoint(x: 1, y: 2))
        let child = LayoutCell(name: "CHILD", vias: [via], pins: [LayoutPin(name: "P", position: via.position,
                               size: LayoutSize(width: 2, height: 0.5), layer: LayoutLayerID(name: "M1", purpose: "drawing"))])
        let transform = LayoutTransform(rotation: .deg90, magnification: 2, mirrorX: true)
        var content = LayoutEditorViewModel.FlattenedContent()
        try LayoutEditorViewModel.collectFlattenedContent(of: child,
            in: LayoutDocument(name: "editor", cells: [child], topCellID: child.id),
            transforms: [transform], into: &content)
        let actual = try #require(content.vias.first)
        #expect(actual.position == via.transformed(by: [transform]).position)
        #expect(actual.geometryTransforms == via.transformed(by: [transform]).geometryTransforms)
        #expect(content.pins.first?.size == LayoutSize(width: 1, height: 4))
    }
    @Test func deepFlattenDoesNotDeleteLeafGeometry() throws {
        let shape = LayoutShape(layer: .init(name: "M1", purpose: "drawing"),
            geometry: .rect(.init(origin: .zero, size: .init(width: 1, height: 1))))
        var child = LayoutCell(name: "LEAF", shapes: [shape])
        var cells = [child]
        for index in 0..<12 {
            child = LayoutCell(name: "LEVEL\(index)", instances: [.init(cellID: child.id, name: "X")])
            cells.append(child)
        }
        var content = LayoutEditorViewModel.FlattenedContent()
        try LayoutEditorViewModel.collectFlattenedContent(of: child,
            in: .init(name: "deep", cells: cells), transforms: [], into: &content)
        #expect(content.shapes.count == 1)
    }
    @Test(arguments: [false, true]) func failedFlattenPreservesDocumentSelectionAndUndo(cycle: Bool) throws {
        let leaf = LayoutCell(name: "LEAF", instances: [.init(cellID: UUID(), name: "missing")])
        let instance = LayoutInstance(cellID: leaf.id, name: "X")
        let root = LayoutCell(name: "ROOT", instances: [instance])
        var doc = LayoutDocument(name: "invalid", cells: [root, leaf], topCellID: root.id)
        if cycle { doc.cells[1].instances[0].cellID = root.id }
        let model = LayoutEditorViewModel(document: doc, tech: .standard())
        model.drdMode = .off
        model.selectedInstanceID = instance.id
        model.lastError = nil
        let undo = model.editor.canUndo, revision = model.editor.revision
        model.flattenSelectedInstance()
        #expect(model.editor.document == doc)
        #expect(model.editor.revision == revision && model.editor.canUndo == undo)
        #expect(model.selectedInstanceID == instance.id && model.lastError != nil)
        #expect(throws: LayoutCoreError.self) { try model.flattenedDocumentShapes() }
    }

    @Test func flattenedAnnotationsRetainPosePropertiesNetAndDirection() throws {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing"), net = UUID()
        let properties = ["retained": "value"]
        let raw = [LayoutProperty(attribute: 7, value: "retained=value")]
        let label = LayoutLabel(text: "POSE", position: .init(x: 1, y: 2), layer: layer, netID: net,
            transform: .init(rotationDegrees: 33, magnification: 1.5, mirrorY: true), properties: properties, sourceProperties: raw)
        let via = LayoutVia(viaDefinitionID: "VIA1", position: .zero, netID: net, properties: properties, sourceProperties: raw)
        let child = LayoutCell(name: "CHILD", vias: [via], labels: [label],
            pins: [.init(name: "P", position: .zero, size: .init(width: 1, height: 1), layer: layer, direction: .output)])
        let outer = LayoutTransform(rotationDegrees: 90, magnification: 2, mirrorX: true)
        var content = LayoutEditorViewModel.FlattenedContent()
        try LayoutEditorViewModel.collectFlattenedContent(of: child, in: .init(name: "pose", cells: [child]),
            transforms: [outer], into: &content)
        let actual = try #require(content.labels.first)
        for point in [LayoutPoint.zero, .init(x: 1, y: -2)] {
            let expected = outer.apply(to: label.transform.apply(to: point).translated(by: label.position))
            let mapped = actual.transform.apply(to: point).translated(by: actual.position)
            #expect(abs(expected.x - mapped.x) < 1e-10 && abs(expected.y - mapped.y) < 1e-10)
        }
        #expect(actual.netID == net && actual.properties == properties && actual.sourceProperties == raw)
        #expect(content.vias.first?.properties == properties && content.vias.first?.sourceProperties == raw)
        #expect(content.pins.first?.direction == .output)
    }
}
