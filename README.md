# semiconductor-layout

semiconductor-layout owns canonical physical layout state, editing, generation,
layout-level verification, and standard-format adaptation.

## Responsibility

| semiconductor-layout owns | semiconductor-layout does not own |
|---|---|
| Layout cells, instances, nets, shapes, vias, constraints, and technology semantics | Project/workspace lifecycle or DesignDatabase persistence |
| Editing, deterministic generation, placement/routing helpers, and layout commands | Cross-engine flow scheduling or human approval |
| Layout-level DRC, connectivity, and LVS extraction semantics | Foundry signoff qualification or release authorization |
| Format adaptation through `swift-mask-data` | PDK discovery or external tool trust |

Artifact content identity and availability remain separate. Layout values do not embed
workspace paths, providers, or credentials.

## Public products

| Product group | Role |
|---|---|
| `LayoutCore`, `LayoutTech` | Canonical state and technology contracts |
| `LayoutVerify`, `LayoutLVSExtraction` | Layout-level checks and extraction |
| `LayoutIO`, `LayoutIntegration` | Standard-format and engine bridges |
| `LayoutEditor`, `LayoutAutoGen`, `LayoutEngine` | Editing and generation |
| `LayoutCommands`, `layout-command` | Reusable commands and CLI |

## Start here

```bash
swift build
swift run layout-command --help
```

## Documentation

- [Detailed layout reference](docs/reference.md)
- [Design](DESIGN.md)
- [Requirements](REQUIREMENTS.md)
- [Current work](REMAINING_TASKS.md)
- [Design notes](docs/design/README.md)
