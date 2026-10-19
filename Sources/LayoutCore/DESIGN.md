# LayoutCore

## Purpose and Scope
Canonical value-owned layout cells, geometry, nets, pins and instances. Parent:
[package](../../DESIGN.md). Children: [ViaGeometry](ViaGeometry/DESIGN.md) and
[PathGeometry](PathGeometry/DESIGN.md).

## Responsibilities and Boundaries
Own physical state and affine geometry semantics. Technology rules, electrical
models, verification and persistence operations are outside this module.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Canonical physical state | Package composition | Preserve standard-format semantics |
| [ViaGeometry](ViaGeometry/DESIGN.md) | child | Ordered local geometry placement | Hierarchical via footprints | Transform order is part of identity |
| [PathGeometry](PathGeometry/DESIGN.md) | child | Signed endpoint extensions and miter outline | Shared path semantics | Magnification scales width and explicit extensions |
| [LayoutVerify](../LayoutVerify/DESIGN.md) | used by | Geometry and hierarchy values | Physical contact consumers | Definition and pose must travel together |

## Architecture
```mermaid
flowchart LR
  Cell[Cell and instances] --> Geometry[Shapes and pins]
  Cell --> Via[ViaGeometry]
  Geometry --> Consumer[LayoutVerify and LayoutIO]
  Via --> Consumer
```

## Contracts and Invariants
Physical state is represented by `Sendable` value types. Instance transforms
apply to physical extents as well as placement centers. Serialization preserves
all represented geometry and transform fields. Exact quarter-turn rotations use
coordinate permutations so rectilinear edges remain rectilinear without tolerance
widening. Pin transforms return world extents; arbitrary-angle extents are
axis-aligned envelopes, not exact pin polygons.

## Verification and Change Impact
[LayoutCoreTests](../../Tests/LayoutCoreTests) owns value and serialization
contracts; [LayoutAutoGenTests](../../Tests/LayoutAutoGenTests) owns the shared
contact-path behavioral evidence. Geometry schema changes affect LayoutIO,
LayoutTech and LayoutVerify consumers.

Path transforms scale width by the magnitude of uniform magnification, as well
as transforming centerline points; reflection does not make width negative.
Hierarchy capture retains full transformed pin rectangles separately from UI
envelopes. The behavioral owner is `LayoutAutoGenTests/HierarchyCaptureTests`.

Canonical pins represent one exact single-layer rectangle and an optional typed
`LayoutPinDirection` (`input`, `output`, `inout`, `feedthrough`). Direction is a
source fact independent of the electrical role; missing direction is not coerced.
Pin transforms and JSON retain direction. More complex port geometry is not
represented by a bounding box; source adapters must reject it before publication.

### Standard interchange state
Canonical values retain ordered `LayoutProperty` source records (attribute and
string value) alongside the existing editable named-property dictionaries. Raw
records preserve duplicate order and attributes. The named projection uses the
existing last-value rule; export keeps untouched records and updates/removes all
records for an explicitly edited key, retaining their attributes. New dictionary
keys become named attribute-zero records. No source property cache is shared.
Labels retain a translation-free affine text transform and properties; instances
retain source properties independently of their editable name. Library metadata
is a document-owned string dictionary. JSON decodes missing additive fields using
legacy defaults. These values remain unconditionally Sendable on every target.

`LayoutCoordinatePolicy` owns standard-output grid intent: newly constructed and
legacy JSON documents keep nearest-DBU quantization; standard imports select exact
grid preservation. Callers may explicitly choose nearest quantization. Exact export
requires reconstruction on the selected DBU grid (allowing arithmetic noise up to
four ULPs in the multiplied value, as in the existing signed-extension mapping),
and rejects meaningful fractional coordinates before publishing bytes.

Source-bound pins retain the raw properties of their paired terminal TEXT record.
Those records travel through JSON and pin transforms; LayoutIO reconciles typed
terminal metadata without deleting other source records or attributes.

Raw-aware initializers derive the named projection when the caller omits it; an
explicit dictionary, including empty, is an edit intent. Legacy initializer
signatures and defaults remain callable.

Cell sourceProperties denote actual standard mask CELL records. Derived DEF/LEF
bookkeeping belongs to the editable canonical dictionary without claiming raw
CELL provenance. [LayoutIO](../LayoutIO/DESIGN.md) owns each format projection;
raw records and library metadata remain source facts across that boundary.
