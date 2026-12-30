# LayoutIO

## Purpose and Scope
Standard format adapters and canonical JSON persistence. Parent: [package](../../DESIGN.md).
Children: [DEFMasterComposition](DEFMasterComposition/DESIGN.md).

## Responsibilities and Boundaries
Own coordinate and transform translation between canonical LayoutCore values
and standard LayoutIR values. Geometry algorithms and process via definitions
are owned by LayoutCore and LayoutTech.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Standard-format composition | Developer and command IO | Preserve physical meaning across formats |
| [OASIS](../../../../Foundation/swift-mask-data/Sources/OASIS/DESIGN.md) | depends on | Standard signed PATH bytes and cell modality | Independent codec evidence | Exact pinned codec revision is required |
| [ViaPlacement](../../../../Foundation/swift-mask-data/Sources/LayoutIR/ViaPlacement/DESIGN.md) | depends on | Typed named via placement | DEF source semantics without fabricated paths | Verified immutable dependency must provide `IRElement.via` |
| [LayoutCore](../LayoutCore/DESIGN.md) | depends on | Coordinate-negation mirror flags | Canonical affine state | The mirror flag name alone does not establish axis semantics |
| [ViaGeometry](../LayoutCore/ViaGeometry/DESIGN.md) | depends on | Full local via placement | Persist all represented state | Standard via bridge remains explicitly incomplete |
| [TechnologyAntenna](../../../../Foundation/swift-mask-data/Sources/TechIR/TechnologyAntenna/DESIGN.md) | depends on | Ordered retained layer antenna declarations | Source retention is separate from native evaluation | Nonempty declarations require explicit unsupported admission |
| [TechnologyEnclosure](../../../../Foundation/swift-mask-data/Sources/TechIR/TechnologyEnclosure/DESIGN.md) | depends on | Ordered cut-layer enclosure declarations | Source pairs remain separate from scalar inter-layer rules | Exact adjacent layers and opposing-side alternatives require faithful admission |

## Architecture
```mermaid
flowchart LR
  Core[Canonical coordinates and affine state] --> Adapter[IRLayoutConverter]
  Adapter --> IR[Standard LayoutIR semantics]
  IR --> Formats[GDS OASIS DEF]
```

## Contracts and Invariants
Technology import scans every source layer before scale conversion or layout model
construction. Any retained `antennaStatements`, including an oxide-model-only
sequence and declarations on an unmapped layer, produce
`LayoutIOError.unsupportedTechnologyAntenna(layer:)`. The current LayoutTech
antenna model cannot preserve oxide scope, diffusion-dependent area/side-area
basis or piecewise-linear laws. The adapter neither drops these declarations nor
converts them into the independent legacy `IRTechAntennaRule` contract. Empty
statement arrays and explicitly supplied legacy coarse rules keep their existing
import behavior. Source-only `loadIRTech` remains available for inspection.

```text
retained LEF / JSON -> IRTech layer statements -> technology admission
    -> nonempty: typed unsupported, no LayoutTechDatabase
    -> empty: existing conversion, including explicit legacy coarse rules
```

Technology import also scans every source layer for retained `enclosures` before
scale conversion or model construction. Any nonempty array produces
`LayoutIOError.unsupportedTechnologyEnclosure(layer:)`, including a single
symmetric unqualified pair or a declaration on an unmapped layer. The current
scalar model lacks exact adjacent routing-layer identity, opposing-side pairs,
ABOVE/BELOW scope and OR alternatives. Import cannot synthesize a cut-to-itself
rule, reduce the pair to a scalar, or discard retained source conditions.
Explicit legacy `IRTechLibrary.enclosureRules` retain their independent
outer/inner-layer meanings and existing conversion when layer arrays are empty.
Source-only `loadIRTech` remains available for exact declaration inspection.

```text
LEF / JSON layer enclosures -> capability admission -> typed refusal
explicit legacy outer/inner rules + empty layer arrays -> existing scalar model
```

Retained `adjacentCutSpacings` and `minimumCuts` are refused in the same scan with
`LayoutIOError.unsupportedTechnologyCutRule(layer:)`. The scalar cut spacing and the
legacy minimum-cut rules cannot state the number of nearby cuts, the distance within
which cuts count together, or the side of the metal. A `preferredEnclosures`
declaration is a recommendation of the source and not a legality rule, so it does not
change admission.

Standard custom paths require both signed begin/end extension fields. They map
to canonical explicit micrometer distances and export as custom path records;
missing fields, nonfinite values and off-grid/overflow export fail before output.
Other path styles cannot carry ignored custom fields. OASIS import/export uses the verified codec revision with resolved endpoint distances and standard DBU per micrometer; omitted fields never reset extensions or borrow text/placement origins.

LayoutCore `mirrorX` negates the X coordinate; `mirrorY` negates Y.
LayoutIR `mirrorX` reflects about the X axis, negating Y before rotation.
Import maps that flag to canonical `mirrorY`. Export uses the XOR of canonical
mirror flags as the IR flag and adds 180 degrees to the angle when canonical
`mirrorX` is set. Both mirrors are therefore preserved, including array references.
Equivalent affine actions, rather than identical flag encodings, define preservation.

Canonical JSON persists full local via transforms. GDS/OASIS via export rejects
local poses that those bridges cannot round-trip; its incomplete implementation
marker remains until every layer footprint and pose is preserved.

### Typed DEF via placement import

`IRElement.via` is a placement, independently of wire paths. LayoutIR owns its
source-DBU origin, exact master name, declared route layer, transform and source
route properties. LayoutIO resolves the master to exactly one explicit technology
via or contact definition before publishing a document. Missing or duplicate
masters, unresolved or conflicting route layers, ambiguous route fields, blank declared nets and
nonfinite/nonorthogonal/non-unit transforms fail with `LayoutIOError`.
DEF orientation reflects about the X axis before counterclockwise rotation;
the adapter maps this to canonical `mirrorY` in definition-local
`LayoutVia.geometryTransforms`. Source library units, master name and net binding
remain exact. Generic via properties retain source route intent in canonical state. Import emits one `LayoutVia` and no `LayoutShape` for each typed
placement; pad and cut geometry comes exclusively from the technology definition.
Route-layer ID/display aliases use the same case-insensitive comparison as DEF's
explicit layer-number mapping; the physical GDS number and master landing layer
must still match. Alias comparison never rewrites the source route annotation.

```mermaid
flowchart LR
  DEF[DEF named via at source DBU] --> IR[IRVia placement]
  IR --> Admission[Unique master and orthogonal pose admission]
  Tech[Explicit via or contact definition] --> Admission
  Admission --> Via[LayoutVia with local transform and net]
  Via --> Capture[Native pad / cut / contact capture]
```

| Input | Adapter guarantee | Behavioral evidence |
|---|---|---|
| Standalone named via | No synthetic wire or duplicate placement | Four actual native DEF placement coordinates |
| Source units and net | Exact DBU-to-micrometer conversion and net identity | Imported units, positions and declared net |
| DEF orientation | Local transform applied before placement | Eight orthogonal poses and asymmetric footprints |
| Explicit technology | Master-selected pads, cuts and contacts | Native conductor capture with no shape sources |
| Invalid placement | Typed failure before document publication | Missing/duplicate master and invalid pose/layer cases |

### Named DEF via export

The existing `includeDEFRouteMetadata` boundary emits typed IRVia placements for
DEF, independently of wire geometry. Every placement must bind one explicit via
or contact master and a declared canonical net. Imported route kind, status,
layer alias, special width and shape are retained in generic LayoutVia properties;
partial or conflicting source intent fails rather than becoming a normal route.
The declared layer must resolve uniquely to a master landing layer and its physical
number. A native placement without source route properties serializes as a normal
ROUTED placement on the explicit master's bottom landing layer; this is an export
policy, not a recovered source fact. No net or master is inferred from geometry.

Finite orthogonal unit local transforms with zero local translation compose in
outermost-first order into one DEF orientation. Nonorthogonal, scaled or translated
local poses, non-top cell vias and missing/ambiguous bindings fail before the
atomic file write. Caller technology or retained explicit DEF VIAS records supply
masters; exporting a placement does not fabricate a master definition.

```mermaid
flowchart LR
  Via[Canonical via and properties] --> Admission[Master / net / layer / pose admission]
  Admission --> IR[Typed IRVia]
  IR --> DEF[DEF bytes with named placement]
  DEF --> Reimport[Typed reimport and native footprints]
```

DEF inverse conversion normalizes a separated placement to an explicit coordinate.
Wildcard coordinate spelling is not identity: resolved coordinates, source route
intent, master, net, units and native pad/cut/contact geometry are the invariants.
The other standard export branches and their incomplete implementation markers
remain unchanged.

## Failure, Concurrency, and Constraints
Unsupported representation is a typed `LayoutIOError` before output creation.
These mappings operate on value-owned state with no shared mutable cache.

## Verification and Change Impact
`IRTechEnclosureAdmissionTests` owns refusal of unqualified, asymmetric,
directional and repeated OR declarations, unmapped/later-layer pre-construction
admission, actual LEF/JSON source retention followed by public loader refusal,
and unchanged plain/empty/explicit legacy imports. This establishes safe codec
adoption; admitting layer declarations requires exact adjacency and matching
geometry evaluation support rather than source retention alone.

`IRTechAntennaAdmissionTests` owns rejection of every retained declaration form,
unmapped/later layers and pre-construction admission, plus actual LEF/JSON public
loader failures and unchanged plain/empty/legacy imports. These tests establish
safe codec adoption, not oxide-aware antenna evaluation. Changes to the native
antenna model or this refusal require a faithful conversion and evaluation
contract before admission is expanded.

`IRLayoutConverterTransformTests` compares actual imported/exported point mappings
for mirror combinations, quarter and arbitrary angles, single and array references.
`DocumentRoundTripTests` and command format tests execute DEF placement export
and import. Via rejection and canonical transform serialization have separate
behavioral tests. `PathExtensionRoundTripTests` additionally reads independent standard OASIS bytes, exports/reimports them and checks exact conductor bands through LayoutVerify. Geometry changes require reevaluating verification and LVS consumers.

[TypedViaPlacementIntegrationTests](../../Tests/LayoutIOTests/TypedViaPlacementIntegrationTests.swift)
imports the four actual native DEF named-only coordinates through the public byte
adapter, checks all eight orientation matrices against asymmetric native pad/cut
bands and contact topology, and rejects invalid placement before publication.
Normal and special routes retain their wire paths and produce exactly one via.

`TypedViaExportTests` owns public DEF write/read, all eight asymmetric native
footprints, source normal/special intent, native serialization policy and atomic
failed-export preservation. `LayoutViaGeometryTests` owns generic property
transform and JSON retention.

### Bound DEF component and terminal admission

`MaskDataFormatConverter(tech:standardCellLibrary:)` consumes a caller-retained
LEFDocument. The explicit `importFromData(_:format:)` boundary decodes those exact
captured DEF bytes; file import reads once and delegates. Raw mask interchange can
represent black boxes, but canonical DEF import requires all component masters and
net terminal references to bind actual source definitions before publishing.

The admitted profile is a uniquely named LEF master with positive explicit SIZE,
zero ORIGIN, and each connected pin represented by one single-layer RECT PORT.
Finite ordered coordinates must be exact on both source LEF and DEF grids; the
centered canonical pin must be representable on the native capture grid. Multi-RECT,
multilayer, polygon, via or missing port geometry and nonzero ORIGIN are typed
unsupported, with incomplete implementation markers at the rejected branches.
Directions retain actual source meanings. Admitted pin uses SIGNAL/POWER/GROUND
map to canonical roles; unsupported CLOCK/ANALOG use is rejected, not coerced.

Each admitted port produces its actual metal rectangle as a LayoutShape and a
LayoutPin with the same unique local net. Master SIZE is metadata only:
`lef.macro.widthMicrometers` and `lef.macro.heightMicrometers`, finite positive
micrometer decimal values. It is never emitted as a conductor. Component poses
normalize all eight standard orientations against the transformed declared SIZE
bounds; canonical instance names/IDs and terminalNetIDs retain source incidence.
Original decoded LEF SIZE and RECT values are admitted only when an Int32 DBU
candidate divided by the relevant units reconstructs that same Double exactly,
on both the selected LEF source grid and canonical DEF grid. Candidate search is
not rounding authority; near-grid decoded values fail. Token spelling is not
retained by the LEF reader and is not an additional numeric authority.
SIZE-normalized component translation is computed from source integer placement
and the discrete orientation offset, with Int64 intermediate arithmetic and
checked Int32 output. Micrometer translation is emitted by one final division.
World master PORT checks transform admitted original RECT corners with that same
integer pose, requiring Int32 bounds and integer centers; derived Float pin
envelopes do not supply admission coordinates. The inverse DEF projection first
verifies the canonical instance translation's strict grid identity against its
exported integer origin, then subtracts the same integer SIZE offset and checks
the source Int32 range. No floating-point offset subtraction supplies source pose.
These rules belong to private invocation-local resolver helpers; no shared state
or public geometry projector is introduced. Unrelated top PINS and the generic
coordinate codec retain their existing contracts.

Top DEF PINS require actual layer rectangles, placement, direction and net authority;
labels cannot substitute for them. Net connections must resolve declared top pins
or exact component/master pin names. Conflicting bindings fail atomically.
Wildcard component connections resolve only existing declared source ports; a
wildcard without any resolved source terminal fails. Unconnected pins do not
invent root nets. Imported top pins emit their real metal rectangle and canonical
terminal. Export emits real standard PINS from canonical rectangle/direction/net
facts, or rejects missing/unrepresentable state before the atomic write.

```mermaid
flowchart LR
  LEF[Retained selected LEF masters and PORT rectangles] --> Binding[Exact source admission]
  DEF[DEF components / PINS / NETS] --> Binding
  Binding --> Master[Canonical master metal / pins / local nets]
  Binding --> Instance[SIZE-normalized instances and terminal bindings]
  Master --> Capture[Existing native hierarchy and contact capture]
  Instance --> Capture
  Capture --> Incidence[Scoped pin geometry and positive conductor incidence]
```

Public capture pinGeometries and Pin.footprintIndices own the actual surface contact
proof. A host may choose a unique existing route terminal endpoint only when exact
net and instance:pin identity, transformed source rectangle and positive contact
incidence agree. Pin centers, nearest geometry and macro outlines are not access
node authority. Host artifact byte identity and endpoint selection are outside
LayoutIO ownership.

`DEFBoundPinTests` verifies the actual selected native source master and route
endpoints, all eight SIZE-normalized poses, top PINS, exact JSON direction,
source-derived contact incidence and rejected incomplete/ambiguous bindings.
Decimal SIZE normalization and inverse export require public converter evidence
with an independent integer eight-orientation oracle, strict original source and
canonical translation refusals, and Int32 pose/world-PORT overflow failures.
Existing pin, full-mask, route and export-atomicity tests remain affected consumers;
the full-mask external-master DEF export refusal is unchanged.
Existing route/via fixtures migrate dangling terminal references to real declared
PINS while retaining route geometry assertions.

Top PIN source metal carries `def.pin.name`, `def.pin.status`, `def.pin.special`, and
JSON `def.pin.properties` annotations. These retain source placement status and nongeometry
properties through native persistence and DEF export. Canonical net bindings own emitted
connections; source net class and routing intent remain preserved. A changed master port that
no longer matches the selected LEF cannot be exported as that external master.

The DEF geometry projection sends ROUTES and named vias through existing LayoutIR conversion.
PINS are handled once by the source resolver, rather than raw layer-zero text. DIEAREA is a
placement domain, not a conductor: exact typed source points are retained as JSON `def.dieArea`
cell metadata and restored by DEF export. No die boundary or macro SIZE is stamped as metal.
Standard imports mint document-local net IDs; preservation compares resolved declared net names
and instance:pin incidence, not UUID identity across independently imported documents.

Top PINS transforms apply the eight standard discrete matrices to source DBU rectangle corners
before placement addition. Integer overflow and centered-grid admission precede native values;
no floating cancellation or widened epsilon changes an admitted source port.

### Retained full-mask DEF masters

The optional `standardCellLibraryMask: IRLibrary` source selects the
[DEFMasterComposition](DEFMasterComposition/DESIGN.md) contract. That component owns exact
source-view closure and full-body admission; the existing resolver owns pose and terminal binding.

### Source-bound DEF terminals in standard mask output

Canonical DEF terminals retain actual source metal with `def.pin.name` and a
LayoutPin whose name, layer, rectangle and declared net agree. Standard mask
export owns preservation of this admitted source-bound terminal contract. It
reuses that BOUNDARY and emits one name TEXT at its exact center; existing standard
PROPERTY records pair them by `def.pin.id` and retain `def.pin.netName`,
`def.pin.role` and optional `def.pin.direction`. GDS has no intrinsic PORT record:
these are explicit source-binding annotations on standard geometry and text,
not new conductor geometry or a separate artifact format.

Import restores a canonical LayoutPin only from exactly one paired BOUNDARY and
TEXT in the same cell. The complete rectangular perimeter, center, physical and
semantic layer, identity, name, role, direction and net must agree. Missing,
duplicate or conflicting pairs, transformed TEXT, off-grid or unsupported metal,
ambiguous names and label collisions fail before publication or atomic output.
The paired TEXT is consumed as a terminal declaration, not duplicated as a label.
A pin name may differ from its declared net name; neither is inferred from the
other. Original DEF source annotations remain on the reused metal. Document-local
net IDs are reminted; source terminal UUID and resolved net name are preserved.

Ordinary mask TEXT keeps the existing label contract. Generic native editor pins
without `def.pin.name` source metal retain the existing exchange contract; LEF
master pins and retained child labels are not converted into extra root ports.
DEF export continues to emit its native PINS contract. The upper host owns
composition with full mask masters and actual TOP LVS evidence.

```mermaid
flowchart LR
  Source[DEF PINS rectangle and bound terminal] --> Mask[One BOUNDARY and paired TEXT / PROPERTY]
  Mask --> Admission[Exact geometry / layer / net / identity admission]
  Admission --> Canonical[Canonical source-bound terminal]
  Canonical --> Capture[Root conductor and terminal capture]
```

`SourceBoundPortRoundTripTests` owns the public DEF-to-GDS byte round trip,
actual four-port conductor capture, orientation/unit preservation and atomic
rejection of malformed source binding and tampered standard records.

### Exact interchange preservation
[LayoutCore](../LayoutCore/DESIGN.md) owns raw-property, text-pose, library metadata
and coordinate-policy state. Checked import populates it; inverse conversion
preserves the scope, order, attributes and affine action. Standard codec refusal
(e.g. posed OASIS TEXT or GDS cell/library properties) propagates before atomic
output publication. AREF delta subtraction uses Int64 before division. Standard
via-boundary properties survive projection and export; unsupported local via poses
continue to fail explicitly. Library metadata from a retained mask is merged only
when the composed DEF library has no conflicting value.

RECT-only DEF master admission also rejects nonempty LEF PORT paths, including
RECT+PATH ports; the new codec field cannot be silently omitted. Full-mask source
labels now use the represented canonical text pose rather than rejecting it.
`InterchangePreservationTests` and `LayoutFlattenGeometryTests` own semantic
regressions; existing roundtrip, source-pin, full-mask and command suites remain
compatibility evidence.

The existing GDS EXCHANGE projection retains drawn geometry, hierarchy, text
pose, element properties and explicitly source-bound port annotations. Native
editor-only cell dictionaries (including FIXED_BBOX and derived LEF SIZE/DEF
bookkeeping), generic pins, net assignments and constraints are outside that
projection. LayoutIO applies this declared format boundary before the generic
GDS codec; it never depends on a codec silently discarding forwarded properties.
Native JSON preserves every canonical field. OASIS preserves both represented
cell dictionaries and raw standard source records.

Raw CELL sourceProperties are a separate authority from the editable dictionary:
GDS projection retains every remaining raw source record, including edits, and
therefore propagates the codec's typed refusal for that unrepresentable scope.
Library metadata likewise remains a source fact and is never excluded. Imported
DEF top-cell bookkeeping has canonical dictionary ownership; it is not a raw
mask CELL property record. Retained full-mask master CELL records keep their raw
provenance. The same GDS projection implementation serves GDSFormatConverter and
MaskDataFormatConverter, with no new projection mode or embedding scheme.

Recognized source-bound terminal TEXT is represented by LayoutPin source records,
not a duplicate free label. Export reconciles those records with the checked
terminal facts, preserving all remaining records and their order/attributes.

### Source-bound port integer authority
Standard port export admits source rectangle origin and span independently by
exact integer-DBU reconstruction. Its endpoints and center are computed with
Int64 arithmetic and checked Int32 bounds; center +/- half-size floating
recomputation is not source authority. Pin position and size must equal the
source integer center and spans divided once by DBU. Polygon source points must
likewise reconstruct their original DBU values exactly. Imported paired TEXT
compares to the integer center directly and restores that same center/span.

This preserves valid negative/near-zero/large-center source geometry without
widening epsilon, translating fixtures or changing caller-chosen units. Actual
off-grid operands, pin/metal disagreement and range/center failures remain typed
refusals before output publication. `SourcePortGridPreservationTests` owns actual
DEF -> GDS bytes -> reimport evidence and atomic invalid-edit refusals. Generic
coordinate quantization and existing GDS/raw-property projections are unchanged.
