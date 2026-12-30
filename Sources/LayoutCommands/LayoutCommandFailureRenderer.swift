import Foundation
import LayoutIO

public struct LayoutCommandFailureRenderer: Sendable {
    public init() {}

    public func output(for error: any Error) -> LayoutCommandFailureOutput {
        let errorCode = errorCode(for: error)
        return LayoutCommandFailureOutput(
            errorCode: errorCode,
            reason: reason(for: error),
            message: error.localizedDescription,
            suggestedActions: suggestedActions(for: error)
        )
    }

    public func jsonString(for error: any Error) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(output(for: error))
        return String(decoding: data, as: UTF8.self)
    }

    private func errorCode(for error: any Error) -> String {
        if let error = error as? LayoutIOError {
            switch error {
            case .missingStandardCellLibrary: return "missing_standard_cell_library"
            case .unresolvedCellMaster: return "unresolved_cell_master"
            case .unresolvedTerminal: return "unresolved_terminal"
            case .unsupportedSourcePin: return "unsupported_source_pin"
            default: return "layout_io_failed"
            }
        }
        guard let error = error as? LayoutCommandError else {
            return "layout_command_failed"
        }
        switch error {
        case .unsupportedSchemaVersion:
            return "unsupported_schema_version"
        case .missingDocumentIDForNewDocument:
            return "missing_document_id_for_new_document"
        case .duplicateCellID:
            return "duplicate_cell_id"
        case .duplicateNetID:
            return "duplicate_net_id"
        case .netNotFound:
            return "net_not_found"
        case .duplicateShapeID:
            return "duplicate_shape_id"
        case .duplicateLabelID:
            return "duplicate_label_id"
        case .duplicateViaID:
            return "duplicate_via_id"
        case .duplicateInstanceID:
            return "duplicate_instance_id"
        case .cellNotFound:
            return "cell_not_found"
        case .shapeNotFound:
            return "shape_not_found"
        case .viaNotFound:
            return "via_not_found"
        case .instanceNotFound:
            return "instance_not_found"
        case .invalidInstanceHierarchy:
            return "invalid_instance_hierarchy"
        case .emptySelection:
            return "empty_selection"
        case .duplicateSelectionID:
            return "duplicate_selection_id"
        case .deterministicIDCollision:
            return "deterministic_id_collision"
        case .invalidRectSize:
            return "invalid_rect_size"
        case .invalidShapeGeometry:
            return "invalid_shape_geometry"
        case .missingRouteShapeID:
            return "missing_route_shape_id"
        case .unsupportedResizeGeometry:
            return "unsupported_resize_geometry"
        case .invalidResizeResult:
            return "invalid_resize_result"
        case .unsupportedSplitGeometry:
            return "unsupported_split_geometry"
        case .invalidSplitCoordinate:
            return "invalid_split_coordinate"
        case .invalidRepairBudget:
            return "invalid_repair_budget"
        case .invalidConstraint:
            return "invalid_constraint"
        case .constraintMemberNotFound:
            return "constraint_member_not_found"
        case .invalidUUID:
            return "invalid_uuid"
        case .invalidNumericValue:
            return "invalid_numeric_value"
        case .missingRequiredArgument:
            return "missing_required_argument"
        case .missingValueAfter:
            return "missing_value_after"
        case .duplicateArgument:
            return "duplicate_argument"
        case .unknownArgument:
            return "unknown_argument"
        case .invalidFormat:
            return "invalid_format"
        case .conflictingArguments:
            return "conflicting_arguments"
        case .conflictingArtifactPath:
            return "conflicting_artifact_path"
        case .missingCommandMode:
            return "missing_command_mode"
        }
    }

    private func reason(for error: any Error) -> String {
        if error is LayoutIOError { return "standard_layout_admission_failed" }
        guard let error = error as? LayoutCommandError else {
            return "layout_command_execution_failed"
        }
        switch error {
        case .unsupportedSchemaVersion:
            return "unsupported_schema"
        case .missingDocumentIDForNewDocument,
             .missingRequiredArgument,
             .missingValueAfter,
             .missingCommandMode:
            return "missing_input"
        case .duplicateCellID,
             .duplicateNetID,
             .duplicateShapeID,
             .duplicateLabelID,
             .duplicateViaID,
             .duplicateInstanceID,
             .duplicateSelectionID,
             .deterministicIDCollision,
             .duplicateArgument:
            return "duplicate_identifier"
        case .netNotFound,
             .cellNotFound,
             .shapeNotFound,
             .viaNotFound,
             .instanceNotFound,
             .missingRouteShapeID:
            return "missing_reference"
        case .invalidRectSize,
             .invalidShapeGeometry,
             .invalidResizeResult,
             .invalidSplitCoordinate:
            return "invalid_geometry"
        case .invalidInstanceHierarchy:
            return "invalid_hierarchy"
        case .emptySelection:
            return "invalid_selection"
        case .unsupportedResizeGeometry,
             .unsupportedSplitGeometry:
            return "unsupported_geometry"
        case .invalidRepairBudget:
            return "invalid_budget"
        case .invalidConstraint:
            return "invalid_constraint"
        case .constraintMemberNotFound:
            return "missing_reference"
        case .invalidUUID,
             .invalidNumericValue:
            return "invalid_cli_argument"
        case .unknownArgument,
             .invalidFormat,
             .conflictingArguments:
            return "invalid_cli_argument"
        case .conflictingArtifactPath:
            return "artifact_path_conflict"
        }
    }

    /// Names the correction of the violated input contract, or nothing when the
    /// failure is not an input-contract violation.
    private func suggestedActions(for error: any Error) -> [String] {
        if let error = error as? LayoutIOError {
            return correction(for: error).map { [$0] } ?? []
        }
        guard let error = error as? LayoutCommandError else { return [] }
        return correction(for: error).map { [$0] } ?? []
    }

    private func correction(for error: LayoutIOError) -> String? {
        switch error {
        case .fileNotFound, .readFailed:
            return "provide-readable-input-file"
        case .unsupportedFormat:
            return "select-supported-layout-format"
        case .missingStandardCellLibrary:
            return "provide-standard-cell-library"
        case .unresolvedCellMaster:
            return "correct-cell-master-reference"
        case .unresolvedTerminal:
            return "correct-source-terminal-reference"
        case .writeFailed,
             .conversionFailed,
             .incompatibleStandardCellMask,
             .unsupportedStandardCellMask,
             .unsupportedSourcePin,
             .unsupportedTechnologyAntenna,
             .unsupportedTechnologyEnclosure,
             .unsupportedTechnologyCutRule:
            return nil
        }
    }

    private func correction(for error: LayoutCommandError) -> String? {
        switch error {
        case .unsupportedSchemaVersion:
            return "provide-supported-request-schema-version"
        case .missingDocumentIDForNewDocument:
            return "provide-document-id"
        case .missingRequiredArgument,
             .missingValueAfter,
             .missingCommandMode:
            return "provide-required-layout-command-argument"
        case .duplicateCellID,
             .duplicateNetID,
             .duplicateShapeID,
             .duplicateLabelID,
             .duplicateViaID,
             .duplicateInstanceID,
             .duplicateSelectionID:
            return "provide-unique-id"
        case .netNotFound:
            return "provide-existing-net-id"
        case .cellNotFound:
            return "provide-existing-cell-id"
        case .shapeNotFound:
            return "provide-existing-shape-id"
        case .viaNotFound:
            return "provide-existing-via-id"
        case .instanceNotFound:
            return "provide-existing-instance-id"
        case .missingRouteShapeID:
            return "provide-route-shape-id"
        case .invalidRectSize:
            return "provide-positive-size"
        case .invalidShapeGeometry:
            return "provide-valid-shape-geometry"
        case .invalidResizeResult:
            return "correct-resize-delta"
        case .invalidSplitCoordinate:
            return "provide-split-coordinate-inside-shape"
        case .invalidInstanceHierarchy:
            return "provide-acyclic-cell-reference"
        case .emptySelection:
            return "provide-non-empty-selection"
        case .unsupportedResizeGeometry,
             .unsupportedSplitGeometry:
            return "provide-rectangle-shape-id"
        case .invalidRepairBudget:
            return "provide-positive-repair-budget"
        case .invalidConstraint:
            return "correct-layout-constraint"
        case .constraintMemberNotFound:
            return "provide-existing-constraint-member-id"
        case .invalidUUID:
            return "provide-valid-uuid"
        case .invalidNumericValue:
            return "provide-valid-numeric-value"
        case .duplicateArgument:
            return "remove-duplicate-cli-argument"
        case .unknownArgument:
            return "remove-unknown-cli-argument"
        case .invalidFormat:
            return "select-supported-layout-format"
        case .conflictingArguments:
            return "remove-conflicting-cli-argument"
        case .conflictingArtifactPath:
            return "provide-distinct-artifact-paths"
        case .deterministicIDCollision:
            return nil
        }
    }
}
