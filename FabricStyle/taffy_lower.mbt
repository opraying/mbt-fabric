///|
/// Lossless lowering from `@Tailwind.ResolvedStyle` + `StylePatch` layers into `@Taffy.LayoutStyle`.
/// Preserves `RowReverse`, `ColumnReverse`, `WrapReverse`, `Position::Static`, CSS Grid tracks,
/// `BoxSizing`, `AspectRatio`, logical start/end insets, and `%` dimensions.

///|
/// Convert a resolved Tailwind style + optional lowest-priority `base_patch` and highest-priority
/// `inline_patch` into a lossless `@Taffy.LayoutStyle`.
pub fn to_taffy_style(
  resolved : @Tailwind.ResolvedStyle,
  base_patch? : StylePatch,
  inline_patch? : StylePatch,
  default_row~ : Bool = false,
  rtl~ : Bool = false,
  viewport_w~ : Double = 1024.0,
  viewport_h~ : Double = 768.0,
  parent_space_x? : Double,
  parent_space_y? : Double,
) -> @Taffy.LayoutStyle {
  let effective_base = mask_base_patch_by_inline(base_patch, inline_patch)
  let mut st : @Taffy.LayoutStyle = {
    ..@Taffy.LayoutStyle::default(),
    flex_direction: if default_row {
      @Taffy.FlexDirection::Row
    } else {
      @Taffy.FlexDirection::Column
    },
    flex_shrink: 0.0,
    min_width: @Taffy.Dimension::length(0.0),
    min_height: @Taffy.Dimension::length(0.0),
    align_items: @Taffy.AlignItems::Stretch,
    writing_direction: if rtl {
      @Taffy.WritingDirection::Rtl
    } else {
      @Taffy.WritingDirection::Ltr
    },
  }
  // 1. Lowest-priority component base defaults (masked by inline `Unset`).
  match effective_base {
    Some(bp) => st = apply_layout_patch(st, bp, viewport_w, viewport_h)
    None => ()
  }
  // 2. Parent space-x/y-* margins (overridable by child classes/inline).
  match (parent_space_x, parent_space_y) {
    (Some(sx), Some(sy)) =>
      st = { ..st, margin: { ..st.margin, left: sx, top: sy, }, }
    (Some(sx), None) => st = { ..st, margin: { ..st.margin, left: sx, }, }
    (None, Some(sy)) => st = { ..st, margin: { ..st.margin, top: sy, }, }
    (None, None) => ()
  }
  // 3. Resolved Tailwind classes.
  match resolved.display {
    Some(d) => {
      st = { ..st, display: tw_display_to_taffy(d), }
      if (d == Flex || d == InlineFlex) && resolved.flex_direction is None {
        st = { ..st, flex_direction: @Taffy.FlexDirection::Row, }
      }
    }
    None => ()
  }
  match resolved.position {
    Some(p) => st = { ..st, position: tw_position_to_taffy(p), }
    None => ()
  }
  match resolved.box_sizing {
    Some(BorderBox) => st = { ..st, box_sizing: @Taffy.BoxSizing::BorderBox, }
    Some(ContentBox) => st = { ..st, box_sizing: @Taffy.BoxSizing::ContentBox, }
    None => ()
  }
  match resolved.flex_direction {
    Some(d) => st = { ..st, flex_direction: tw_flex_dir_to_taffy(d), }
    None => ()
  }
  match resolved.flex_wrap {
    Some(w) => st = { ..st, flex_wrap: tw_flex_wrap_to_taffy(w), }
    None => ()
  }
  match resolved.flex_grow {
    Some(g) => st = { ..st, flex_grow: g, }
    None => ()
  }
  match resolved.flex_shrink {
    Some(s) => st = { ..st, flex_shrink: s, }
    None => ()
  }
  match resolved.flex_basis {
    Some(b) =>
      st = {
        ..st,
        flex_basis: css_length_to_taffy_dim(b, viewport_w, viewport_h),
      }
    None => ()
  }
  match resolved.align_items {
    Some(a) => st = { ..st, align_items: tw_align_items_to_taffy(a), }
    None => ()
  }
  match resolved.align_self {
    Some(a) => st = { ..st, align_self: tw_align_self_to_taffy(a), }
    None => ()
  }
  match resolved.align_content {
    Some(a) => st = { ..st, align_content: tw_align_content_to_taffy(a), }
    None => ()
  }
  match resolved.justify_content {
    Some(j) => st = { ..st, justify_content: tw_justify_to_taffy(j), }
    None => ()
  }
  match resolved.width {
    Some(w) =>
      st = { ..st, width: css_length_to_taffy_dim(w, viewport_w, viewport_h), }
    None => ()
  }
  match resolved.height {
    Some(h) =>
      st = { ..st, height: css_length_to_taffy_dim(h, viewport_w, viewport_h), }
    None => ()
  }
  match resolved.min_width {
    Some(w) =>
      st = {
        ..st,
        min_width: css_length_to_taffy_dim(w, viewport_w, viewport_h),
      }
    None => ()
  }
  match resolved.max_width {
    Some(w) =>
      st = {
        ..st,
        max_width: css_length_to_taffy_dim(w, viewport_w, viewport_h),
      }
    None => ()
  }
  match resolved.min_height {
    Some(h) =>
      st = {
        ..st,
        min_height: css_length_to_taffy_dim(h, viewport_w, viewport_h),
      }
    None => ()
  }
  match resolved.max_height {
    Some(h) =>
      st = {
        ..st,
        max_height: css_length_to_taffy_dim(h, viewport_w, viewport_h),
      }
    None => ()
  }
  match resolved.aspect_ratio {
    Some(ar) => st = { ..st, aspect_ratio: Some(ar), }
    None => ()
  }
  // Padding (with logical start/end).
  let p_left_len = if rtl {
    match resolved.padding_end {
      Some(_) => resolved.padding_end
      None => resolved.padding_left
    }
  } else {
    match resolved.padding_start {
      Some(_) => resolved.padding_start
      None => resolved.padding_left
    }
  }
  let p_right_len = if rtl {
    match resolved.padding_start {
      Some(_) => resolved.padding_start
      None => resolved.padding_right
    }
  } else {
    match resolved.padding_end {
      Some(_) => resolved.padding_end
      None => resolved.padding_right
    }
  }
  let pad_has_pct = match
    (resolved.padding_top, p_right_len, resolved.padding_bottom, p_left_len) {
    (Some(Percent(_)), _, _, _)
    | (_, Some(Percent(_)), _, _)
    | (_, _, Some(Percent(_)), _)
    | (_, _, _, Some(Percent(_))) => true
    _ => false
  }
  st = {
    ..st,
    padding: {
      top: css_length_to_edge_px(resolved.padding_top, st.padding.top),
      right: css_length_to_edge_px(p_right_len, st.padding.right),
      bottom: css_length_to_edge_px(resolved.padding_bottom, st.padding.bottom),
      left: css_length_to_edge_px(p_left_len, st.padding.left),
    },
    padding_dim: if pad_has_pct {
      Some({
        top: css_length_to_edge_dim(
          resolved.padding_top,
          @Taffy.Dimension::length(st.padding.top),
        ),
        right: css_length_to_edge_dim(
          p_right_len,
          @Taffy.Dimension::length(st.padding.right),
        ),
        bottom: css_length_to_edge_dim(
          resolved.padding_bottom,
          @Taffy.Dimension::length(st.padding.bottom),
        ),
        left: css_length_to_edge_dim(
          p_left_len,
          @Taffy.Dimension::length(st.padding.left),
        ),
      })
    } else {
      st.padding_dim
    },
  }
  // Margin (with logical start/end and auto).
  let m_left_len = if rtl {
    match resolved.margin_end {
      Some(_) => resolved.margin_end
      None => resolved.margin_left
    }
  } else {
    match resolved.margin_start {
      Some(_) => resolved.margin_start
      None => resolved.margin_left
    }
  }
  let m_right_len = if rtl {
    match resolved.margin_start {
      Some(_) => resolved.margin_start
      None => resolved.margin_right
    }
  } else {
    match resolved.margin_end {
      Some(_) => resolved.margin_end
      None => resolved.margin_right
    }
  }
  st = {
    ..st,
    margin: {
      top: css_length_to_edge_px(resolved.margin_top, st.margin.top),
      right: css_length_to_edge_px(m_right_len, st.margin.right),
      bottom: css_length_to_edge_px(resolved.margin_bottom, st.margin.bottom),
      left: css_length_to_edge_px(m_left_len, st.margin.left),
    },
    margin_auto: {
      top: resolved.margin_top == Some(Auto),
      right: m_right_len == Some(Auto),
      bottom: resolved.margin_bottom == Some(Auto),
      left: m_left_len == Some(Auto),
    },
  }
  // Gaps.
  match resolved.row_gap {
    Some(Points(px)) => st = { ..st, row_gap: px, row_gap_dim: None, }
    Some(Percent(pct)) =>
      st = { ..st, row_gap_dim: Some(@Taffy.Dimension::percent(pct / 100.0)), }
    _ => ()
  }
  match resolved.column_gap {
    Some(Points(px)) => st = { ..st, column_gap: px, column_gap_dim: None, }
    Some(Percent(pct)) =>
      st = {
        ..st,
        column_gap_dim: Some(@Taffy.Dimension::percent(pct / 100.0)),
      }
    _ => ()
  }
  // Insets.
  let ins_left = if rtl {
    match resolved.inset_end {
      Some(_) => resolved.inset_end
      None => resolved.left
    }
  } else {
    match resolved.inset_start {
      Some(_) => resolved.inset_start
      None => resolved.left
    }
  }
  let ins_right = if rtl {
    match resolved.inset_start {
      Some(_) => resolved.inset_start
      None => resolved.right
    }
  } else {
    match resolved.inset_end {
      Some(_) => resolved.inset_end
      None => resolved.right
    }
  }
  st = {
    ..st,
    inset: {
      top: match resolved.top {
        Some(v) => css_length_to_taffy_dim(v, viewport_w, viewport_h)
        None => st.inset.top
      },
      right: match ins_right {
        Some(v) => css_length_to_taffy_dim(v, viewport_w, viewport_h)
        None => st.inset.right
      },
      bottom: match resolved.bottom {
        Some(v) => css_length_to_taffy_dim(v, viewport_w, viewport_h)
        None => st.inset.bottom
      },
      left: match ins_left {
        Some(v) => css_length_to_taffy_dim(v, viewport_w, viewport_h)
        None => st.inset.left
      },
    },
  }
  // Border box thickness.
  match resolved.border_sides {
    Some(bs) =>
      st = {
        ..st,
        border: {
          top: bs.top_width,
          right: bs.right_width,
          bottom: bs.bottom_width,
          left: bs.left_width,
        },
      }
    None =>
      if resolved.border_width > 0.0 {
        st = { ..st, border: @Taffy.Edges::all(resolved.border_width), }
      }
  }
  // Grid tracks & placement.
  match resolved.grid_col_tracks {
    Some(tracks) => {
      let arr : Array[@Taffy.GridTrackSize] = []
      for t in tracks {
        arr.push(tw_track_to_taffy(t))
      }
      st = { ..st, grid_template_columns: arr, }
    }
    None =>
      match resolved.grid_cols {
        Some(n) if n > 0 => {
          let arr : Array[@Taffy.GridTrackSize] = []
          for _ in 0..<n {
            arr.push(@Taffy.GridTrackSize::fr(1.0))
          }
          st = { ..st, grid_template_columns: arr, }
        }
        _ => ()
      }
  }
  match resolved.grid_row_tracks {
    Some(tracks) => {
      let arr : Array[@Taffy.GridTrackSize] = []
      for t in tracks {
        arr.push(tw_track_to_taffy(t))
      }
      st = { ..st, grid_template_rows: arr, }
    }
    None =>
      match resolved.grid_rows {
        Some(n) if n > 0 => {
          let arr : Array[@Taffy.GridTrackSize] = []
          for _ in 0..<n {
            arr.push(@Taffy.GridTrackSize::fr(1.0))
          }
          st = { ..st, grid_template_rows: arr, }
        }
        _ => ()
      }
  }
  match resolved.grid_auto_flow {
    Some(f) => st = { ..st, grid_auto_flow: tw_grid_flow_to_taffy(f), }
    None => ()
  }
  match resolved.grid_col_start {
    Some(n) => st = { ..st, grid_column_start: @Taffy.GridLine::line(n), }
    None => ()
  }
  match resolved.grid_col_end {
    Some(n) => st = { ..st, grid_column_end: @Taffy.GridLine::line(n), }
    None =>
      match resolved.col_span {
        Some(span) if span > 0 =>
          st = { ..st, grid_column_end: @Taffy.GridLine::span(span), }
        _ => ()
      }
  }
  match resolved.grid_row_start {
    Some(n) => st = { ..st, grid_row_start: @Taffy.GridLine::line(n), }
    None => ()
  }
  match resolved.grid_row_end {
    Some(n) => st = { ..st, grid_row_end: @Taffy.GridLine::line(n), }
    None =>
      match resolved.row_span {
        Some(span) if span > 0 =>
          st = { ..st, grid_row_end: @Taffy.GridLine::span(span), }
        _ => ()
      }
  }
  // Overflow & stacking.
  match resolved.overflow_x {
    Some(o) => st = { ..st, overflow_x: tw_overflow_to_taffy(o), }
    None =>
      if resolved.overflow_hidden {
        st = { ..st, overflow_x: @Taffy.LayoutOverflow::Hidden, }
      }
  }
  match resolved.overflow_y {
    Some(o) => st = { ..st, overflow_y: tw_overflow_to_taffy(o), }
    None =>
      if resolved.overflow_hidden {
        st = { ..st, overflow_y: @Taffy.LayoutOverflow::Hidden, }
      }
  }
  st = {
    ..st,
    z_index: resolved.z_index,
    opacity: resolved.opacity,
    has_transform: !resolved.transforms.is_empty(),
    has_filter: resolved.filter is Some(_) ||
    resolved.backdrop_filter is Some(_),
  }
  // 4. Highest-priority inline overrides.
  match inline_patch {
    Some(ip) => st = apply_layout_patch(st, ip, viewport_w, viewport_h)
    None => ()
  }
  st
}
