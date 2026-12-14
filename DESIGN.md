# semiconductor-layout design

## Purpose

This package is the physical-design library beneath a schematic/layout
application or a headless design agent. It models physical state and executes
layout algorithms. It does not own project manifests, run scheduling, approval
policy, or the cross-engine workflow.

## Layer responsibilities

| Layer | Owns | Does not own |
|---|---|---|
| `LayoutCore` | Canonical layout document and geometry | Artifact persistence and process execution |
| `LayoutTech` | Process layers, vias, rules, and rule-program metadata | Foundry rule interpretation outside its schema |
| `LayoutVerify` | DRC/connectivity/extraction calculations and typed findings | UI presentation or release policy |
| `LayoutIO` | Serialization and standard-format conversion | Canonical project directory layout |
| `LayoutLVSExtraction` | Layout extraction deck/IR preparation and audit | Netlist comparison policy owned by verification consumers |
| [LayoutAutoGen](Sources/LayoutAutoGen/DESIGN.md) | Placement/routing/generation algorithms | Tool trust or human approval |
| [LayoutEditor](Sources/LayoutEditor/DESIGN.md) | Interactive command application and live feedback | Persistence workflow |
| [LayoutCommands](Sources/LayoutCommands/DESIGN.md) | Replayable commands plus Foundation-native artifact references and evidence manifests | Long-running orchestration |

Production extraction rules cross the package boundary as versioned
`LayoutExtractionProcessProfile` artifacts. Consumers supply the profile and its
source deck together; `LayoutExtractionProcessProfileLoading` verifies schema,
semantic completeness, identity, and digest integrity. Process-specific Swift
factories are outside this package's responsibility.

`LayoutLVSExtraction` exposes source facts, not production eligibility.
`LayoutExtractionDeckUseScope` distinguishes fixture-only data from
process-provided data. `LayoutExtractionDeckAuditor` evaluates required device
families and returns `LayoutExtractionDeckSemanticReadiness`; `isReady` means the
requested extraction semantics are representable. Neither use scope nor
semantic readiness is a qualification decision. `ToolQualification` combines
these observations with independent tool, process, and policy evidence.
`LayoutExtractionProcessProfile.deckUseScope` is propagated into
`LayoutExtractionIR` so an independent consumer can evaluate the source scope
without this package making the decision itself.

## Shared foundation contract

`CircuiteFoundation` is a dependency floor, not an adapter layer:

1. `DatabaseUnitScale` is the validated cross-package unit boundary.
2. `Engine` is available to domain engines that expose request/output
   execution; this package does not wrap every service in a universal envelope.
3. Artifact and diagnostic types are used at package boundaries when an
   artifact or finding crosses into an orchestration package.
4. Layout-specific types remain strongly typed and are not replaced by generic
   Foundation values.

`LayoutCommands` depends on `CircuiteFoundation` directly. Its public result
types carry `ArtifactReference` values instead of parallel path, digest, and
byte-count fields. The CLI persists `EvidenceManifest` with
`ExecutionProvenance`; `ArtifactReferencing` is the protocol boundary and
`LocalArtifactReferencer` is the default implementation. No layout-specific
artifact facade or compatibility schema exists. `LayoutCommandRunning` is the
execution boundary; `LayoutCommandRunner` conforms directly.

```mermaid
flowchart TD
  Input["GDSII/OASIS/LEF/DEF/JSON"] --> IO["LayoutIO"]
  IO --> State["LayoutDocument\ncanonical state"]
  State --> Verify["LayoutVerify"]
  State --> Auto["LayoutAutoGen"]
  Verify --> Findings["layout findings\nowned by this package"]
  Findings --> Higher["Xcircuite / flow orchestration"]
  Foundation["CircuiteFoundation\nunits + evidence vocabulary"] --> IO
  Foundation --> Commands["LayoutCommands\nArtifactReference + EvidenceManifest"]
  State --> Commands
  Foundation --> Higher
```

LayoutIO DEF export propagates the standard converter's representability failure
through its existing `LayoutIOError.conversionFailed` boundary before writing any
output bytes. Arbitrary angles and non-unit magnification cannot be silently
mapped to a legal DEF orientation; supported quarter-turn/mirror transforms use
the common standard mapping.

## Determinism and signoff boundary

Imported identities are derived from stable source identity and element order.
Verification traverses reachable hierarchy with cycle/missing-reference checks.
`LayoutDRCService` distinguishes development geometry from exact-only
verification; exact-only mode must fail closed when its kernel cannot represent
the source geometry.

## Extension point for implementation agents

Agents extending this package should add domain types in the owning target,
preserve `LayoutDocument` as the canonical state, expose typed errors and
structured diagnostics, and add a focused Swift Testing suite. A new engine
should depend on `CircuiteFoundation` directly when it implements the shared
`Engine` protocol; it should not add a package-level adapter or project model.

## Hierarchical via geometry composition

The canonical placement contract is owned by [LayoutCore](Sources/LayoutCore/DESIGN.md)
and [ViaGeometry](Sources/LayoutCore/ViaGeometry/DESIGN.md). The standard affine boundary is owned by [LayoutIO](Sources/LayoutIO/DESIGN.md).
The shared footprint
and contact contract is owned by [LayoutVerify](Sources/LayoutVerify/DESIGN.md).
Command/editor materialization, antenna checks and deck-driven LVS consume those
value operations; local geometry semantics must not be inferred from the anchor.

| Consumer | Required composition | Behavioral test owner |
|---|---|---|
| DRC and batch/live connectivity | Use transformed world footprints and exact-mode admission | `LayoutAutoGenTests/HierarchicalViaGeometryTests` |
| CLI flatten | Persist via geometry and pin extents with fresh IDs | `LayoutCommandsTests/LayoutHierarchyCommandTests` |
| Editor flatten | Same value operations, fresh IDs | `LayoutEditorTests/LayoutFlattenGeometryTests` |
| LVS extraction | Transformed explicit cuts, blocking unrepresentable geometry | `LayoutLVSExtractionTests/LayoutGeometryExtractorTests` |
| Canonical persistence | Complete pose round trip and trust-boundary validation | `LayoutCoreTests/LayoutViaGeometryTests` |
| Standard export | Reject unrepresented local poses before producing output | `LayoutIOTests/IRLayoutConverterViaTests` |

The marked LayoutIO standard via bridge still needs complete layer/pose round
trips before its unsupported-pose rejection can be removed. Native exact
extraction must consume the later bounded snapshot contract before claiming RC
completion. Native macOS evidence does not qualify WASM or Embedded execution.

The bounded source/world hierarchy contract is owned by
[HierarchyCapture](Sources/LayoutVerify/HierarchyCapture/DESIGN.md). It is the
shared traversal for DRC, batch/live connectivity, routing and device extraction;
native contact topology and electrical qualification remain separate contracts.

Native occurrence-exact contact facts are owned by
[ConductorCapture](Sources/LayoutVerify/ConductorCapture/DESIGN.md). Legacy
aggregate-via identities require migration before their electrical results can
inherit this topology guarantee.

Source-bound DEF root terminal preservation in standard mask output is owned by
[LayoutIO](Sources/LayoutIO/DESIGN.md). The caller supplies actual pin metal and
canonical net incidence; the adapter guarantees exact paired geometry/text
admission. Host composition and actual TOP LVS proof remain upper-layer owners.

## Historical dependency revision compatibility

Mask `83c926044838fe12f579bc9d2526a8e55899fa60` adds a separate explicit-source
DEF intake profile. LayoutIO continues to consume the ordinary DEF reader through
`MaskDataFormatConverter`; it does not grant routed PEX source admission from that
document. The lower [DEF contract](../../Foundation/swift-mask-data/Sources/DEF/DESIGN.md) owns
units provenance and strict net-clause rejection. Native LayoutIO DEF import,
export and typed refusal regression verifies compatibility with this exact pin;
no geometry, extraction law or qualification policy changes here.

Foundation `c952ac5ebe3c21bf0cbd6d6ac239130efd732b3a` preserves the consumed
Core, Foundation conversion and Crypto source trees; its platform-link addition
applies only to Linux. LayoutCommands consumes FileSystem through
LocalArtifactReferencer, whose macOS path retains the prior contract.
Mask `272a877aeb43cc9688e0fc6ebfda3c20b0a63353` preserves production and test
sources from `c00511a`. This package's production and test sources remain unchanged
from `f66c9b0`. Native adoption exercises standard DEF source-port conversion,
GDS byte reimport and typed source-grid refusal before atomic publication through
existing APIs and the actual CLI. Original geometry and independent-oracle proof
retains its original scope. Exact dependency graph, source hashes and execution
results belong to the
[compatibility evidence](../../.verification/runs/s3-stageIII-20261013-2e1f3af7/s3m-layout/completion.json).
This adoption establishes macOS CPU compatibility, not Metal, process or release
qualification.

## Source Distribution Boundary

The root MIT license applies to this package's owned source and documentation,
with explicit owner authorization. Third-party source, dependency licenses,
external tools, model/PDK inputs and their original notices retain their own
terms; this grant does not relicense those materials. Existing source and
resource bytes and any third-party headers remain intact.

This isolated source selection does not establish dependency availability,
execution qualification or process/signoff readiness. Dependency revision
alignment and the consuming public-graph verification are separate gates.

## Public Prerequisite Dependency Floor

The root manifest selects the following public exact source revisions. This
adoption retains every production/test/resource byte from selected source
`dff91543bde691909418d87a784ca2412323048b`; only the manifest, generated lock,
distribution documentation and authorized owned-code license may differ.

| Dependency | Exact source revision |
|---|---|
| CircuiteFoundation | Stable `26.1021.1` / `7b5ab9cfcd89eccd04e98fb8355bd8ed4d5596c3` |
| swift-mask-data | `4d6f160e405707220589ea0fcbf71c959204b610` |
| SignoffToolSupport | `e15ea6cd60ca1957297aafbba839e51a478d735e` |

A fresh canonical HTTPS SwiftPM resolution must retain only source-control
checkouts at the selected revisions, with no mirrors, edited or path overrides.
The resolved lock owns the actual transitive Crypto/ASN1 selection.

The original native prerequisite gate built LayoutCore, LayoutTech, LayoutVerify
and LayoutIO through their original test products on its recorded dependency graph. Focused geometry, signed
path, pin direction, units, via placement/contact capture, standard-byte
roundtrip and typed-refusal tests establish the consumed contracts. Their
original assertions and fixture bytes are unchanged. This finite CPU scope
does not establish Metal/editor execution, all format/backend behavior,
foundry qualification or whole-package production readiness. The existing
historical dependency notes retain their original revision/evidence bindings.

## Retained Technology Source Admission

The public mask dependency `4d6f160e405707220589ea0fcbf71c959204b610`
retains the required `83c9260` source-admission contracts. LayoutIO retains
oxide-scoped antenna statements and ordered qualified cut-layer enclosures
through the source IR loader. Its existing model conversion refuses these
facts with `unsupportedTechnologyAntenna` or `unsupportedTechnologyEnclosure`
before constructing an unsupported physical-rule model. Source retention does
not grant physical-rule application, and no declaration is erased to admit it.
The mask legacy enclosure view and JSON migration remain owned by its
[Technology Enclosure design](https://github.com/1amageek/swift-mask-data/blob/4d6f160e405707220589ea0fcbf71c959204b610/Sources/TechIR/TechnologyEnclosure/DESIGN.md).

The finite native consumer profile includes the original antenna/enclosure
source-loader and typed-refusal tests alongside geometry/path/pin/units/via
controls. It changes no production implementation, guard, assertion or fixture.

## Historical Stable Dependency Alignment (26.1021.0)

This dependency-only successor starts at public
`8c66b7bd6b44cab884b75ded9788a4ec548a1919`. All production, test, resource,
product and license bytes and modes remained unchanged. That historical floor is
recorded by public `11f1b45af482fc391adf7f3d3e81b58c8d3d8c3f` and its lock;
SignoffToolSupport retained its original exact revision.
The tracked lock must come from a fresh canonical HTTPS resolution of that floor.

The changed consumer seam is the existing LayoutIO antenna/enclosure source
admission through LEF and JSON. Qualification uses `LayoutIOTests`, filtered to
`IRTechAntennaAdmissionTests|IRTechEnclosureAdmissionTests`, with the original
fixtures and assertions. Original wider native results retain their own source
and dependency bindings; they are not new-graph executions. No Metal/editor,
physical-rule application or whole-package qualification follows from this step.


## Foundation 26.1021.1 Metadata Successor

This source-identical successor starts at public
`11f1b45af482fc391adf7f3d3e81b58c8d3d8c3f`. The current dependency table above
selects the published Foundation 26.1021.1 and matching public mask metadata
successor. No dependency edge, product, production/test/resource/license byte,
file mode, schema, numerical law, typed admission or default is changed.

A new isolated canonical HTTPS resolve must produce the tracked lock and five
clean source-control dependencies without path, edited or mirror overrides. The
closed lower-package contracts supply the consumed interfaces; source-preserving
metadata and resolution establish this dependency selection and availability,
not new compiled or runtime behavior. The previous eight-declaration,
17-case source-admission result retains its original Foundation 26.1021.0 graph.
The final Physical consumer owns actual behavior on the composed new graph.
No old runtime result is relabelled as execution on this successor graph.
