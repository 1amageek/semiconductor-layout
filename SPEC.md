# SemiconductorLayout specification

## Tool and agent responsibility

This package computes, edits and verifies layout. Its caller, an agent or a
person, chooses the goal, the edit, the conditions and the next step. The
package stays fully useful to a developer when no agent exists.

| Subject | Caller decides | Package returns |
|---|---|---|
| DRC, connectivity, extraction, LVS comparison | Document, cell, technology, electrical context and limits | Rule, location, measured and required value, identifiers and typed failures |
| Requested repair | Cell, technology, budget and report path | Applied verified edits, every remaining violation with the reason it remains, and whether a fixed point was reached |
| Requested net completion | Cell, net, layer, width, technology and route policy | Added geometry with connectivity and DRC facts before and after, or a typed failure |
| Edits | Operation, target, geometry and identifiers | The edited document and its artifact identity |

### Findings carry no proposal

A violation, extraction issue, connectivity diagnosis or constraint result
reports facts only. It has no suggested fix, repair hint, action list, priority
or policy recommendation, and message text contains none. Flylines are measured
gaps between islands. They are not a route.

`suggestedActions` exists only on command failures and on DRC diagnostics that
refuse input. It holds at most one entry, and only when the caller's input
violates its contract: a malformed or missing field, an undefined reference, a
missing or unreadable file, an unsupported format or schema, or a refused
capture limit, which it names without a value. It is empty for unsupported
geometry, geometry or routing failure, cancellation and write failure.

### Requested repair

`layout.fix-all-violations` and the editor's fix-all command run only when the
caller requests them. Neither has a default budget. Every returned edit removes
its violation without creating a new error in a complete DRC check. A residual
states that the engine implements no strategy for the kind, that every evaluated
edit was blocked, that the geometry is outside the editable cell, that required
context is absent, or that the budget ran out. It never names another command.
The sweep reports a fixed point only when no repairable violation remains.

### Operation catalog

`layout-command --action-domain` lists the operations this package executes. Each
verification gate names a check that the operation itself performs. The catalog
claims no approval and no check owned by another product.

### Acceptance

| Contract | Verification |
|---|---|
| Real DRC, connectivity and extraction findings keep their facts, and their JSON has no proposal key | `ToolResponsibilityBoundaryTests`, `DRCViolationMetadataTests`, `LiveLVSSessionTests` |
| An input-contract failure names one correction and any other failure names none | `ToolResponsibilityBoundaryTests`, `LayoutCommandCLIOptionsTests` |
| A sweep that exhausts its budget reports each remaining violation, including repairable ones | `LayoutRepairEngineTests`, `ToolResponsibilityBoundaryTests` |
| A fix-all request without a budget is refused | `ToolResponsibilityBoundaryTests` |
| The catalog has exactly the declared operation IDs and gates | `LayoutCommandRunnerTests`, `ToolResponsibilityBoundaryTests` |

## Cell-local derived layer erosion

LayoutVerify owns the meaning of `LayoutDerivedLayerRule.Operation.shrink`.
For a positive finite distance on supported rectilinear cell-local inputs,
retain exactly the positive-area locus where a closed axis-aligned square
of that radius is contained in the union of the selected layers. Preserve
gaps, notches and holes. Splitting a source rectangle at a shared edge,
overlapping it with a duplicate or reordering the source list preserves
coverage. Distance zero preserves the existing identity operation.
Invalid distances and unsupported geometry keep the existing rejection path.

A derived rectangle records the unique input IDs with positive area in
its expanded footprint. Preserve a net only when the nonempty set of known
contributor nets has a single member. Repeated evaluation of the same input
must produce identical IDs. Source geometry and hierarchy stay immutable.

Verify a split plate, conflicting nets and every union of a 3 by 3 bitmap
against an independent square containment test. Recheck incremental derived
layer rebuild and direct DRC. Correlate unsplit and split Sky130 plates
with the same full Magic deck. This contract applies per cell and does not
establish cross-instance morphological composition.

## Rectangular erosion

`shrink-xy` retains the points whose closed rectangle of half-width
`operationWidth` in X and half-height `operationDistance` in Y is covered
by the source union. Both margins must be present, finite, nonnegative
and representable at the document resolution. There must be at least one
source. Direct and incremental DRC reject incomplete rules before evaluation.
The existing `shrink` operation and encoding retain equal margins.
Check asymmetric and swapped axes, a split source, invalid configurations,
zero margins and encoded round trips. Consumers combine independent
orientations on each cut without changing the LEF admission policy.

## Exact isolated polygon angle

For exact geometric DRC with only an angle rule (45 or 90 degrees), admit
a single unconnected strictly convex polygon on its declared layer. Verify
every edge including the closing edge on the exact database lattice and
retain the captured hierarchy. An off-angle edge must identify its source,
layer and rule. No angular tolerance applies to admission. Reject invalid
coordinates, non-simple or degenerate rings, cancellation and exhausted
budgets. Additional checks, connectivity, devices and hierarchy retain the
existing full-kernel requirements. No development or incremental admission
is implied. Test both windings, boundary slopes, near misses, unsupported
inputs and a multi-rule counterexample through LayoutDRCService.

## Physical minimum-cut count

For a conductor pair, retain the existing scoped net, stack and positive-area
eligibility checks. Count physically distinct openings on the cut layer.
Take the union of eligible explicit cut geometry and via cuts. Count each
connected component intersecting the conductor overlap in positive area once.
Positive-area intersections and shared nonzero edge segments join transitively.
Point contact keeps openings separate. Count full features before intersection
so a hole in the overlap cannot split a single opening. Retain every contributing
shape and via ID in source order, including redundant representations.

| Contract | Check |
|---|---|
| Count independent of source multiplicity | Duplicate shapes, via plus shape, transitive overlaps, separate and corner contacts |
| Re-evaluation | Incremental changes and repair must agree with batch checks |
| Standard masks | Same-layer GDS boundaries exercise exact geometry through DRCEngine |
