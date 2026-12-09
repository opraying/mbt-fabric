///|
test "flex-shrink defaults to the CSS initial value 1 and honours shrink-0" {
  let engine = @FabricStyle.StyleEngine::new()
  let inh = @FabricStyle.InheritedContext::default()
  let plain = engine.resolve(class_str="w-24 h-16", inherited=inh, states=0U)
  assert_eq(plain.layout.flex_shrink, 1.0)
  let fixed = engine.resolve(
    class_str="w-24 h-16 shrink-0",
    inherited=inh,
    states=0U,
  )
  assert_eq(fixed.layout.flex_shrink, 0.0)
}

///|
test "text-transform resolves, inherits, and resets with normal-case" {
  let engine = @FabricStyle.StyleEngine::new()
  let inh = @FabricStyle.InheritedContext::default()
  let parent = engine.resolve(class_str="uppercase", inherited=inh, states=0U)
  assert_eq(parent.visuals.text.text_transform, 1)
  let child = engine.resolve(
    class_str="text-sm",
    inherited=parent.child_inherited,
    states=0U,
  )
  assert_eq(child.visuals.text.text_transform, 1)
  let reset = engine.resolve(
    class_str="normal-case",
    inherited=parent.child_inherited,
    states=0U,
  )
  assert_eq(reset.visuals.text.text_transform, 0)
  let (patch, changed) = @FabricStyle.diff_visuals(
    Some(child.visuals),
    reset.visuals,
  )
  assert_true(changed)
  assert_eq(patch.text_transform, Set(0))
  assert_eq(
    engine.resolve(class_str="capitalize", inherited=inh, states=0U).visuals.text.text_transform,
    3,
  )
}
