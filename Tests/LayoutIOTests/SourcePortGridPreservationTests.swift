import Foundation
import Testing
import GDSII
import LayoutIR
import LayoutCore
import LayoutTech
import LayoutIO

@Suite("Source port grid preservation", .timeLimit(.minutes(1)))
struct SourcePortGridPreservationTests {
    private let converter = MaskDataFormatConverter(tech: .sampleProcess())

    private func source(x1: Int32, x2: Int32) -> Data {
        Data("""
        VERSION 5.8 ; DESIGN TOP ; UNITS DISTANCE MICRONS 2000 ;
        PINS 1 ; - b + NET b + DIRECTION INOUT + LAYER M1 ( \(x1) -1260 ) ( \(x2) -580 ) + FIXED ( 0 0 ) N ; END PINS
        NETS 1 ; - b ( PIN b ) ; END NETS END DESIGN
        """.utf8)
    }

    private func roundTrip(_ bytes: Data, x1: Int32, x2: Int32) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-port-grid-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("Cleanup failed: \(error)") } }
        let native = try converter.importFromData(bytes, format: .def)
        let pin = try #require(native.cells[0].pins.first)
        let output = directory.appendingPathComponent("actual.gds")
        try converter.exportDocument(native, to: output, format: .gds)
        let standard = try GDSLibraryReader.read(Data(contentsOf: output))
        let boundary = try #require(standard.cells[0].elements.compactMap { element -> IRBoundary? in
            if case .boundary(let value) = element { return value }; return nil
        }.first)
        #expect(Set(boundary.points) == Set([IRPoint(x: x1, y: -1260), .init(x: x2, y: -1260),
            .init(x: x2, y: -580), .init(x: x1, y: -580)]))
        let text = try #require(standard.cells[0].elements.compactMap { element -> IRText? in
            if case .text(let value) = element { return value }; return nil
        }.first)
        #expect(text.position == .init(x: Int32((Int64(x1) + Int64(x2)) / 2), y: -920))
        let restored = try converter.importDocument(from: output, format: .gds)
        let actual = try #require(restored.cells[0].pins.first)
        #expect(actual.id == pin.id && actual.position == pin.position && actual.size == pin.size)
        #expect(actual.direction == pin.direction && actual.role == pin.role)
        #expect(restored.cells[0].nets.first { $0.id == actual.netID }?.name == "b")
    }

    @Test func actualDRCLVSSourceRectangleRoundTripsWithoutCancellation() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/SourcePortCancellation/actual.def")
        try roundTrip(Data(contentsOf: path), x1: -120, x2: 2960)
    }

    @Test(arguments: [(Int32(-2), Int32(2_000_000_000)),
                      (Int32(-2_000_000_000), Int32(2)),
                      (Int32(1_999_999_600), Int32(1_999_999_998))])
    func integerEndpointsSurviveNearZeroAndLargeCenterCancellation(_ endpoints: (Int32, Int32)) throws {
        try roundTrip(source(x1: endpoints.0, x2: endpoints.1), x1: endpoints.0, x2: endpoints.1)
    }

    @Test(arguments: ["off-grid-metal", "misaligned-pin", "off-grid-size"])
    func actualInvalidEditsFailAtomically(_ mode: String) throws {
        var native = try converter.importFromData(source(x1: -120, x2: 2960), format: .def)
        switch mode {
        case "off-grid-metal":
            guard case .rect(var rect) = native.cells[0].shapes[0].geometry else {
                Issue.record("Expected the imported source rectangle"); return
            }
            rect.origin.x = rect.origin.x.nextUp
            native.cells[0].shapes[0].geometry = .rect(rect)
        case "misaligned-pin": native.cells[0].pins[0].position.x += 0.0005
        case "off-grid-size": native.cells[0].pins[0].size.width = native.cells[0].pins[0].size.width.nextUp
        default: Issue.record("Unknown fixture"); return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-port-refusal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("Cleanup failed: \(error)") } }
        let output = directory.appendingPathComponent("actual.gds"), previous = Data("previous complete artifact".utf8)
        try previous.write(to: output)
        do {
            try converter.exportDocument(native, to: output, format: .gds)
            Issue.record("Invalid source edit must refuse export")
        } catch LayoutIOError.unsupportedSourcePin {
            // Expected source-bound admission failure before output publication.
        }
        #expect(try Data(contentsOf: output) == previous)
    }
}
