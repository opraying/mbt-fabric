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

///|
test "unitless line-height inherits as a ratio, lengths as computed values" {
  let engine = @FabricStyle.StyleEngine::new()
  let inh = @FabricStyle.InheritedContext::default()
  // No line-height anywhere: CSS `normal` (0.0 = natural font metrics).
  let bare = engine.resolve(class_str="text-[11px]", inherited=inh, states=0U)
  assert_eq(bare.visuals.text.line_height, 0.0)
  // text-xs emits `line-height: 16px` (a length): a text-[10.5px] child keeps 16px.
  let xs = engine.resolve(class_str="text-xs", inherited=inh, states=0U)
  assert_eq(xs.visuals.text.line_height, 16.0)
  let small = engine.resolve(
    class_str="text-[10.5px]",
    inherited=xs.child_inherited,
    states=0U,
  )
  assert_eq(small.visuals.text.line_height, 16.0)
  // leading-snug is unitless: an 11px child gets 11 * 1.375.
  let snug = engine.resolve(
    class_str="text-sm leading-snug",
    inherited=inh,
    states=0U,
  )
  let snug_child = engine.resolve(
    class_str="text-[11px]",
    inherited=snug.child_inherited,
    states=0U,
  )
  assert_true((snug_child.visuals.text.line_height - 15.125).abs() < 1.0e-6)
  // A length line-height is inherited as is.
  let fixed = engine.resolve(
    class_str="text-xs leading-6",
    inherited=inh,
    states=0U,
  )
  let child = engine.resolve(
    class_str="text-[10.5px]",
    inherited=fixed.child_inherited,
    states=0U,
  )
  assert_eq(child.visuals.text.line_height, 24.0)
}
