///|
/// Reset-safe conversion from `FabricStyle::{NodeVisuals, VisualPatch}` to
/// `ToolkitDriver::ViewPropsPatch` (including dual-mode System chrome projection).

///|
/// Convert `@TailwindTokens.RgbaColor` into normalized `[0.0, 1.0]` `ColorRGBA`.
pub fn rgba_to_color_rgba(c : @TailwindTokens.RgbaColor) -> ColorRGBA {
  {
    r: c.r().to_double() / 255.0,
    g: c.g().to_double() / 255.0,
    b: c.b().to_double() / 255.0,
    a: c.a().to_double() / 255.0,
  }
}

///|
/// Convert a packed `0xRRGGBBAA` `UInt32` color into normalized `ColorRGBA`.
pub fn rgba_u32_to_color_rgba(rgba : UInt32) -> ColorRGBA {
  {
    r: ((rgba >> 24) & 0xFFU).reinterpret_as_int().to_double() / 255.0,
    g: ((rgba >> 16) & 0xFFU).reinterpret_as_int().to_double() / 255.0,
    b: ((rgba >> 8) & 0xFFU).reinterpret_as_int().to_double() / 255.0,
    a: (rgba & 0xFFU).reinterpret_as_int().to_double() / 255.0,
  }
}

///|
/// Convert normalized `[0.0, 1.0]` `ColorRGBA` into `@TailwindTokens.RgbaColor`.
pub fn color_rgba_to_rgba(c : ColorRGBA) -> @TailwindTokens.RgbaColor {
  let clamp_u8 = fn(v : Double) -> Int32 {
    let n = (v * 255.0).round().to_int()
    if n < 0 {
      0
    } else if n > 255 {
      255
    } else {
      n
    }
  }
  @TailwindTokens.RgbaColor::rgba(
    clamp_u8(c.r),
    clamp_u8(c.g),
    clamp_u8(c.b),
    a=clamp_u8(c.a),
  )
}

///|
fn border_line_code(s : @TailwindTokens.BorderLineStyle) -> Int32 {
  match s {
    Solid => 0
    Dashed => 1
    Dotted => 2
    Double => 3
    None => 4
  }
}

///|
fn control_size_code(cs : @FabricStyle.ControlSize) -> Int32 {
  match cs {
    Regular => 0
    Small => 1
    Mini => 2
    Large => 3
  }
}

///|
fn system_bezel_code(b : @FabricStyle.SystemButtonBezel) -> Int32 {
  match b {
    Push => 1
    Glass => 2
    Toolbar => 3
    Capsule => 4
    AccentPush => 6
    Borderless => 8
    DestructivePush => 9
  }
}

///|
/// Convert a diffed `@FabricStyle.VisualPatch` into a reset-safe `ViewPropsPatch` for
/// `ToolkitDriver::patch_node_props`, returning `(view_patch, any_changed)`.
/// Clearing any visual property (e.g. background, border, shadow, ring, gradient, blur,
/// cursor) emits explicit zero/reset values whenever `prev` had it set.
pub fn visual_patch_to_view_props(
  prev : @FabricStyle.NodeVisuals?,
  next : @FabricStyle.NodeVisuals,
  patch : @FabricStyle.VisualPatch,
) -> (ViewPropsPatch, Bool) {
  let zero_rgba : ColorRGBA = { r: 0.0, g: 0.0, b: 0.0, a: 0.0, }
  let mut out = ViewPropsPatch::empty()
  let mut changed = false
  match patch.background {
    Set(bg) =>
      if bg.a() > 0 || prev is Some(_) {
        out = { ..out, background: Some(rgba_to_color_rgba(bg)), }
        changed = true
      }
    Keep => ()
  }
  match patch.border_sides {
    Set(Some(bs)) => {
      let max_w = bs.top_width
        .max(bs.right_width)
        .max(bs.bottom_width)
        .max(bs.left_width)
      out = {
        ..out,
        border_width: Some(max_w),
        border_color: Some(rgba_u32_to_color_rgba(bs.top_color)),
        border_widths: Some(
          (bs.top_width, bs.right_width, bs.bottom_width, bs.left_width),
        ),
        border_colors: Some(
          (
            rgba_u32_to_color_rgba(bs.top_color),
            rgba_u32_to_color_rgba(bs.right_color),
            rgba_u32_to_color_rgba(bs.bottom_color),
            rgba_u32_to_color_rgba(bs.left_color),
          ),
        ),
        border_style: Some(border_line_code(bs.style)),
      }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.view.border_sides is Some(_) => {
          out = {
            ..out,
            border_width: Some(0.0),
            border_color: Some(zero_rgba),
            border_widths: Some((0.0, 0.0, 0.0, 0.0)),
            border_colors: Some((zero_rgba, zero_rgba, zero_rgba, zero_rgba)),
            border_style: Some(0),
          }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.corner_radii {
    Set(Some(cr)) => {
      let max_r = cr.tl.max(cr.tr).max(cr.br).max(cr.bl)
      out = {
        ..out,
        corner_radius: Some(max_r),
        corner_radii: Some((cr.tl, cr.tr, cr.br, cr.bl)),
        corner_continuous: Some(
          cr.curve == @TailwindTokens.CornerCurve::Continuous,
        ),
      }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.view.corner_radii is Some(_) => {
          out = {
            ..out,
            corner_radius: Some(0.0),
            corner_radii: Some((0.0, 0.0, 0.0, 0.0)),
            corner_continuous: Some(false),
          }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  let shadows_or_outline_dirty = match (patch.shadows, patch.outline) {
    (Keep, Keep) => false
    _ => true
  }
  if shadows_or_outline_dirty {
    let mut emitted_ring = false
    let mut emitted_shadow = false
    for sh in next.view.shadows {
      if !emitted_ring &&
        sh.dx == 0.0 &&
        sh.dy == 0.0 &&
        sh.blur == 0.0 &&
        sh.spread > 0.0 {
        out = {
          ..out,
          ring: Some(
            (
              sh.spread,
              0.0,
              rgba_u32_to_color_rgba(sh.color),
              { r: 1.0, g: 1.0, b: 1.0, a: 1.0, },
              sh.inset,
            ),
          ),
        }
        emitted_ring = true
        changed = true
      } else if !emitted_shadow {
        out = {
          ..out,
          shadow: Some(
            (
              sh.dx,
              sh.dy,
              sh.blur,
              sh.spread,
              rgba_u32_to_color_rgba(sh.color),
              sh.inset,
            ),
          ),
        }
        emitted_shadow = true
        changed = true
      }
    }
    match next.view.outline {
      Some(ol) if ol.is_visible() => {
        out = {
          ..out,
          ring: Some(
            (
              ol.width,
              ol.offset,
              rgba_u32_to_color_rgba(ol.color),
              { r: 1.0, g: 1.0, b: 1.0, a: 1.0, },
              false,
            ),
          ),
        }
        emitted_ring = true
        changed = true
      }
      _ => ()
    }
    if !emitted_shadow {
      match prev {
        Some(p) if !p.view.shadows.is_empty() => {
          out = { ..out, shadow: Some((0.0, 0.0, 0.0, 0.0, zero_rgba, false)), }
          changed = true
        }
        _ => ()
      }
    }
    if !emitted_ring {
      match prev {
        Some(p) if p.view.outline is Some(_) || !p.view.shadows.is_empty() => {
          out = { ..out, ring: Some((0.0, 0.0, zero_rgba, zero_rgba, false)), }
          changed = true
        }
        _ => ()
      }
    }
  }
  match patch.gradient {
    Set(Some(g)) if g.stops.length() >= 2 => {
      let (gtype, gdir) = match g.kind {
        Linear(deg) | LinearIn(deg, _) => (1, 256 + deg.round().to_int())
        Radial | RadialCustom(_) => (2, 0)
        Conic => (3, 256)
        ConicFrom(deg, _) => (3, 256 + deg.round().to_int())
      }
      let from_c = rgba_u32_to_color_rgba(g.stops[0].color)
      let to_c = rgba_u32_to_color_rgba(g.stops[g.stops.length() - 1].color)
      let (via_opt, via_pos) = if g.stops.length() >= 3 {
        (Some(rgba_u32_to_color_rgba(g.stops[1].color)), g.stops[1].position)
      } else {
        (None, 0.5)
      }
      out = {
        ..out,
        gradient: Some((gtype, gdir, from_c, via_opt, via_pos, to_c)),
      }
      changed = true
    }
    Set(_) =>
      match prev {
        Some(p) if p.view.gradient is Some(_) => {
          out = {
            ..out,
            gradient: Some((0, 0, zero_rgba, None, 0.5, zero_rgba)),
          }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.backdrop_filter {
    Set(Some(f)) =>
      match f.blur_px {
        Some(blur) if blur > 0.0 => {
          out = { ..out, backdrop_blur: Some(blur), }
          changed = true
        }
        _ =>
          match prev {
            Some(p) =>
              match p.view.backdrop_filter {
                Some(pf) if pf.blur_px is Some(_) => {
                  out = { ..out, backdrop_blur: Some(0.0), }
                  changed = true
                }
                _ => ()
              }
            None => ()
          }
      }
    Set(None) =>
      match prev {
        Some(p) =>
          match p.view.backdrop_filter {
            Some(pf) if pf.blur_px is Some(_) => {
              out = { ..out, backdrop_blur: Some(0.0), }
              changed = true
            }
            _ => ()
          }
        None => ()
      }
    Keep => ()
  }
  match patch.clips {
    Set(c) =>
      if c || prev is Some(_) {
        out = { ..out, clips: Some(c), }
        changed = true
      }
    Keep => ()
  }
  match patch.hidden {
    Set(h) =>
      if h || prev is Some(_) {
        out = { ..out, hidden: Some(h), }
        changed = true
      }
    Keep => ()
  }
  match patch.cursor {
    Set(Some(cur)) => {
      out = { ..out, cursor: Some(cur.to_code()), }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.view.cursor is Some(_) => {
          out = { ..out, cursor: Some(0), }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.pointer_events {
    Set(Some(mode)) => {
      out = { ..out, pointer_events: Some(mode), }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.view.pointer_events is Some(_) => {
          out = { ..out, pointer_events: Some(Auto), }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.user_select {
    Set(Default) =>
      match prev {
        Some(p) if p.view.user_select != Default => {
          out = { ..out, user_select: Some(Default), }
          changed = true
        }
        _ => ()
      }
    Set(mode) => {
      out = { ..out, user_select: Some(mode), }
      changed = true
    }
    Keep => ()
  }
  match patch.scroll {
    Set(spec) =>
      if spec.is_specified() {
        out = { ..out, scroll: Some(spec), }
        changed = true
      } else {
        match prev {
          Some(p) if p.view.scroll.is_specified() => {
            out = { ..out, scroll: Some(spec), }
            changed = true
          }
          _ => ()
        }
      }
    Keep => ()
  }
  match patch.touch_action {
    Set(spec) =>
      if spec.is_specified() {
        out = { ..out, touch_action: Some(spec), }
        changed = true
      } else {
        match prev {
          Some(p) if p.view.touch_action.is_specified() => {
            out = { ..out, touch_action: Some(spec), }
            changed = true
          }
          _ => ()
        }
      }
    Keep => ()
  }
  match patch.tab_index {
    Set(Some(ti)) => {
      out = { ..out, focusable: Some(pack_focusable_patch(true, ti)), }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.view.tab_index is Some(_) => {
          out = { ..out, focusable: Some(0), }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.text_color {
    Set(tc) =>
      if next.text.color_explicit || prev is Some(_) {
        out = { ..out, text_color: Some(rgba_to_color_rgba(tc)), }
        changed = true
      }
    Keep => ()
  }
  match patch.font_size {
    Set(fs) =>
      if prev is Some(_) || fs != 14.0 {
        out = { ..out, font_size: Some(fs), }
        changed = true
      }
    Keep => ()
  }
  match patch.font_weight {
    Set(fw) =>
      if prev is Some(_) || fw != 400 {
        out = { ..out, font_weight: Some(fw), }
        changed = true
      }
    Keep => ()
  }
  match patch.font_family {
    Set(Some(ff)) => {
      out = { ..out, font_family: Some(ff), }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.text.font_family is Some(_) => {
          out = { ..out, font_family: Some(""), }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.italic {
    Set(it) =>
      if it || prev is Some(_) {
        out = { ..out, italic: Some(it), }
        changed = true
      }
    Keep => ()
  }
  match patch.line_height {
    Set(lh) =>
      if lh > 0.0 || prev is Some(_) {
        out = { ..out, line_height: Some(lh), }
        changed = true
      }
    Keep => ()
  }
  match patch.letter_spacing {
    Set(ls) =>
      if ls != 0.0 || prev is Some(_) {
        out = { ..out, letter_spacing: Some(ls), }
        changed = true
      }
    Keep => ()
  }
  match patch.text_align {
    Set(ta) =>
      if ta != 0 || prev is Some(_) {
        out = { ..out, text_align: Some(ta), }
        changed = true
      }
    Keep => ()
  }
  match patch.max_lines {
    Set(ml) =>
      if ml != 0 || prev is Some(_) {
        out = { ..out, max_lines: Some(ml), }
        changed = true
      }
    Keep => ()
  }
  match patch.text_decoration {
    Set(td) =>
      if td != 0 || prev is Some(_) {
        out = { ..out, text_decoration: Some(td), }
        changed = true
      }
    Keep => ()
  }
  match patch.placeholder_color {
    Set(Some(pc)) => {
      out = { ..out, placeholder_color: Some(rgba_to_color_rgba(pc)), }
      changed = true
    }
    Set(None) =>
      match prev {
        Some(p) if p.text.placeholder_color is Some(_) => {
          out = { ..out, placeholder_color: Some(zero_rgba), }
          changed = true
        }
        _ => ()
      }
    Keep => ()
  }
  match patch.system {
    Set(Some(sys)) => {
      let bezel_code : Int32? = match sys.kind {
        Button(b) => Some(system_bezel_code(b))
        _ => None
      }
      out = {
        ..out,
        background: Some(zero_rgba),
        border_width: Some(0.0),
        border_widths: Some((0.0, 0.0, 0.0, 0.0)),
        shadow: Some((0.0, 0.0, 0.0, 0.0, zero_rgba, false)),
        native_bezel: bezel_code,
        native_control_size: Some(control_size_code(sys.control_size)),
        native_tint: sys.tint_color.map(rgba_to_color_rgba),
      }
      changed = true
    }
    _ => ()
  }
  (out, changed)
}
