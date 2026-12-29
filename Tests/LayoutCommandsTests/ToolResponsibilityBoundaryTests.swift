import Foundation
import LayoutCommands
import LayoutCore
import LayoutIO
import LayoutTech
import LayoutVerify
import Testing

/// Verifies through the public command service that this package returns facts
/// and never proposes the caller's next step.
@Suite("Tool responsibility boundary", .timeLimit(.minutes(1)))
struct ToolResponsibilityBoundaryTests {
    private static let m1 = LayoutLayerID(name: "M1", purpose: "drawing")
    private static let cellID = UUID(uuidString: "00000000-0000-0000-0000-00000000B001")!
    private static let proposalKeys: Set<String> = [
        "suggestedFix", "repairHint", "repairCandidates", "nextActions", "priority",
        "policyApplicability", "issueCountsByPolicyApplicability", "policyReviewCandidateCount",
    ]

    @Test("Inspection JSON reports violations as facts without a proposal key")
    func inspectionReportsFactsOnly() throws {
        let fixture = try Self.makeFixture()
        defer { Self.remove(fixture.directory) }

        let response = try LayoutCommandCLIService().runWithExitStatus(
            options: LayoutCommandCLIOptions(arguments: [
                "--inspect-document", "--input", fixture.path("input.json"), "--input-format", "json",
                "--tech", fixture.path("tech.json"), "--json",
            ])
        )
        let data = Data(response.output.utf8)
        let inspection = try JSONDecoder().decode(LayoutDocumentInspectionResult.self, from: data)
        let violations = try #require(inspection.verification?.drc.violations)
        let width = try #require(violations.first { $0.kind == "minWidth" })

        #expect(response.exitCode == 1)
        #expect(inspection.schemaVersion == .v3)
        #expect(abs(try #require(width.measured) - 0.1) < 1e-9)
        #expect(width.required == 0.2)
        #expect(width.shapeIDs.count == 1)
        #expect(violations.contains { $0.kind == "disconnectedOpen" && !$0.netReferences.isEmpty })
        #expect(try Self.keys(in: data).isDisjoint(with: Self.proposalKeys))
    }

    @Test("A repair that exhausts its budget reports every remaining violation as a fact")
    func exhaustedRepairReportsEveryRemainder() throws {
        let fixture = try Self.makeFixture()
        defer { Self.remove(fixture.directory) }
        let requestURL = fixture.directory.appendingPathComponent("request.json")
        try JSONEncoder().encode(Self.repairRequest(budget: 1)).write(to: requestURL)

        let response = try LayoutCommandCLIService().runWithExitStatus(
            options: LayoutCommandCLIOptions(arguments: ["--request", requestURL.path, "--json"])
        )
        let data = try Data(contentsOf: fixture.directory.appendingPathComponent("artifacts/repair.json"))
        let report = try JSONDecoder().decode(LayoutRepairSweepReport.self, from: data)
        let edited = try LayoutDocumentSerializer().decodeDocument(
            Data(contentsOf: fixture.directory.appendingPathComponent("artifacts/layout.json"))
        )
        let remaining = LayoutDRCService().run(
            document: edited,
            tech: Self.tech(),
            electricalContext: .deviceAwareMOS
        ).violations

        #expect(response.exitCode == 1)
        #expect(report.schemaVersion == 2)
        #expect(report.appliedRepairCount == 1)
        #expect(!report.reachedFixedPoint)
        #expect(report.residualViolationCount == remaining.count)
        #expect(Set(report.residuals.map(\.reasonCode)) == ["budget_exhausted", "unsupported_kind"])
        #expect(try Self.keys(in: data).isDisjoint(with: Self.proposalKeys.union(["suggestedActions"])))
    }

    @Test("A repair request without a budget is refused before any output is written")
    func repairRequiresCallerBudget() throws {
        let fixture = try Self.makeFixture()
        defer { Self.remove(fixture.directory) }
        let encoded = try JSONEncoder().encode(Self.repairRequest(budget: 16))
        let text = String(decoding: encoded, as: UTF8.self)
        let withoutBudget = text
            .replacingOccurrences(of: "\"budget\":16,", with: "")
            .replacingOccurrences(of: ",\"budget\":16", with: "")
        #expect(withoutBudget != text)
        let requestURL = fixture.directory.appendingPathComponent("request.json")
        try Data(withoutBudget.utf8).write(to: requestURL)

        #expect(throws: DecodingError.self) {
            _ = try LayoutCommandCLIService().runWithExitStatus(
                options: LayoutCommandCLIOptions(arguments: ["--request", requestURL.path, "--json"])
            )
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.path("artifacts/layout.json")))
    }

    @Test("Input-contract failures name one correction and other failures name none")
    func failureCorrectionsAreLimitedToInput() throws {
        let fixture = try Self.makeFixture()
        defer { Self.remove(fixture.directory) }
        let unknownCell = UUID()

        do {
            _ = try LayoutCommandRunner().run(
                request: Self.repairRequest(budget: 1, cellID: unknownCell),
                baseURL: fixture.directory
            )
            Issue.record("An undefined cell must be refused")
        } catch {
            let output = LayoutCommandFailureRenderer().output(for: error)
            #expect(output.errorCode == "cell_not_found")
            #expect(output.message.contains(unknownCell.uuidString))
            #expect(output.suggestedActions == ["provide-existing-cell-id"])
        }

        let renderer = LayoutCommandFailureRenderer()
        #expect(renderer.output(for: LayoutIOError.unsupportedFormat(.cif)).suggestedActions
            == ["select-supported-layout-format"])
        let otherFailures: [any Error] = [
            LayoutIOError.writeFailed("disk full"),
            LayoutIOError.conversionFailed("off-grid coordinate"),
            RoutingFailure.blocked,
        ]
        for error in otherFailures {
            #expect(renderer.output(for: error).suggestedActions.isEmpty)
        }
    }

    @Test("DRC refusals name only a defective input or the limit that refused it")
    func drcRefusalsNameInputOrLimit() {
        let childID = UUID()
        let top = LayoutCell(name: "TOP", instances: [LayoutInstance(cellID: childID, name: "missing")])
        let undefined = LayoutDRCService().run(
            document: LayoutDocument(name: "undefined", cells: [top], topCellID: top.id),
            tech: Self.tech()
        )
        #expect(undefined.diagnostics.map(\.code) == ["drc.missing_child_cell"])
        #expect(undefined.diagnostics.map(\.suggestedActions) == [["define_referenced_child_cell"]])

        let document = Self.document()
        let limited = LayoutDRCService().run(
            document: document,
            tech: Self.tech(),
            limits: LayoutConductorCaptureLimits(hierarchy: LayoutHierarchyCaptureLimits(
                maximumOccurrences: 10, maximumObjects: 1, maximumGeometryPoints: 1_000, maximumDepth: 8
            ))
        )
        #expect(limited.diagnostics.map(\.code) == ["drc.hierarchy_limit_exceeded"])
        #expect(limited.diagnostics.map(\.suggestedActions) == [["limits.hierarchy.maximumObjects"]])

        let cancelled = LayoutDRCService().run(document: document, tech: Self.tech(), isCancelled: { true })
        #expect(cancelled.hasErrors)
        #expect(cancelled.diagnostics.allSatisfy { $0.suggestedActions.isEmpty })
    }

    @Test("The operation catalog claims no approval and no external verification")
    func catalogClaimsOnlyOwnChecks() throws {
        let response = try LayoutCommandCLIService().runWithExitStatus(
            options: LayoutCommandCLIOptions(arguments: ["--action-domain", "--json"])
        )
        let snapshot = try JSONDecoder().decode(
            LayoutActionDomainSnapshot.self,
            from: Data(response.output.utf8)
        )
        let claims = snapshot.operations.flatMap { $0.preconditions + $0.effects + $0.verificationGates }

        #expect(snapshot.operations.count == 23)
        #expect(!claims.contains { $0.contains("approv") || $0.contains("review") })
        #expect(Set(claims).isDisjoint(with: ["native-drc", "native-lvs"]))
    }

    /// Represents a failure outside the command input contract.
    private enum RoutingFailure: Error {
        case blocked
    }

    private struct Fixture {
        let directory: URL

        func path(_ name: String) -> String { directory.appendingPathComponent(name).path }
    }

    private static func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolResponsibilityBoundaryTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = Fixture(directory: directory)
        let serializer = LayoutDocumentSerializer()
        try serializer.encodeDocument(document()).write(to: directory.appendingPathComponent("input.json"))
        try serializer.encodeTech(tech()).write(to: directory.appendingPathComponent("tech.json"))
        return fixture
    }

    private static func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Could not remove test directory: \(error)")
        }
    }

    private static func repairRequest(budget: Int, cellID: UUID = Self.cellID) -> LayoutCommandRequest {
        LayoutCommandRequest(
            inputDocumentPath: "input.json",
            outputDocumentPath: "artifacts/layout.json",
            artifactManifestPath: "artifacts/manifest.json",
            resultPath: "artifacts/result.json",
            commands: [.fixAllViolations(FixAllViolationsCommand(
                cellID: cellID, technologyPath: "tech.json", reportPath: "artifacts/repair.json", budget: budget
            ))]
        )
    }

    /// Two narrow shapes that have a computable repair and one open net that has none.
    private static func document() -> LayoutDocument {
        let net = LayoutNet(name: "open")
        func shape(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ netID: UUID?) -> LayoutShape {
            LayoutShape(layer: m1, netID: netID, geometry: .rect(LayoutRect(
                origin: LayoutPoint(x: x, y: y), size: LayoutSize(width: width, height: height)
            )))
        }
        let cell = LayoutCell(id: cellID, name: "TOP", shapes: [
            shape(0, 0, 0.1, 1, nil), shape(0, 5, 0.1, 1, nil),
            shape(20, 20, 1, 0.4, net.id), shape(25, 20, 1, 0.4, net.id),
        ], nets: [net])
        return LayoutDocument(name: "boundary", cells: [cell], topCellID: cell.id)
    }

    private static func tech() -> LayoutTechDatabase {
        LayoutTechDatabase(
            units: .defaultUnits,
            grid: 0.01,
            layers: [LayoutLayerDefinition(
                id: m1, displayName: "M1", gdsLayer: 1, gdsDatatype: 0,
                color: LayoutColor(red: 0.3, green: 0.5, blue: 0.9)
            )],
            vias: [],
            layerRules: [LayoutLayerRuleSet(
                layerID: m1, minWidth: 0.2, minSpacing: 0.2, minArea: 0.01, minDensity: 0, maxDensity: 1
            )]
        )
    }

    private static func keys(in data: Data) throws -> Set<String> {
        func collect(_ value: Any) -> Set<String> {
            if let object = value as? [String: Any] {
                return object.reduce(into: Set(object.keys)) { $0.formUnion(collect($1.value)) }
            }
            if let array = value as? [Any] {
                return array.reduce(into: []) { $0.formUnion(collect($1)) }
            }
            return []
        }
        return collect(try JSONSerialization.jsonObject(with: data))
    }
}
