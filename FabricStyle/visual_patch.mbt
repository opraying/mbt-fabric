///|
/// Visual patch helpers, `PropOverride::Unset` masking, and `SystemChromeSpec` projection.

///|
fn[T] mask_override(
  base : PropOverride[T],
  inline_val : PropOverride[T],
) -> PropOverride[T] {
  match inline_val {
    Unset => Unchanged
    _ => base
  }
}

///|
/// Clear any `base_patch` field that `inline_patch` explicitly marks as `Unset`,
/// ensuring `Unset` restores class/inherited defaults even when `base_patch` set an override.
fn mask_base_patch_by_inline(
  base_patch : StylePatch?,
  inline_patch : StylePatch?,
) -> StylePatch? {
  match (base_patch, inline_patch) {
    (Some(bp), Some(ip)) =>
      Some({
        width: mask_override(bp.width, ip.width),
        height: mask_override(bp.height, ip.height),
        min_width: mask_override(bp.min_width, ip.min_width),
        max_width: mask_override(bp.max_width, ip.max_width),
        min_height: mask_override(bp.min_height, ip.min_height),
        max_height: mask_override(bp.max_height, ip.max_height),
        padding: mask_override(bp.padding, ip.padding),
        margin: mask_override(bp.margin, ip.margin),
        gap_row: mask_override(bp.gap_row, ip.gap_row),
        gap_col: mask_override(bp.gap_col, ip.gap_col),
        flex_direction: mask_override(bp.flex_direction, ip.flex_direction),
        flex_grow: mask_override(bp.flex_grow, ip.flex_grow),
        flex_shrink: mask_override(bp.flex_shrink, ip.flex_shrink),
        align_items: mask_override(bp.align_items, ip.align_items),
        justify_content: mask_override(bp.justify_content, ip.justify_content),
        flex_wrap: mask_override(bp.flex_wrap, ip.flex_wrap),
        background: mask_override(bp.background, ip.background),
        text_color: mask_override(bp.text_color, ip.text_color),
        border_color: mask_override(bp.border_color, ip.border_color),
        border_width: mask_override(bp.border_width, ip.border_width),
        corner_radius: mask_override(bp.corner_radius, ip.corner_radius),
        opacity: mask_override(bp.opacity, ip.opacity),
        transform: mask_override(bp.transform, ip.transform),
        font_size: mask_override(bp.font_size, ip.font_size),
        font_weight: mask_override(bp.font_weight, ip.font_weight),
        font_family: mask_override(bp.font_family, ip.font_family),
        italic: mask_override(bp.italic, ip.italic),
        text_decoration: mask_override(bp.text_decoration, ip.text_decoration),
        tint_color: mask_override(bp.tint_color, ip.tint_color),
        control_size: mask_override(bp.control_size, ip.control_size),
        cursor: mask_override(bp.cursor, ip.cursor),
        pointer_events: mask_override(bp.pointer_events, ip.pointer_events),
        user_select: mask_override(bp.user_select, ip.user_select),
        scroll: mask_override(bp.scroll, ip.scroll),
        touch_action: mask_override(bp.touch_action, ip.touch_action),
        tab_index: mask_override(bp.tab_index, ip.tab_index),
      })
    _ => base_patch
  }
}

///|
/// Merge two Tailwind utility class strings with conflict resolution (`b` overrides conflicting groups in `a`).
pub fn merge_classes(a : StringView, b : StringView) -> String {
  if a.is_empty() {
    b.to_owned()
  } else if b.is_empty() {
    a.to_owned()
  } else {
    @TailwindMerge.cn_merge_all([a.to_owned(), b.to_owned()])
  }
}

///|
/// Desaturate an accent/tint color when its host window is inactive (macOS/desktop inactive dimming).
pub fn dim_color_inactive(
  color : @TailwindTokens.RgbaColor,
) -> @TailwindTokens.RgbaColor {
  let a = color.a()
  if a == 0 {
    return color
  }
  let r = color.r().to_double()
  let g = color.g().to_double()
  let b = color.b().to_double()
  let luma = 0.299 * r + 0.587 * g + 0.114 * b
  let mix = 0.72
  let nr = (r * (1.0 - mix) + luma * mix).round().to_int()
  let ng = (g * (1.0 - mix) + luma * mix).round().to_int()
  let nb = (b * (1.0 - mix) + luma * mix).round().to_int()
  @TailwindTokens.RgbaColor::rgba(nr, ng, nb, a~)
}

///|
fn mask_states_for_disabled(states : UInt32) -> UInt32 {
  if (states & @Tailwind.TW_STATE_DISABLED) != 0U {
    let suppress = @Tailwind.TW_STATE_HOVERED |
      @Tailwind.TW_STATE_PRESSED |
      @Tailwind.TW_STATE_FOCUSED |
      @Tailwind.TW_STATE_FOCUS_VISIBLE
    states & suppress.lnot()
  } else {
    states
  }
}

///|
fn extract_transform_2d(
  ops : Array[@TailwindTokens.TransformOp],
) -> Transform2D {
  if ops.is_empty() {
    return Transform2D::identity()
  }
  let mut tx = 0.0
  let mut ty = 0.0
  let mut sx = 1.0
  let mut sy = 1.0
  let mut rot = 0.0
  for op in ops {
    match op {
      TranslateX(v) => tx = v
      TranslateY(v) => ty = v
      ScaleX(v) => sx = v
      ScaleY(v) => sy = v
      RotateDeg(v) => rot = v
      RotateZ(v) => rot = v
      _ => ()
    }
  }
  { tx, ty, sx, sy, rotate_deg: rot, }
}

///|
fn tw_text_align_code(a : @TailwindTokens.TextAlign) -> Int32 {
  match a {
    Left | Start => 0
    Center => 1
    Right | End => 2
    Justify => 3
  }
}

///|
fn tw_text_decoration_code(d : @TailwindTokens.TextDecoration) -> Int32 {
  match d {
    None_ => 0
    Underline => 1
    LineThrough => 2
    Overline => 3
    UnderlineLineThrough => 4
  }
}

///|
/// Project resolved visuals + chrome specification into `SystemWidgetVisuals` for OS system-chrome controls.
pub fn resolve_system_chrome(
  spec : SystemChromeSpec,
  resolved_height : Double?,
  explicit_bg : @TailwindTokens.RgbaColor?,
  accent_color_str : String?,
  text : TextVisuals,
  disabled : Bool,
  window_active : Bool,
  explicit_tint? : @TailwindTokens.RgbaColor,
  explicit_control_size? : ControlSize,
) -> SystemWidgetVisuals {
  let control_size = match explicit_control_size {
    Some(cs) => cs
    None =>
      match spec.control_size {
        Some(cs) => cs
        None =>
          match resolved_height {
            Some(h) =>
              ControlSize::from_metrics(height=h, font_size=text.font_size)
            None => ControlSize::from_metrics(font_size=text.font_size)
          }
      }
  }
  let raw_tint : @TailwindTokens.RgbaColor? = match explicit_tint {
    Some(c) => Some(c)
    None =>
      match accent_color_str {
        Some(s) => @TailwindTokens.RgbaColor::parse(s)
        None =>
          match explicit_bg {
            Some(c) if c.a() > 0 => Some(c)
            _ => None
          }
      }
  }
  let tint_color = match raw_tint {
    Some(c) => Some(if window_active { c } else { dim_color_inactive(c) })
    None => None
  }
  {
    kind: spec.kind,
    control_size,
    tint_color,
    text_color: if text.color_explicit {
      Some(text.color)
    } else {
      None
    },
    font_size: text.font_size,
    font_weight: text.font_weight,
    font_family: text.font_family,
    disabled,
    window_active,
  }
}

///|
fn apply_visual_patch(
  view : ViewVisuals,
  text : TextVisuals,
  patch : StylePatch,
  fallback_view~ : ViewVisuals = view,
  fallback_text~ : TextVisuals = text,
) -> (ViewVisuals, TextVisuals) {
  let mut v = view
  let mut t = text
  match patch.background {
    Override(c) => v = { ..v, background: c, }
    Unset => v = { ..v, background: fallback_view.background, }
    Unchanged => ()
  }
  match patch.border_width {
    Override(w) => {
      let col = match patch.border_color {
        Override(c) => c.to_u32()
        _ =>
          match v.border_sides {
            Some(bs) => bs.top_color
            None => 0x000000FFU
          }
      }
      v = {
        ..v,
        border_sides: if w > 0.0 {
          Some(@TailwindTokens.BorderSides::uniform(w, col))
        } else {
          None
        },
      }
    }
    Unset => v = { ..v, border_sides: fallback_view.border_sides, }
    Unchanged =>
      match patch.border_color {
        Override(c) =>
          match v.border_sides {
            Some(bs) => {
              let next = bs.copy()
              next.top_color = c.to_u32()
              next.right_color = c.to_u32()
              next.bottom_color = c.to_u32()
              next.left_color = c.to_u32()
              v = { ..v, border_sides: Some(next), }
            }
            None => ()
          }
        Unset => v = { ..v, border_sides: fallback_view.border_sides, }
        Unchanged => ()
      }
  }
  match patch.corner_radius {
    Override(r) =>
      v = {
        ..v,
        corner_radii: if r > 0.0 {
          Some(@TailwindTokens.CornerRadiiSpec::all(r))
        } else {
          None
        },
      }
    Unset => v = { ..v, corner_radii: fallback_view.corner_radii, }
    Unchanged => ()
  }
  match patch.opacity {
    Override(op) => v = { ..v, opacity: op, }
    Unset => v = { ..v, opacity: fallback_view.opacity, }
    Unchanged => ()
  }
  match patch.transform {
    Override(tr) => v = { ..v, transform: tr, }
    Unset => v = { ..v, transform: fallback_view.transform, }
    Unchanged => ()
  }
  match patch.cursor {
    Override(c) => v = { ..v, cursor: Some(c), }
    Unset => v = { ..v, cursor: fallback_view.cursor, }
    Unchanged => ()
  }
  match patch.pointer_events {
    Override(pe) => v = { ..v, pointer_events: Some(pe), }
    Unset => v = { ..v, pointer_events: fallback_view.pointer_events, }
    Unchanged => ()
  }
  match patch.user_select {
    Override(us) => v = { ..v, user_select: us, }
    Unset => v = { ..v, user_select: fallback_view.user_select, }
    Unchanged => ()
  }
  match patch.scroll {
    Override(sc) => v = { ..v, scroll: sc, }
    Unset => v = { ..v, scroll: fallback_view.scroll, }
    Unchanged => ()
  }
  match patch.touch_action {
    Override(ta) => v = { ..v, touch_action: ta, }
    Unset => v = { ..v, touch_action: fallback_view.touch_action, }
    Unchanged => ()
  }
  match patch.tab_index {
    Override(ti) => v = { ..v, tab_index: Some(ti), }
    Unset => v = { ..v, tab_index: fallback_view.tab_index, }
    Unchanged => ()
  }
  match patch.text_color {
    Override(c) => t = { ..t, color: c, color_explicit: true, }
    Unset =>
      t = {
        ..t,
        color: fallback_text.color,
        color_explicit: fallback_text.color_explicit,
      }
    Unchanged => ()
  }
  match patch.font_size {
    Override(fs) => t = { ..t, font_size: fs, }
    Unset => t = { ..t, font_size: fallback_text.font_size, }
    Unchanged => ()
  }
  match patch.font_weight {
    Override(fw) => t = { ..t, font_weight: fw, }
    Unset => t = { ..t, font_weight: fallback_text.font_weight, }
    Unchanged => ()
  }
  match patch.font_family {
    Override(ff) => t = { ..t, font_family: Some(ff), }
    Unset => t = { ..t, font_family: fallback_text.font_family, }
    Unchanged => ()
  }
  match patch.italic {
    Override(it) => t = { ..t, italic: it, }
    Unset => t = { ..t, italic: fallback_text.italic, }
    Unchanged => ()
  }
  match patch.text_decoration {
    Override(td) => t = { ..t, text_decoration: td, }
    Unset => t = { ..t, text_decoration: fallback_text.text_decoration, }
    Unchanged => ()
  }
  (v, t)
}
