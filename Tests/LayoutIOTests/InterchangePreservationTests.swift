import Foundation
import Testing
import CircuiteFoundation
import LayoutCore
import LayoutTech
import LayoutIR
import GDSII
@testable import LayoutIO

@Suite("Interchange preservation", .timeLimit(.minutes(1)))
struct InterchangePreservationTests {
    @Test func retainsTextPoseAndOrderedSourceProperties() throws {
        let props = [IRProperty(attribute: 7, value: "key=first"),
                     IRProperty(attribute: 9, value: "key=second"), IRProperty(attribute: 11, value: "raw")]
        let text = IRText(layer: 1, texttype: 0,
            transform: .init(mirrorX: true, magnification: 2, angle: 90),
            position: .init(x: -1001, y: 2000), string: "POSE", properties: props)
        let ref = IRCellRef(cellName: "CHILD", origin: .init(x: 0, y: 0), properties: props)
        let input = IRLibrary(name: "preserve", databaseUnitScale: try .init(databaseUnitsPerMicrometer: 1000),
            cells: [.init(name: "CHILD"), .init(name: "TOP", elements: [.text(text), .cellRef(ref)], properties: props)],
            metadata: ["source": "retained"])
        let converter = IRLayoutConverter()
        let native = try converter.checkedImportLibrary(input, tech: .standard())
        let decoded = try JSONDecoder().decode(LayoutDocument.self, from: JSONEncoder().encode(native))
        let output = try converter.exportLibrary(decoded, tech: .standard())
        #expect(output.metadata == input.metadata)
        let top = try #require(output.cells.first { $0.name == "TOP" })
        #expect(top.properties == props)
        guard case .text(let actual) = top.elements[0], case .cellRef(let actualRef) = top.elements[1] else {
            Issue.record("Expected TEXT and SREF"); return
        }
        #expect(actual.transform == text.transform)
        #expect(actual.properties == props)
        #expect(actualRef.properties == props)
    }

    @Test func importedGridDoesNotSilentlyQuantizeAnEdit() throws {
        let input = IRLibrary(name: "grid", databaseUnitScale: try .init(databaseUnitsPerMicrometer: 1000),
            cells: [.init(name: "TOP", elements: [.text(.init(layer: 1, texttype: 0,
                position: .init(x: 0, y: 0), string: "GRID"))])])
        let converter = IRLayoutConverter()
        var native = try converter.checkedImportLibrary(input, tech: .standard())
        native.cells[0].labels[0].position.x = 0.0004
        #expect(throws: LayoutIOError.self) { try converter.exportLibrary(native, tech: .standard()) }
    }
    @Test func explicitQuantizationKeepsTheOrdinaryPolicy() throws {
        let label = LayoutLabel(text: "GRID", position: .init(x: 0.0004, y: -0.0006), layer: .init(name: "M1", purpose: "drawing"))
        var native = LayoutDocument(name: "explicit", cells: [.init(name: "TOP", labels: [label])])
        native.coordinatePolicy = .nearest
        let output = try IRLayoutConverter().exportLibrary(native, tech: .standard())
        guard case .text(let text) = output.cells[0].elements[0] else { Issue.record("Expected TEXT"); return }
        #expect(text.position == .init(x: 0, y: -1))
    }

    @Test func editsKeepUntouchedDuplicateAttributes() throws {
        let records = [LayoutProperty(attribute: 7, value: "key=first"),
            .init(attribute: 9, value: "key=second"), .init(attribute: 11, value: "raw")]
        let shape = LayoutShape(layer: .init(name: "M1", purpose: "drawing"),
            geometry: .rect(.init(origin: .zero, size: .init(width: 1, height: 1))), sourceProperties: records)
        #expect(shape.properties == LayoutProperty.projection(of: records))
        var values = LayoutProperty.projection(of: records)
        #expect(LayoutProperty.reconciled(records, with: values) == records)
        values["key"] = "edited"
        #expect(LayoutProperty.reconciled(records, with: values) == [
            .init(attribute: 7, value: "key=edited"), .init(attribute: 9, value: "key=edited"), records[2]])
        values.removeValue(forKey: "key")
        #expect(LayoutProperty.reconciled(records, with: values) == [records[2]])
    }

    @Test func fullSpanArrayDeltasDoNotOverflow() throws {
        let input = IRLibrary(name: "array", databaseUnitScale: try .init(databaseUnitsPerMicrometer: 1000),
            cells: [.init(name: "CHILD"), .init(name: "TOP", elements: [.arrayRef(.init(cellName: "CHILD",
                columns: 2, rows: 2, referencePoints: [.init(x: .min, y: .min), .init(x: .max, y: .min), .init(x: .min, y: .max)]))])])
        let converter = IRLayoutConverter()
        let native = try converter.checkedImportLibrary(input, tech: .standard())
        let output = try converter.exportLibrary(native, tech: .standard())
        guard case .arrayRef(let actual) = output.cells[1].elements[0] else { Issue.record("Expected AREF"); return }
        guard case .arrayRef(let expected) = input.cells[1].elements[0] else { return }
        #expect(actual.referencePoints == expected.referencePoints)
    }

    @Test func oldJSONDefaultsRemainDecodable() throws {
        let document = LayoutDocument(name: "legacy", cells: [.init(name: "TOP", shapes: [
            .init(layer: .init(name: "M1", purpose: "drawing"), geometry: .rect(.init(origin: .zero, size: .init(width: 1, height: 1))))],
            labels: [.init(text: "legacy", position: .zero, layer: .init(name: "M1", purpose: "drawing"))])])
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(document)) as? [String: Any])
        object.removeValue(forKey: "metadata"); object.removeValue(forKey: "coordinatePolicy")
        var cells = try #require(object["cells"] as? [[String: Any]])
        cells[0].removeValue(forKey: "sourceProperties")
        var labels = try #require(cells[0]["labels"] as? [[String: Any]])
        for key in ["transform", "properties", "sourceProperties"] { labels[0].removeValue(forKey: key) }
        cells[0]["labels"] = labels
        var shapes = try #require(cells[0]["shapes"] as? [[String: Any]])
        shapes[0].removeValue(forKey: "sourceProperties"); cells[0]["shapes"] = shapes; object["cells"] = cells
        let decoded = try JSONDecoder().decode(LayoutDocument.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded == document)
        #expect(decoded.coordinatePolicy == .nearest)
    }
    @Test func actualStandardBytesRetainPoseAndPropertyScopesAndRefuseLoss() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("interchange-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("Cleanup failed: \(error)") } }
        let properties = [IRProperty(attribute: 7, value: "key=first"), .init(attribute: 9, value: "key=second")]
        let text = IRText(layer: 1, transform: .init(mirrorX: true, magnification: 2, angle: 90),
            position: .init(x: -1001, y: 2000), string: "POSE", properties: properties)
        let input = IRLibrary(name: "bytes", databaseUnitScale: try .init(databaseUnitsPerMicrometer: 1000),
            cells: [.init(name: "TOP", elements: [.text(text)])])
        let converter = MaskDataFormatConverter(tech: .standard())
        let native = try converter.importFromData(GDSLibraryWriter.write(input), format: .gds)
        let gds = directory.appendingPathComponent("pose.gds")
        try converter.exportDocument(native, to: gds, format: .gds)
        let bytes = try Data(contentsOf: gds)
        let actual = try GDSLibraryReader.read(bytes)
        #expect(actual.cells[0].elements == input.cells[0].elements)
        let oasis = directory.appendingPathComponent("scope.oas")
        let sentinel = Data("retained-previous-output".utf8)
        try sentinel.write(to: oasis)
        #expect(throws: LayoutIOError.self) { try converter.exportDocument(native, to: oasis, format: .oasis) }
        #expect(try Data(contentsOf: oasis) == sentinel)
        var scopes = native
        scopes.cells[0].labels[0].transform = LayoutTransform()
        scopes.metadata = ["source=key": "retained=value", "empty": ""]
        scopes.cells[0].properties = ["owner": "cell"]
        try converter.exportDocument(scopes, to: oasis, format: .oasis)
        let restored = try converter.importDocument(from: oasis, format: .oasis)
        #expect(restored.metadata == scopes.metadata)
        #expect(restored.cells[0].properties == scopes.cells[0].properties)
        #expect(restored.cells[0].labels[0].sourceProperties == scopes.cells[0].labels[0].sourceProperties)
        #expect(throws: LayoutIOError.self) { try converter.exportDocument(scopes, to: gds, format: .gds) }
        #expect(try Data(contentsOf: gds) == bytes)
        scopes.cells[0].labels[0].position.x = 0.0004
        #expect(throws: LayoutIOError.self) { try converter.exportDocument(scopes, to: oasis, format: .oasis) }
    }
    @Test func sourceTerminalTextRetainsRawPropertiesThroughJSONAndExport() throws {
        let layer = LayoutLayerID(name: "M1", purpose: "drawing"), net = LayoutNet(name: "N")
        let pin = LayoutPin(name: "P", position: .init(x: 1, y: 1), size: .init(width: 1, height: 1),
            layer: layer, netID: net.id, direction: .output)
        let metal = LayoutShape(layer: layer, netID: net.id,
            geometry: .rect(.init(origin: .init(x: 0.5, y: 0.5), size: .init(width: 1, height: 1))),
            properties: ["def.pin.name": "P"])
        let converter = IRLayoutConverter()
        var source = try converter.exportLibrary(.init(name: "terminal", cells: [
            .init(name: "TOP", shapes: [metal], pins: [pin], nets: [net])]), tech: .standard())
        let textIndex = try #require(source.cells[0].elements.firstIndex { if case .text = $0 { return true }; return false })
        guard case .text(var text) = source.cells[0].elements[textIndex] else { return }
        text.properties.append(contentsOf: [.init(attribute: 7, value: "retained=first"),
            .init(attribute: 9, value: "retained=second"), .init(attribute: 11, value: "opaque")])
        source.cells[0].elements[textIndex] = .text(text)
        let native = try converter.checkedImportLibrary(source, tech: .standard())
        let decoded = try JSONDecoder().decode(LayoutDocument.self, from: JSONEncoder().encode(native))
        let output = try converter.exportLibrary(decoded, tech: .standard())
        let actual = try #require(output.cells[0].elements.compactMap { element -> IRText? in
            if case .text(let value) = element { return value }; return nil
        }.first)
        #expect(actual.properties == text.properties)
        #expect(decoded.cells[0].pins[0].sourceProperties.map(\.attribute) == text.properties.map(\.attribute))
    }
    @Test func declaredGDSProjectionNeverDiscardsRawOASISCellRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gds-projection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("Cleanup failed: \(error)") } }
        let native = LayoutDocument(name: "projection", cells: [.init(name: "TOP", properties: ["FIXED_BBOX": "0 0 10 4"])])
        let converter = MaskDataFormatConverter(tech: .standard())
        let gds = directory.appendingPathComponent("native.gds"), oasis = directory.appendingPathComponent("source.oas")
        try converter.exportDocument(native, to: gds, format: .gds)
        let previous = try Data(contentsOf: gds)
        #expect(try GDSLibraryReader.read(previous).cells[0].properties.isEmpty)
        try converter.exportDocument(native, to: oasis, format: .oasis)
        let source = try converter.importDocument(from: oasis, format: .oasis)
        #expect(source.cells[0].properties == native.cells[0].properties)
        #expect(source.cells[0].sourceProperties == [.init(attribute: 0, value: "FIXED_BBOX=0 0 10 4")])
        #expect(throws: LayoutIOError.self) { try converter.exportDocument(source, to: gds, format: .gds) }
        #expect(throws: LayoutIOError.self) { try GDSFormatConverter(tech: .standard()).exportDocument(source, to: gds, format: .gds) }
        #expect(try Data(contentsOf: gds) == previous)
    }
}
