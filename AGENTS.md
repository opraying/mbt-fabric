# `mbt-fabric` (`opraying/fabric`)

Zero-FFI cross-platform retained UI scheduler and dual-mode styling engine (`native + js`).

## Layout

- `FabricStyle/` — Dual-mode chrome model (`Styled` vs `System`), Tailwind v4 cascade/cache, lossless Taffy lowering, reset-safe visual diffing, and `TransitionTracker`.
- `Fabric/` — Retained `FabricTree`, 5-stage frame commit emitting `MountOp`, in-place view flattening, `@Reconciler.ReconcilerHost` bridge, and `MockFabricBackend`.
- `scripts/` — `ci.sh`, `pack-sdk.sh`, `test-sdk-consumer.sh`.

## Invariants

- Zero FFI (`extern "C"` / `extern "js"` forbidden); both `native` and `js` targets must pass `--deny-warn`.
- All public signatures accept `ArrayView[T]` / `StringView` instead of outermost `Array[T]`.
- Keep every `.mbt` file `<= 600` lines and document every `pub` declaration with `///`.
- Gate: `./scripts/ci.sh`.
