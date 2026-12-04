# opraying/fabric

Zero-FFI cross-platform native UI scheduling ("Fabric") and dual-mode styling engine for MoonBit (`supported_targets = "native+js"`), shared by `opraying/ui-native` and `holt`.

## Scripts

`./scripts/ci.sh` is the full gate. Commands and invariants are in `AGENTS.md`.

## Design

A `FabricTree` is a retained shadow tree. `commit` runs a five-stage frame and emits one ordered mount batch. `FabricStyle` applies a Tailwind v4 cascade in two chrome modes: custom-styled widgets, or the host's system controls. The tree can act as a `@Reconciler.ReconcilerHost`.

## Example

Tests build a tree against `MockFabricBackend`, set text and classes, and commit a frame:

```moonbit
let mock = @Fabric.MockFabricBackend::new()
let tree = @Fabric.FabricTree::new(
  mock.to_backend(),
  viewport_w=400.0,
  viewport_h=300.0,
)
let root = tree.root_id()
let leaf = tree.create_node(@Fabric.PrimitiveKind::Text)
tree.set_text(leaf, "Hello")
tree.insert_before(root, leaf, None)
ignore(tree.commit())
```

A real host supplies node handles. `opraying/ui-native` is one such host.

## License

Apache-2.0. Copyright the opraying contributors.
