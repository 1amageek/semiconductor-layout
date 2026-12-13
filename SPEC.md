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
