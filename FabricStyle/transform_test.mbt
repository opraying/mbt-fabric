///|
/// Regression tests for `B-P1-07`: lossless CSS transform preservation (`%` translates,
/// `skewX`/`skewY`, `transform-origin`, non-commutative op ordering) and 2D affine
/// matrix composition/decomposition in `FabricStyle`.

///|
test "B-P1-07: percent translates (-translate-x-1/2) and skew-x-12 are preserved and not elided" {
  let engine = @FabricStyle.StyleEngine::new()

  let r_pct = engine.resolve(class_str="-translate-x-1/2 -translate-y-1/2")
  assert_eq(r_pct.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::TranslateXPercent(-50.0),
    @TailwindTokens.TransformOp::TranslateYPercent(-50.0),
  ])
  assert_true(r_pct.visuals.view.has_transform())
  assert_false(r_pct.visuals.view.is_visually_empty())
  assert_false(@FabricStyle.can_elide_view(r_pct.visuals))
  assert_true(r_pct.visuals.rare is Some(_))

  // Resolve against a 200x80 box -> exact (-100, -40) translation
  let tr_2d = r_pct.visuals.view.resolve_transform_2d(200.0, 80.0)
  assert_true((tr_2d.tx - -100.0).abs() < 1.0e-6)
  assert_true((tr_2d.ty - -40.0).abs() < 1.0e-6)
  let mat_pct = r_pct.visuals.view.resolve_transform_matrix(200.0, 80.0)
  let (px, py) = mat_pct.apply_point(100.0, 40.0)
  assert_true(px.abs() < 1.0e-6)
  assert_true(py.abs() < 1.0e-6)

  // skew-x-12 is preserved in transform_ops and composes to exact tan(12deg) shear
  let r_skew = engine.resolve(class_str="skew-x-12")
  assert_eq(r_skew.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::SkewX(12.0),
  ])
  assert_true(r_skew.visuals.view.has_transform())
  assert_false(r_skew.visuals.view.is_visually_empty())
  assert_false(@FabricStyle.can_elide_view(r_skew.visuals))
  let skew_mat = @FabricStyle.compose_transform_ops(
    r_skew.visuals.view.transform_ops,
  )
  let expected_tan = @math.tan(12.0 * (@math.PI / 180.0))
  assert_true((skew_mat.c - expected_tan).abs() < 1.0e-9)
  let decomp = skew_mat.decompose()
  assert_true((decomp.skew_x_deg - 12.0).abs() < 1.0e-6)
  assert_true((decomp.sx - 1.0).abs() < 1.0e-6)
  assert_true((decomp.sy - 1.0).abs() < 1.0e-6)
}

///|
test "B-P1-07: non-commutative op ordering (translate-x-4 rotate-45 vs rotate-45 translate-x-4)" {
  let engine = @FabricStyle.StyleEngine::new()
  let r_tr = engine.resolve(class_str="translate-x-4 rotate-45")
  let r_rt = engine.resolve(class_str="rotate-45 translate-x-4")

  assert_eq(r_tr.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::TranslateX(16.0),
    @TailwindTokens.TransformOp::RotateDeg(45.0),
  ])
  assert_eq(r_rt.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::RotateDeg(45.0),
    @TailwindTokens.TransformOp::TranslateX(16.0),
  ])

  // translate(16, 0) * rotate(45deg) keeps tx = 16, ty = 0
  assert_true((r_tr.visuals.view.transform.tx - 16.0).abs() < 1.0e-6)
  assert_true(r_tr.visuals.view.transform.ty.abs() < 1.0e-6)
  assert_true((r_tr.visuals.view.transform.rotate_deg - 45.0).abs() < 1.0e-6)

  // rotate(45deg) * translate(16, 0) translates along the 45deg axis: (16*cos45, 16*sin45)
  let diag = 16.0 * @math.cos(45.0 * (@math.PI / 180.0))
  assert_true((r_rt.visuals.view.transform.tx - diag).abs() < 1.0e-6)
  assert_true((r_rt.visuals.view.transform.ty - diag).abs() < 1.0e-6)
  assert_true((r_rt.visuals.view.transform.rotate_deg - 45.0).abs() < 1.0e-6)
  assert_true(r_tr.visuals.view.transform != r_rt.visuals.view.transform)

  // VisualPatch detects the order change as a pure visual-only update
  let (vp, changed) = @FabricStyle.diff_visuals(
    Some(r_tr.visuals),
    r_rt.visuals,
  )
  assert_true(changed)
  assert_true(vp.transform_ops is Set(_))
  assert_true(vp.is_visual_only())
}

///|
test "B-P1-07: transform-origin parsing, centered vs top-left pivot, diff_visuals, and inline override/unset" {
  let engine = @FabricStyle.StyleEngine::new()
  let r_orig = engine.resolve(class_str="origin-top-left rotate-90")
  assert_eq(r_orig.visuals.view.transform_origin, Some("top left"))
  assert_eq(
    @FabricStyle.parse_transform_origin(Some("top left"), 100.0, 50.0),
    (0.0, 0.0),
  )
  assert_eq(
    @FabricStyle.parse_transform_origin(Some("bottom right"), 100.0, 50.0),
    (100.0, 50.0),
  )
  assert_eq(
    @FabricStyle.parse_transform_origin(Some("25% 75%"), 200.0, 80.0),
    (50.0, 60.0),
  )

  // Rotate 90deg clockwise around top-left (0, 0): (0, 0) stays fixed, (100, 0) -> (0, 100)
  let m_tl = r_orig.visuals.view.resolve_transform_matrix(100.0, 50.0)
  let (o_x, o_y) = m_tl.apply_point(0.0, 0.0)
  assert_true(o_x.abs() < 1.0e-6 && o_y.abs() < 1.0e-6)
  let (p_x, p_y) = m_tl.apply_point(100.0, 0.0)
  assert_true(p_x.abs() < 1.0e-6 && (p_y - 100.0).abs() < 1.0e-6)

  // VisualPatch detects changes between distinct percent translates and clearing to empty
  let r_half = engine.resolve(class_str="-translate-x-1/2")
  let r_full = engine.resolve(class_str="-translate-x-full")
  let r_none = engine.resolve(class_str="")
  let (vp1, c1) = @FabricStyle.diff_visuals(
    Some(r_half.visuals),
    r_full.visuals,
  )
  assert_true(c1)
  assert_true(vp1.transform_ops is Set(_))
  assert_true(vp1.is_visual_only())
  let (vp2, c2) = @FabricStyle.diff_visuals(
    Some(r_full.visuals),
    r_none.visuals,
  )
  assert_true(c2)
  assert_eq(vp2.transform_ops, Set([]))

  // Inline StylePatch Override replaces transform_ops; Unset restores class transform_ops
  let override_patch : @FabricStyle.StylePatch = {
    ..@FabricStyle.StylePatch::empty(),
    transform: Override({
      tx: 12.0,
      ty: 0.0,
      sx: 1.0,
      sy: 1.0,
      rotate_deg: 0.0,
    }),
  }
  let r_ov = engine.resolve(
    class_str="-translate-x-1/2 origin-top-left",
    inline_patch=override_patch,
  )
  assert_eq(r_ov.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::TranslateX(12.0),
  ])

  let unset_patch : @FabricStyle.StylePatch = {
    ..@FabricStyle.StylePatch::empty(),
    transform: Unset,
  }
  let r_unset = engine.resolve(
    class_str="-translate-x-1/2 origin-top-left",
    base_patch=override_patch,
    inline_patch=unset_patch,
  )
  assert_eq(r_unset.visuals.view.transform_ops, [
    @TailwindTokens.TransformOp::TranslateXPercent(-50.0),
  ])
  assert_eq(r_unset.visuals.view.transform_origin, Some("top left"))
}
