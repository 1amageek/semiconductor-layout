import Foundation
import LayoutCore

/// The computed result of a requested repair for one violation: a delta that
/// resolves it, verified against a DRC mirror before being returned.
///
/// Applying the delta through the editor's single edit stream removes the
/// violation without creating new error-class violations. That contract is
/// checked at computation time. Repairs are computed only when the caller
/// requests one; DRC findings never carry them.
public struct LayoutRepair: Sendable {
    /// The violation this repair resolves.
    public var violationID: UUID
    /// The verified document delta (one undo unit when applied).
    public var delta: LayoutEditDelta
    /// Human-readable action summary (English, shown in UI).
    public var summary: String

    public init(violationID: UUID, delta: LayoutEditDelta, summary: String) {
        self.violationID = violationID
        self.delta = delta
        self.summary = summary
    }
}

/// Why a violation has no computed repair. Infeasibility is a first-class
/// answer — the engine never silently skips a violation.
public enum LayoutRepairInfeasibility: Sendable, Equatable {
    /// The engine implements no repair strategy for the violation kind
    /// named by the associated text.
    case unsupportedKind(String)
    /// Every evaluated edit created new violations elsewhere.
    case blockedByNeighbours
    /// The violating geometry is not rectangular; growth/displacement
    /// strategies need a rect.
    case nonRectangularGeometry
    /// The violation references geometry the engine cannot edit (child
    /// occurrences of an instance).
    case childGeometry
    /// The violation payload lacks the references the strategy needs.
    case missingContext(String)
    /// The caller's repair budget ran out before this violation, which has a
    /// verified repair, was handled.
    case budgetExhausted
}

public enum LayoutRepairOutcome: Sendable {
    case repair(LayoutRepair)
    case infeasible(LayoutRepairInfeasibility)
}

/// Result of a fix-all convergence run: what was applied, what remains
/// with reasons, and whether a fixed point was reached within budget.
/// Every violation that remains after the sweep appears in `residuals`.
public struct LayoutRepairSweep: Sendable {
    public var appliedSummaries: [String]
    public var residuals: [(violation: LayoutViolation, reason: LayoutRepairInfeasibility)]
    public var reachedFixedPoint: Bool

    public init(
        appliedSummaries: [String],
        residuals: [(violation: LayoutViolation, reason: LayoutRepairInfeasibility)],
        reachedFixedPoint: Bool
    ) {
        self.appliedSummaries = appliedSummaries
        self.residuals = residuals
        self.reachedFixedPoint = reachedFixedPoint
    }
}
