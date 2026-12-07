///|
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
