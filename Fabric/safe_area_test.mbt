///|
#warnings("-deprecated")
test "FabricTree::set_safe_area incrementally restyles only *-safe nodes without full tree remount" {
  let mock = @Fabric.MockFabricBackend::new()
  let tree = @Fabric.FabricTree::new(
    mock.to_backend(),
    viewport_w=390.0,
    viewport_h=844.0,
  )
  let root = tree.root_id()
  tree.set_class(root, "flex flex-col")

  // Safe header with pt-safe + py-2
  let header = tree.create_node(@Fabric.PrimitiveKind::View)
  tree.set_class(header, "px-4 py-2 pt-safe bg-slate-100")
  let title = tree.create_node(@Fabric.PrimitiveKind::Text)
  tree.set_text(title, "Title")
  tree.insert_before(header, title, None)

  // Unrelated static body card (no *-safe)
  let body = tree.create_node(@Fabric.PrimitiveKind::View)
  tree.set_class(body, "p-4 bg-white")
  let label = tree.create_node(@Fabric.PrimitiveKind::Text)
  tree.set_text(label, "Content")
  tree.insert_before(body, label, None)

  // Safe bottom bar with pb-safe + py-2
  let footer = tree.create_node(@Fabric.PrimitiveKind::View)
  tree.set_class(footer, "px-4 py-2 pb-safe bg-slate-100")
  let footer_text = tree.create_node(@Fabric.PrimitiveKind::Text)
  tree.set_text(footer_text, "Bar")
  tree.insert_before(footer, footer_text, None)

  tree.insert_before(root, header, None)
  tree.insert_before(root, body, None)
  tree.insert_before(root, footer, None)

  // Initial commit in portrait with Dynamic Island top=59, home bar bottom=34
  tree.set_safe_area(59.0, 0.0, 34.0, 0.0)
  assert_eq(tree.safe_area(), (59.0, 0.0, 34.0, 0.0))
  ignore(tree.commit())
  let header_h = tree.handle_of(header)
  let body_h = tree.handle_of(body)
  let footer_h = tree.handle_of(footer)
  assert_eq(tree.frame_of(title).unwrap().y, 67.0) // 8 + 59
  assert_eq(tree.frame_of(label).unwrap().x, 16.0)
  assert_eq(tree.frame_of(label).unwrap().y, 16.0)

  // Keyboard popup: only bottom safe-area changes 34 -> 336
  let hits_before = tree.style_engine().cache_hits()
  let misses_before = tree.style_engine().cache_misses()
  tree.set_safe_area(59.0, 0.0, 336.0, 0.0)
  ignore(tree.commit())

  // Zero remounts (same handles preserved), zero cache misses, only the 2 *-safe nodes re-resolved
  assert_eq(tree.handle_of(header), header_h)
  assert_eq(tree.handle_of(body), body_h)
  assert_eq(tree.handle_of(footer), footer_h)
  assert_eq(tree.style_engine().cache_misses(), misses_before)
  assert_eq(tree.style_engine().cache_hits() - hits_before, 2L)
  assert_eq(tree.frame_of(title).unwrap().y, 67.0)
  // Footer height grew by (336 - 34) = 302pt
  assert_true(tree.frame_of(footer).unwrap().h >= 344.0)

  // Rotate to landscape with Dynamic Island on left (top=0, right=0, bottom=21, left=59)
  tree.set_safe_area(0.0, 0.0, 21.0, 59.0)
  ignore(tree.commit())
  assert_eq(tree.frame_of(title).unwrap().y, 8.0) // base py-2 only, top inset now 0
}

///|
priv struct SafeAreaCoordinatorDriver {
  mut patched : Int32
  mut last_frame : @Fabric.Rect?
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn platform_kind(
  _self,
) {
  @Fabric.PlatformKind::IOS
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn create_node(
  _self,
  _id,
  _kind,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn mount_node(
  _self,
  _parent,
  _child,
  _before,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn unmount_node(
  _self,
  _id,
  _destroy,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn patch_node_props(
  self,
  _id,
  _patch,
) {
  self.patched += 1
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn apply_layout_and_transform(
  self,
  _id,
  frame,
  _transform,
  _opacity,
) {
  self.last_frame = Some(frame)
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn measure_text(
  _self,
  _text,
  _font_size,
  _font_weight,
  _max_width,
) {
  (64.0, 20.0)
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn viewport_metrics(
  _self,
) {
  (390.0, 844.0, 3.0)
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn set_scroll_state(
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

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn apply_nav_layer(
  _self,
  _op,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn present_overlay(
  _self,
  _op,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn configure_input_and_focus(
  _self,
  _focus_id,
  _focus_scope,
  _keymap_active_count,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn sync_ax_node(
  _self,
  _id,
  _patch,
) {
  ()
}

///|
impl @Fabric.ToolkitDriver for SafeAreaCoordinatorDriver with fn request_display_frame(
  _self,
  _active,
  _now_ms,
) {
  ()
}

///|
test "FabricCoordinator + FabricStyle safe_area drives ToolkitDriver without FabricTree" {
  let engine = @FabricStyle.StyleEngine::new()
  let portrait = @FabricStyle.InheritedContext::default().with_safe_area(
    59.0, 0.0, 34.0, 0.0,
  )
  let landscape = portrait.with_safe_area(0.0, 0.0, 21.0, 59.0)
  assert_true(
    engine.should_restyle_context("px-4 py-2 pt-safe", portrait, landscape),
  )
  assert_false(
    engine.should_restyle_context("p-4 bg-white", portrait, landscape),
  )

  let resolved = engine.resolve(
    class_str="px-4 py-2 pt-safe bg-blue-600 text-white",
    inherited=portrait,
  )
  assert_eq(resolved.layout.padding.top, 67.0)
  let (vpatch, vchanged) = @FabricStyle.diff_visuals(None, resolved.visuals)
  assert_true(vchanged)
  let (props, pchanged) = @Fabric.visual_patch_to_view_props(
    None,
    resolved.visuals,
    vpatch,
  )
  assert_true(pchanged)

  let drv : SafeAreaCoordinatorDriver = { patched: 0, last_frame: None, }
  let coord = @Fabric.FabricCoordinator::new(drv)
  coord.create_node(2, @Fabric.ViewKind::View)
  coord.insert_node(1, 2)
  coord.patch_props(2, props)
  coord.set_layout_frame(
    2,
    @Fabric.Rect::new(
      x=0.0,
      y=0.0,
      w=390.0,
      h=resolved.layout.padding.top + 32.0,
    ),
  )
  let summary = coord.step_display_frame(16.0)
  assert_eq(drv.patched, 1)
  assert_eq(drv.last_frame.unwrap().h, 99.0)
  assert_eq(summary.wants_next_frame, false)
}
