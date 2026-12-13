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
