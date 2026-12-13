# Cell-local derived layer erosion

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
