# semiconductor-layout

`semiconductor-layout` owns physical-design state and algorithms. It provides
the layout IR used by an editor, DRC/LVS preparation, automatic placement and
routing, and format conversion. It is independently usable and does not own a
project lifecycle or an Agent orchestration layer.

## Xcircuite integration

[`Xcircuite`](https://github.com/1amageek/Xcircuite) is the umbrella runtime
that connects this package to project lifecycle, layout stage execution,
DRC/LVS/PEX hand-off, and Agent/Human review. `semiconductor-layout` remains
independently usable and owns canonical layout state, physical-design
algorithms, and layout-level diagnostics.

## Boundary with CircuiteFoundation

```mermaid
flowchart LR
  Foundation["CircuiteFoundation\nshared vocabulary"] --> Core["LayoutCore\nphysical design state"]
  Core --> IO["LayoutIO\nstandard mask formats"]
  Core --> Verify["LayoutVerify\nDRC/connectivity"]
  Core --> Auto["LayoutAutoGen\nplacement/routing"]
  Core --> Editor["LayoutEditor\ninteractive editing"]
  Foundation --> Commands["LayoutCommands\nFoundation-native evidence"]
  Core --> Commands
```

`LayoutCore.LayoutUnits` owns a validated
`CircuiteFoundation.DatabaseUnitScale`. Construction and decoding reject
non-finite or non-positive scales, so every layout and technology boundary can
convert coordinates without carrying an invalid unit state.

`CircuiteFoundation` supplies shared artifact, evidence, diagnostic, and
engine vocabulary. Layout geometry, technology rules, DRC violations, and
repair algorithms remain owned here.

`LayoutCommands` emits `ArtifactReference` values and persists
`EvidenceManifest` directly. Artifact locations, roles, kinds, formats,
SHA-256 digests, and byte counts have a single source of truth in
`CircuiteFoundation`; command result JSON does not duplicate those fields.
Artifact creation is injected through `ArtifactReferencing` and defaults to
`LocalArtifactReferencer`. Every command-produced output reference carries the
same exact `ProducerIdentity` as the manifest execution provenance, allowing a
composing runtime to normalize locations without reconstructing or losing
producer lineage.

## Products

| Product | Responsibility |
|---|---|
| `LayoutCore` | Cells, instances, shapes, vias, nets, constraints, transforms, and database units |
| `LayoutTech` | Layer and process-rule database plus rule-program metadata |
| `LayoutVerify` | DRC, connectivity extraction, device extraction, netlist comparison, and verified repair deltas |
| `LayoutIO` | Layout document serialization and GDSII/OASIS/CIF/DXF/LEF/DEF conversion |
| `LayoutLVSExtraction` | Layout-to-netlist extraction deck preparation and audit contracts |
| `LayoutEditor` | Interactive editing, incremental DRC, connectivity, and design-intent commands |
| `LayoutAutoGen` | Cell generation, placement, routing, and DRC-driven repair loops |
| `LayoutCommands` | Replayable headless edit and conversion commands for agents and CI |
| `LayoutIntegration` | Host application and external signoff integration |
| `layout-command` | CLI for canonical layout edits, conversion, inspection, and connectivity diagnosis |

`LayoutLVSExtraction` treats process knowledge as data. A PDK supplies a
versioned `LayoutExtractionProcessProfile` JSON artifact and the corresponding
source deck. `LayoutExtractionProcessProfileLoader` validates profile structure,
identity, and the deck SHA-256 digest before exposing extraction rules. The
library contains no process-specific production profile factory.

Extraction deck audit reports two independent facts. `LayoutExtractionDeckUseScope`
records whether a deck is a packaged fixture or was supplied by a process source.
`LayoutExtractionDeckSemanticReadiness` records whether required device families
are present and semantically supported. Fixture scope does not make a deck
semantically incomplete, and process-provided scope does not make it production
eligible. Tool trust, process qualification, and release policy remain owned by
`ToolQualification` and the flow layer.

`LayoutExtractionProcessProfile` and `LayoutExtractionIR` carry `deckUseScope`
forward as provenance. They do not carry a production-eligibility flag.

```mermaid
flowchart LR
  Deck["LayoutExtractionDeck"] --> Scope["useScope\nfixtureOnly / processProvided"]
  Deck --> Audit["LayoutExtractionDeckAudit"]
  Audit --> Ready["semanticReadiness / isReady"]
  Scope --> Policy["ToolQualification + flow policy"]
  Ready --> Policy
```

The `LayoutEditor` NAND Flash preview loads its GDSII artifact and technology
sidecar from packaged resources through `LayoutPreviewResourceLoader`.
Missing or invalid resources produce `LayoutPreviewResourceError`; the preview
surfaces that error instead of searching developer-specific paths or silently
substituting unrelated geometry.

## Invariants

- Canonical layout state is `LayoutDocument`; UI state is not a source of
  truth.
- Imported cell, shape, and instance identities are deterministic for the same
  source library and element order.
- Hierarchy cycles and missing child cells are blocking verification diagnostics.
- Interactive DRC may use development geometry, while exact-only verification
  rejects unsupported path and non-rectilinear geometry with typed diagnostics.
- Extension rules retain their coverage contract: `required` reports missing
  extending geometry, while `when-present` checks extension only where the two
  layer geometries intersect. This distinction lets importers preserve source
  `overhang` and conditional `extend` semantics without changing the DRC
  kernel's ownership boundary.
- Seeded placement and routing operate on canonical ordering for reproducible
  results.
- Standard mask formats and structured JSON artifacts are the interchange
  boundary; project and run orchestration belongs to higher-level packages.
- Every `layout-command` evidence manifest uses Foundation schema v2,
  execution provenance, and Foundation artifact references.

## Build and test

```bash
xcodebuild \
  -scheme SemiconductorLayout-Package \
  -destination 'platform=macOS' \
  -test-timeouts-enabled YES \
  -maximum-test-execution-time-allowance 30 \
  test
```

For a bounded verification run, invoke the eight test targets separately with
`-only-testing:<target>` and a 120-second process deadline per invocation:
`LayoutIOTests`, `LayoutLVSExtractionTests`, `LayoutCoreTests`,
`LayoutIntegrationTests`, `LayoutAutoGenTests`, `LayoutEditorTests`,
`LayoutEngineTests`, and `LayoutCommandsTests`. `LayoutEditorFocused` is the
shared scheme for the small editor API/resource shard. This keeps compilation and runner shutdown attributable
to a single target while preserving the package-wide test surface.

The package requires Swift 6.3 or later and macOS 26 or later. The current
prerequisite candidate uses stable CircuiteFoundation `26.1021.1`, swift-mask-data
and SignoffToolSupport source floor documented in
[DESIGN.md](DESIGN.md#public-prerequisite-dependency-floor), resolved through
canonical HTTPS SwiftPM URLs without local overrides. Native qualification uses
the fixed Swift 6.4.0 release compiler and original focused Core/Tech/Verify/IO
contracts; it does not establish Metal/editor or whole-package qualification.

See `DESIGN.md`, `REQUIREMENTS.md`, and `GOAL_STATUS.md` for the implementation
contract and the hand-off boundary for domain-specific agents.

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


### Source-identical dependency metadata successor

The Foundation 26.1021.1 / matching mask successor changes dependency metadata
and its generated lock only; implementation, tests, resources and licenses retain
public `11f1b45af482fc391adf7f3d3e81b58c8d3d8c3f` bytes and modes. Canonical
resolution verifies the selected public graph. Earlier native test results retain
their original graph; the final Physical consumer owns execution on the new graph.
See the [owning dependency contract](DESIGN.md#foundation-2610211-metadata-successor).
