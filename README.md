# opraying/fabric

Zero-FFI cross-platform native UI scheduling (`FabricCoordinator[D]` + `ToolkitDriver`) and dual-mode Tailwind v4 styling engine (`FabricStyle`) for MoonBit (`supported_targets = "native+js"`), shared by `holt` and `opraying/ui-native`.

## Architecture

`opraying/fabric` exposes two pure-MoonBit packages with a single primary host contract:

- **`opraying/fabric/FabricStyle`** — Deterministic 7-stage Tailwind v4 cascade (`StyleEngine`), dual-mode native appearance (`ChromeMode::Styled` vs `ChromeMode::System`), tri-state `PropOverride::{Unchanged, Override, Unset}`, first-class safe-area insets (`InheritedContext::with_safe_area`, additive `*-safe` / `*-safe-0` padding, `TW_DEP_SAFE_AREA` incremental restyle pruning), reset-safe `VisualPatch`, lossless Taffy lowering, `TransitionTracker`, and HIG/Material/GTK/Fluent system control metrics.
- **`opraying/fabric/Fabric`** — Minimal 14-method `ToolkitDriver` trait (+ 4 defaulted helpers), unified platform-neutral `FabricCoordinator[D]` orchestrating 5 parity controllers (`ScrollAndVirtualList`, `NavAndOverlayController`, `KeymapDispatcher`, `ElementDeliveryRouter`, `AxTreeSynchronizer`), reset-safe `visual_patch_to_view_props` + `ViewPropsPatch::diff_from`, `HoverTracker`, pure-MoonBit typography estimation/prewarm queues, and `LayoutTreeAuditReport`.

## Scripts

`./scripts/ci.sh` is the full gate (`moon fmt --check`, `moon check --deny-warn`, debug + release `moon test` on `native` and `js`, `pack-sdk.sh --check`, and `test-sdk-consumer.sh`). Commands and invariants are in [`AGENTS.md`](AGENTS.md).

## Example

A host implements `ToolkitDriver`, resolves styles (including safe-area insets) with `FabricStyle::StyleEngine`, bridges reset-safe patches via `visual_patch_to_view_props`, and drives mounting/layout/frames through `FabricCoordinator[D]`:

```moonbit
struct DemoDriver {
  mut created : Int32
  mut patched : Int32
  mut framed : Int32
}

impl @Fabric.ToolkitDriver for DemoDriver with fn platform_kind(_self) {
  @Fabric.PlatformKind::IOS
}

impl @Fabric.ToolkitDriver for DemoDriver with fn create_node(self, _id, _kind) {
  self.created += 1
}

impl @Fabric.ToolkitDriver for DemoDriver with fn mount_node(_self, _p, _c, _b) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn unmount_node(_self, _id, _d) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn patch_node_props(self, _id, _p) {
  self.patched += 1
}

impl @Fabric.ToolkitDriver for DemoDriver with fn apply_layout_and_transform(
  self,
  _id,
  _frame,
  _transform,
  _opacity,
) {
  self.framed += 1
}

impl @Fabric.ToolkitDriver for DemoDriver with fn measure_text(_self, _t, _fs, _fw, _mw) {
  (64.0, 20.0)
}

impl @Fabric.ToolkitDriver for DemoDriver with fn viewport_metrics(_self) {
  (390.0, 844.0, 3.0)
}

impl @Fabric.ToolkitDriver for DemoDriver with fn set_scroll_state(
  _self,
  _id,
  _ox,
  _oy,
  _z,
  _cw,
  _ch,
  _ia,
  _iv,
) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn apply_nav_layer(_self, _op) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn present_overlay(_self, _op) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn configure_input_and_focus(
  _self,
  _focus_id,
  _scope,
  _keymap_count,
) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn sync_ax_node(_self, _id, _patch) {
  ()
}

impl @Fabric.ToolkitDriver for DemoDriver with fn request_display_frame(
  _self,
  _active,
  _now_ms,
) {
  ()
}

fn main {
  let engine = @FabricStyle.StyleEngine::new()
  let portrait = @FabricStyle.InheritedContext::default().with_safe_area(
    59.0, 0.0, 34.0, 0.0,
  )
  let header_style = engine.resolve(
    class_str="px-4 py-2 pt-safe bg-blue-600 text-white rounded-lg",
    inherited=portrait,
  )
  let (vpatch, _) = @FabricStyle.diff_visuals(None, header_style.visuals)
  let (props, _) = @Fabric.visual_patch_to_view_props(
    None,
    header_style.visuals,
    vpatch,
  )

  let driver : DemoDriver = { created: 0, patched: 0, framed: 0 }
  let coord = @Fabric.FabricCoordinator::new(driver)
  coord.create_node(2, @Fabric.ViewKind::View)
  coord.insert_node(1, 2)
  coord.patch_props(2, props)
  coord.set_layout_frame(
    2,
    @Fabric.Rect::new(
      x=0.0,
      y=0.0,
      w=390.0,
      h=header_style.layout.padding.top + 32.0,
    ),
  )
  let summary = coord.step_display_frame(16.0)
  println(
    "created=" +
    driver.created.to_string() +
    " patched=" +
    driver.patched.to_string() +
    " framed=" +
    driver.framed.to_string() +
    " pad_top=" +
    header_style.layout.padding.top.to_string() +
    " wants_next=" +
    summary.wants_next_frame.to_string(),
  )
}
```

When safe-area insets change (for example, keyboard presentation or device rotation), call `engine.should_restyle_context(class_str, prev_ctx, next_ctx)` to skip all subtrees without `TW_DEP_SAFE_AREA` in O(1), and use `ViewPropsPatch::diff_from` to suppress unchanged fields before dispatching to `ToolkitDriver`.

## Deprecation & `0.5.0` Cleanup

The legacy standalone shadow tree `FabricTree[Handle]` and its companion types (`FabricBackend`, `MockFabricBackend`, `MountOp`, `PrimitiveKind`, `FabricNodeSpec`, `FabricProp`, `FabricEvent` in `Fabric/{tree,tree_state,commit,mock_backend,reconciler_bridge,types}.mbt`) have zero production callers and are marked `#deprecated("use FabricCoordinator + ToolkitDriver")` in `0.4.x` for non-breaking semver transition. They are scheduled for removal in `0.5.0`, which will also drop the `opraying/reconciler` and `opraying/reactive` dependencies from `opraying/fabric`.

## License

Apache-2.0. Copyright the opraying contributors.
