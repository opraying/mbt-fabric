///|
test "FabricTree in-place view flattening elides pure layout View and materializes on bg" {
  let mock = @Fabric.MockFabricBackend::new()
  let tree = @Fabric.FabricTree::new(
    mock.to_backend(),
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let root = tree.root_id()
  let wrapper = tree.create_node(@Fabric.PrimitiveKind::View)
  tree.set_class(wrapper, "p-4 flex flex-col")
  let leaf = tree.create_node(@Fabric.PrimitiveKind::Text)
  tree.set_text(leaf, "Hello")
  tree.insert_before(wrapper, leaf, None)
  tree.insert_before(root, wrapper, None)

  ignore(tree.commit())
  assert_eq(tree.handle_of(wrapper), None)
  assert_true(tree.handle_of(leaf) is Some(_))
  match tree.frame_of(leaf) {
    Some(r) => {
      assert_eq(r.x, 16.0)
      assert_eq(r.y, 16.0)
    }
    None => fail("expected leaf frame")
  }

  let leaf_handle_before = tree.handle_of(leaf)
  tree.set_class(wrapper, "p-4 flex flex-col bg-blue-500")
  ignore(tree.commit())
  assert_true(tree.handle_of(wrapper) is Some(_))
  assert_eq(tree.handle_of(leaf), leaf_handle_before)
}

///|
test "FabricTree + Reconciler LiveTree: auto_flush=false coalescing, keep_alive, dual-mode chrome & transitions" {
  let mock = @Fabric.MockFabricBackend::new()
  let tree = @Fabric.FabricTree::new(
    mock.to_backend(),
    viewport_w=500.0,
    viewport_h=400.0,
  )
  let graph = @Reactive.Graph::new()
  let cls_sig = graph.signal(
    "bg-blue-500 hover:bg-red-500 transition-colors duration-200",
  )
  let sys_btn_spec = @Fabric.FabricNodeSpec::make(
    @Fabric.PrimitiveKind::SystemControl(
      @FabricStyle.SystemWidgetKind::Button(
        @FabricStyle.SystemButtonBezel::AccentPush,
      ),
    ),
  )
  let styled_box_spec = @Fabric.FabricNodeSpec::make(
    @Fabric.PrimitiveKind::View,
  )
  let root_spec = @Reconciler.SpecNode::make(
    @Fabric.FabricNodeSpec::make(@Fabric.PrimitiveKind::View),
    props=[("class", @Fabric.FabricProp::ClassName("flex flex-col gap-2 p-4"))],
    children=[
      @Reconciler.SpecNode::make(styled_box_spec, key="card", keep_alive=true, dyn_props=[
        ("class", fn() { Some(@Fabric.FabricProp::ClassName(cls_sig.get())) }),
      ]),
      @Reconciler.SpecNode::make(sys_btn_spec, key="sysbtn", props=[
        ("text", @Fabric.FabricProp::Text("Save")),
        ("class", @Fabric.FabricProp::ClassName("bg-blue-600")),
      ]),
    ],
  )
  let live = @Reconciler.LiveTree::mount(
    tree.root_id(),
    tree.reconciler_host(),
    root_spec,
    graph~,
    auto_flush=false,
  )
  let batches_after_mount = mock.batch_count()
  ignore(cls_sig.set("bg-green-500 transition-colors duration-200"))
  ignore(cls_sig.set("bg-red-500 transition-colors duration-200"))
  assert_eq(mock.batch_count(), batches_after_mount)
  assert_true(live.has_pending_patches())
  let applied = live.flush_patches()
  assert_eq(applied, 1)
  assert_eq(mock.batch_count(), batches_after_mount + 1)
  assert_true(tree.has_active_transitions())
  let stepped = tree.step_frame(100.0)
  assert_true(stepped > 0)

  let hidden_spec = @Reconciler.SpecNode::make(
    @Fabric.FabricNodeSpec::make(@Fabric.PrimitiveKind::View),
    props=[("class", @Fabric.FabricProp::ClassName("flex flex-col gap-2 p-4"))],
    children=[
      @Reconciler.SpecNode::make(sys_btn_spec, key="sysbtn", props=[
        ("text", @Fabric.FabricProp::Text("Save")),
        ("class", @Fabric.FabricProp::ClassName("bg-blue-600")),
      ]),
    ],
  )
  live.reconcile(hidden_spec)
  assert_eq(live.kept_count(), 1)
  live.dispose()
}
