///|
test "cascade priority: base_patch < class < inline_patch and Unset restores class" {
  let engine = @FabricStyle.StyleEngine::new()
  let base : @FabricStyle.StylePatch = {
    ..@FabricStyle.StylePatch::empty(),
    width: Override(@TailwindTokens.CssLength::Points(100.0)),
    background: Override(@TailwindTokens.RgbaColor::rgba(10, 20, 30)),
  }
  let r1 = engine.resolve(
    class_str="w-64 bg-red-500 flex-row-reverse",
    base_patch=base,
  )
  assert_eq(r1.layout.width, @Taffy.Dimension::length(256.0))
  assert_eq(r1.layout.flex_direction, @Taffy.FlexDirection::RowReverse)
  assert_true(r1.visuals.view.background.r() > 200)

  let inline_set : @FabricStyle.StylePatch = {
    ..@FabricStyle.StylePatch::empty(),
    width: Override(@TailwindTokens.CssLength::Points(320.0)),
    background: Override(@TailwindTokens.RgbaColor::rgba(0, 128, 255)),
  }
  let r2 = engine.resolve(
    class_str="w-64 bg-red-500",
    base_patch=base,
    inline_patch=inline_set,
  )
  assert_eq(r2.layout.width, @Taffy.Dimension::length(320.0))
  assert_eq(
    r2.visuals.view.background,
    @TailwindTokens.RgbaColor::rgba(0, 128, 255),
  )

  let inline_unset : @FabricStyle.StylePatch = {
    ..@FabricStyle.StylePatch::empty(),
    width: Unset,
    background: Unset,
  }
  let r3 = engine.resolve(
    class_str="w-64 bg-red-500",
    base_patch=base,
    inline_patch=inline_unset,
  )
  assert_eq(r3.layout.width, @Taffy.Dimension::length(256.0))
  assert_true(r3.visuals.view.background.r() > 200)

  // Unset without Tailwind class must also clear base_patch defaults!
  let r4 = engine.resolve(base_patch=base, inline_patch=inline_unset)
  assert_eq(r4.layout.width, @Taffy.Dimension::auto())
  assert_eq(
    r4.visuals.view.background,
    @TailwindTokens.RgbaColor::transparent(),
  )
}

///|
test "deps-masked cache and static class zero-restyle filtering" {
  let engine = @FabricStyle.StyleEngine::new()
  assert_false(engine.has_dynamic_deps("flex items-center p-4 bg-blue-500"))
  assert_true(engine.has_dynamic_deps("bg-blue-500 hover:bg-blue-600"))
  assert_true(engine.has_dynamic_deps("opacity-100 window-inactive:opacity-50"))

  let ctx1 = @Tailwind.TwContext::default()
  let ctx2 : @Tailwind.TwContext = {
    ..ctx1,
    states: @Tailwind.TW_STATE_HOVERED,
  }
  assert_false(
    engine.should_restyle("flex items-center p-4 bg-blue-500", ctx1, ctx2),
  )
  assert_true(
    engine.should_restyle("bg-blue-500 hover:bg-blue-600", ctx1, ctx2),
  )

  ignore(
    engine.resolve(class_str="flex items-center p-4 bg-blue-500", states=0U),
  )
  let misses_after_first = engine.cache_misses()
  ignore(
    engine.resolve(
      class_str="flex items-center p-4 bg-blue-500",
      states=@Tailwind.TW_STATE_HOVERED,
    ),
  )
  assert_eq(engine.cache_misses(), misses_after_first)
  assert_true(engine.cache_hits() >= 1L)
}

///|
test "pseudo-state exit emits explicit reset in VisualPatch (fixes stale hover text/underline)" {
  let engine = @FabricStyle.StyleEngine::new()
  let inh = @FabricStyle.InheritedContext::default()
  let hovered = engine.resolve(
    class_str="hover:text-red-500 hover:underline hover:italic",
    inherited=inh,
    states=@Tailwind.TW_STATE_HOVERED,
  )
  assert_true(hovered.visuals.text.color.r() > 200)
  assert_eq(hovered.visuals.text.text_decoration, 1)
  assert_true(hovered.visuals.text.italic)

  let unhovered = engine.resolve(
    class_str="hover:text-red-500 hover:underline hover:italic",
    inherited=inh,
    states=0U,
  )
  let (patch, changed) = @FabricStyle.diff_visuals(
    Some(hovered.visuals),
    unhovered.visuals,
  )
  assert_true(changed)
  assert_eq(patch.text_color, Set(inh.text_color))
  assert_eq(patch.text_decoration, Set(0))
  assert_eq(patch.italic, Set(false))
}

///|
test "dual-mode chrome: Styled multi-theme vs System native control bezel & window-inactive" {
  let engine = @FabricStyle.StyleEngine::new(
    design=@TailwindTokens.shadcn_design_system(),
  )
  let sys_default = @FabricStyle.ChromeMode::System(
    @FabricStyle.SystemChromeSpec::new(Button(AccentPush)),
  )

  let sys_res = engine.resolve(
    class_str="h-[22] px-3 bg-blue-600 border border-blue-700 shadow-sm",
    default_chrome=sys_default,
  )
  assert_eq(sys_res.visuals.chrome_mode, sys_default)
  assert_true(sys_res.visuals.uses_intrinsic_measure)
  assert_eq(
    sys_res.visuals.view.background,
    @TailwindTokens.RgbaColor::transparent(),
  )
  assert_eq(sys_res.visuals.view.border_sides, None)
  match sys_res.visuals.system {
    Some(sw) => {
      assert_eq(sw.control_size, Small)
      assert_true(sw.tint_color is Some(_))
      assert_true(sw.window_active)
    }
    None => fail("expected SystemWidgetVisuals")
  }

  let inactive_inh : @FabricStyle.InheritedContext = {
    ..@FabricStyle.InheritedContext::default(),
    window_active: false,
  }
  let inactive_res = engine.resolve(
    class_str="opacity-100 window-inactive:opacity-50 bg-blue-600",
    inherited=inactive_inh,
    default_chrome=sys_default,
  )
  assert_eq(inactive_res.visuals.view.opacity, 0.5)
  match (sys_res.visuals.system, inactive_res.visuals.system) {
    (Some(s1), Some(s2)) => assert_true(s1.tint_color != s2.tint_color)
    _ => fail("expected both SystemWidgetVisuals")
  }

  let styled_res = engine.resolve(
    class_str="appearance-none bg-blue-600 border border-blue-700 rounded-lg",
    default_chrome=sys_default,
  )
  assert_eq(styled_res.visuals.chrome_mode, Styled)
  assert_false(styled_res.visuals.uses_intrinsic_measure)
  assert_true(styled_res.visuals.view.background.b() > 200)
  assert_true(styled_res.visuals.view.border_sides is Some(_))
}

///|
test "TransitionTracker interpolates Tailwind transition-colors and transition-transform" {
  let engine = @FabricStyle.StyleEngine::new()
  let tracker = @FabricStyle.TransitionTracker::new()
  let base = engine.resolve(
    class_str="bg-blue-500 hover:bg-red-500 transition-colors duration-200",
    states=0U,
  )
  let hovered = engine.resolve(
    class_str="bg-blue-500 hover:bg-red-500 transition-colors duration-200",
    states=@Tailwind.TW_STATE_HOVERED,
  )
  let start = tracker.sync_target(1, Some(base.visuals), hovered.visuals)
  assert_eq(start.view.background, base.visuals.view.background)
  assert_true(tracker.has_active())

  let mid_updates = tracker.step(100.0)
  assert_eq(mid_updates.length(), 1)
  let mid_bg = mid_updates[0].1.view.background
  assert_true(mid_bg != base.visuals.view.background)
  assert_true(mid_bg != hovered.visuals.view.background)

  let end_updates = tracker.step(150.0)
  assert_eq(end_updates.length(), 1)
  assert_eq(end_updates[0].1.view.background, hovered.visuals.view.background)
  assert_false(tracker.has_active())
}

///|
test "measure_system_control returns platform HIG/Material metrics with ControlSize scaling & max_width clamp" {
  let mac_sw = @FabricStyle.measure_system_control(MacOS, Switch)
  assert_eq(mac_sw, @Taffy.Size::new(width=38.0, height=22.0))
  let ios_sw = @FabricStyle.measure_system_control(IOS, Switch)
  assert_eq(ios_sw, @Taffy.Size::new(width=51.0, height=31.0))
  let mini_btn = @FabricStyle.measure_system_control(
    MacOS,
    Button(Push),
    control_size=Mini,
    text="Save",
  )
  let large_btn = @FabricStyle.measure_system_control(
    MacOS,
    Button(Push),
    control_size=Large,
    text="Save",
  )
  assert_true(large_btn.height > mini_btn.height)
  assert_true(large_btn.width > mini_btn.width)
  let clamped = @FabricStyle.measure_system_control(
    Android,
    PopUp,
    options=["Very Long Option Label For Clamping Test"],
    max_width=100.0,
  )
  assert_eq(clamped.width, 100.0)
  assert_eq(clamped.height, 40.0)
}

///|
test "can_elide_view detects pure layout containers vs painted/interactive/system views" {
  let engine = @FabricStyle.StyleEngine::new()
  let pure_layout = engine.resolve(class_str="flex flex-col p-4 gap-2")
  assert_true(@FabricStyle.can_elide_view(pure_layout.visuals))
  assert_false(
    @FabricStyle.can_elide_view(pure_layout.visuals, has_events=true),
  )
  assert_false(
    @FabricStyle.can_elide_view(
      pure_layout.visuals,
      tracked_states=@Tailwind.TW_STATE_HOVERED,
    ),
  )
  let painted = engine.resolve(class_str="flex p-4 bg-blue-500")
  assert_false(@FabricStyle.can_elide_view(painted.visuals))
  let sys = engine.resolve(
    default_chrome=@FabricStyle.ChromeMode::System(
      @FabricStyle.SystemChromeSpec::new(Switch),
    ),
  )
  assert_false(@FabricStyle.can_elide_view(sys.visuals))
}
