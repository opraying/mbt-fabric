# `opraying/fabric` (`mbt-fabric`)

Zero-FFI cross-platform native UI scheduling ("Fabric") and dual-mode styling engine for MoonBit (`supported_targets = "native+js"`), shared by `opraying/ui-native` and `holt`.

## Packages

- **`opraying/fabric/FabricStyle`**: Dual-mode native control styling (`ChromeMode::Styled` for custom-controlled multi-theme native widgets vs `ChromeMode::System` for OS system-chrome controls with intrinsic measurement, `ControlSize`, bezel & accent tint projection), Tailwind v4 cascade & deps-masked cache (`StyleEngine`), lossless `@Taffy.LayoutStyle` lowering, explicit reset-safe `VisualPatch` diffing, `window-inactive:` variant handling, and `TransitionTracker` (easing & harmonic spring interpolation).
- **`opraying/fabric/Fabric`**: Retained `FabricTree[Handle]` shadow tree, interaction & focus state machine (`HOVERED`, `PRESSED`, `FOCUSED`, logical `FOCUS_WITHIN`, `FOCUS_VISIBLE`, `window_active`, sibling positions), in-place view flattening (`is_elidable`), 5-stage deterministic `commit()` emitting a single ordered `MountBatch` (`Array[MountOp[Handle]]`), and a turnkey `@Reconciler.ReconcilerHost` adapter.

## Verification

```bash
./scripts/ci.sh
```

## License

Apache-2.0
