///|
/// Layout conversion helpers and `StylePatch` lowering for `@Taffy.LayoutStyle`.

///|
fn css_length_to_taffy_dim(
  len : @TailwindTokens.CssLength,
  viewport_w : Double,
  viewport_h : Double,
) -> @Taffy.Dimension {
  match len {
    Auto | None_ | Raw(_) => @Taffy.Dimension::auto()
    Points(px) => @Taffy.Dimension::length(px)
    Percent(pct) => @Taffy.Dimension::percent(pct / 100.0)
    Ch(v) => @Taffy.Dimension::length(v * 8.0)
    Screen | Svw | Lvw | Dvw => @Taffy.Dimension::length(viewport_w)
    Svh | Lvh | Dvh => @Taffy.Dimension::length(viewport_h)
    MinContent => @Taffy.Dimension::min_content()
    MaxContent => @Taffy.Dimension::max_content()
    FitContent => @Taffy.Dimension::fit_content_keyword()
  }
}

///|
fn css_length_to_edge_px(
  len : @TailwindTokens.CssLength?,
  fallback : Double,
) -> Double {
  match len {
    Some(Points(px)) => px
    Some(Ch(v)) => v * 8.0
    _ => fallback
  }
}

///|
fn css_length_to_edge_dim(
  len : @TailwindTokens.CssLength?,
  fallback : @Taffy.Dimension,
) -> @Taffy.Dimension {
  match len {
    Some(Points(px)) => @Taffy.Dimension::length(px)
    Some(Percent(pct)) => @Taffy.Dimension::percent(pct / 100.0)
    Some(Ch(v)) => @Taffy.Dimension::length(v * 8.0)
    Some(Auto) => @Taffy.Dimension::auto()
    _ => fallback
  }
}

///|
fn tw_display_to_taffy(d : @TailwindTokens.Display) -> @Taffy.LayoutDisplay {
  match d {
    NoneDisplay => @Taffy.LayoutDisplay::DisplayNone
    Flex | InlineFlex => @Taffy.LayoutDisplay::Flex
    Grid | InlineGrid => @Taffy.LayoutDisplay::Grid
    Block | Inline | InlineBlock => @Taffy.LayoutDisplay::Block
    FlowRoot => @Taffy.LayoutDisplay::FlowRoot
    Table => @Taffy.LayoutDisplay::Table
    TableRow => @Taffy.LayoutDisplay::TableRow
    TableCell => @Taffy.LayoutDisplay::TableCell
    Contents => @Taffy.LayoutDisplay::Flex
  }
}

///|
fn tw_position_to_taffy(p : @TailwindTokens.Position) -> @Taffy.Position {
  match p {
    Static => @Taffy.Position::Static
    Relative => @Taffy.Position::Relative
    Absolute => @Taffy.Position::Absolute
    Fixed => @Taffy.Position::Fixed
    Sticky => @Taffy.Position::Sticky
  }
}

///|
fn tw_flex_dir_to_taffy(
  d : @TailwindTokens.FlexDirection,
) -> @Taffy.FlexDirection {
  match d {
    Row => @Taffy.FlexDirection::Row
    RowReverse => @Taffy.FlexDirection::RowReverse
    Column => @Taffy.FlexDirection::Column
    ColumnReverse => @Taffy.FlexDirection::ColumnReverse
  }
}

///|
fn tw_flex_wrap_to_taffy(w : @TailwindTokens.FlexWrap) -> @Taffy.FlexWrap {
  match w {
    NoWrap => @Taffy.FlexWrap::NoWrap
    Wrap => @Taffy.FlexWrap::Wrap
    WrapReverse => @Taffy.FlexWrap::WrapReverse
  }
}

///|
fn tw_align_items_to_taffy(a : @TailwindTokens.AlignItems) -> @Taffy.AlignItems {
  match a {
    FlexStart => @Taffy.AlignItems::FlexStart
    Center => @Taffy.AlignItems::Center
    FlexEnd => @Taffy.AlignItems::FlexEnd
    Stretch => @Taffy.AlignItems::Stretch
    Baseline => @Taffy.AlignItems::Baseline
  }
}

///|
fn tw_align_self_to_taffy(a : @TailwindTokens.AlignSelf) -> @Taffy.AlignItems? {
  match a {
    Auto => None
    FlexStart => Some(@Taffy.AlignItems::FlexStart)
    Center => Some(@Taffy.AlignItems::Center)
    FlexEnd => Some(@Taffy.AlignItems::FlexEnd)
    Stretch => Some(@Taffy.AlignItems::Stretch)
    Baseline => Some(@Taffy.AlignItems::Baseline)
  }
}

///|
fn tw_align_content_to_taffy(
  a : @TailwindTokens.AlignContent,
) -> @Taffy.AlignContent {
  match a {
    FlexStart => @Taffy.AlignContent::FlexStart
    Center => @Taffy.AlignContent::Center
    FlexEnd => @Taffy.AlignContent::FlexEnd
    SpaceBetween => @Taffy.AlignContent::SpaceBetween
    SpaceAround => @Taffy.AlignContent::SpaceAround
    SpaceEvenly => @Taffy.AlignContent::SpaceEvenly
    Stretch => @Taffy.AlignContent::Stretch
  }
}

///|
fn tw_justify_to_taffy(
  j : @TailwindTokens.JustifyContent,
) -> @Taffy.AlignContent {
  match j {
    FlexStart => @Taffy.AlignContent::FlexStart
    Center => @Taffy.AlignContent::Center
    FlexEnd => @Taffy.AlignContent::FlexEnd
    SpaceBetween => @Taffy.AlignContent::SpaceBetween
    SpaceAround => @Taffy.AlignContent::SpaceAround
    SpaceEvenly => @Taffy.AlignContent::SpaceEvenly
    Stretch => @Taffy.AlignContent::Stretch
    Normal => @Taffy.AlignContent::Normal
  }
}

///|
fn tw_overflow_to_taffy(
  o : @TailwindTokens.OverflowMode,
) -> @Taffy.LayoutOverflow {
  match o {
    Visible => @Taffy.LayoutOverflow::Visible
    Hidden => @Taffy.LayoutOverflow::Hidden
    Clip => @Taffy.LayoutOverflow::Clip
    Scroll | Auto => @Taffy.LayoutOverflow::Scroll
  }
}

///|
fn tw_track_to_taffy(t : @TailwindTokens.GridTrackSpec) -> @Taffy.GridTrackSize {
  match t {
    Fr(v) => @Taffy.GridTrackSize::fr(v)
    Px(v) => @Taffy.GridTrackSize::length(v)
    Percent(p) => @Taffy.GridTrackSize::percent(p / 100.0)
    Auto => @Taffy.GridTrackSize::auto()
  }
}

///|
fn tw_grid_flow_to_taffy(
  f : @TailwindTokens.GridAutoFlowSpec,
) -> @Taffy.GridAutoFlow {
  match f {
    Row => @Taffy.GridAutoFlow::Row
    Column => @Taffy.GridAutoFlow::Column
    RowDense => @Taffy.GridAutoFlow::RowDense
    ColumnDense => @Taffy.GridAutoFlow::ColumnDense
  }
}

///|
fn apply_layout_patch(
  style : @Taffy.LayoutStyle,
  patch : StylePatch,
  viewport_w : Double,
  viewport_h : Double,
  fallback~ : @Taffy.LayoutStyle = style,
) -> @Taffy.LayoutStyle {
  let mut st = style
  match patch.width {
    Override(l) =>
      st = { ..st, width: css_length_to_taffy_dim(l, viewport_w, viewport_h), }
    Unset => st = { ..st, width: fallback.width, }
    Unchanged => ()
  }
  match patch.height {
    Override(l) =>
      st = { ..st, height: css_length_to_taffy_dim(l, viewport_w, viewport_h), }
    Unset => st = { ..st, height: fallback.height, }
    Unchanged => ()
  }
  match patch.min_width {
    Override(l) =>
      st = {
        ..st,
        min_width: css_length_to_taffy_dim(l, viewport_w, viewport_h),
      }
    Unset => st = { ..st, min_width: fallback.min_width, }
    Unchanged => ()
  }
  match patch.max_width {
    Override(l) =>
      st = {
        ..st,
        max_width: css_length_to_taffy_dim(l, viewport_w, viewport_h),
      }
    Unset => st = { ..st, max_width: fallback.max_width, }
    Unchanged => ()
  }
  match patch.min_height {
    Override(l) =>
      st = {
        ..st,
        min_height: css_length_to_taffy_dim(l, viewport_w, viewport_h),
      }
    Unset => st = { ..st, min_height: fallback.min_height, }
    Unchanged => ()
  }
  match patch.max_height {
    Override(l) =>
      st = {
        ..st,
        max_height: css_length_to_taffy_dim(l, viewport_w, viewport_h),
      }
    Unset => st = { ..st, max_height: fallback.max_height, }
    Unchanged => ()
  }
  match patch.padding {
    Override(e) => st = { ..st, padding: e, padding_dim: None, }
    Unset =>
      st = {
        ..st,
        padding: fallback.padding,
        padding_dim: fallback.padding_dim,
      }
    Unchanged => ()
  }
  match patch.margin {
    Override(e) => st = { ..st, margin: e, margin_dim: None, }
    Unset =>
      st = { ..st, margin: fallback.margin, margin_dim: fallback.margin_dim, }
    Unchanged => ()
  }
  match patch.gap_row {
    Override(v) => st = { ..st, row_gap: v, row_gap_dim: None, }
    Unset =>
      st = {
        ..st,
        row_gap: fallback.row_gap,
        row_gap_dim: fallback.row_gap_dim,
      }
    Unchanged => ()
  }
  match patch.gap_col {
    Override(v) => st = { ..st, column_gap: v, column_gap_dim: None, }
    Unset =>
      st = {
        ..st,
        column_gap: fallback.column_gap,
        column_gap_dim: fallback.column_gap_dim,
      }
    Unchanged => ()
  }
  match patch.flex_direction {
    Override(d) => st = { ..st, flex_direction: tw_flex_dir_to_taffy(d), }
    Unset => st = { ..st, flex_direction: fallback.flex_direction, }
    Unchanged => ()
  }
  match patch.flex_grow {
    Override(g) => st = { ..st, flex_grow: g, }
    Unset => st = { ..st, flex_grow: fallback.flex_grow, }
    Unchanged => ()
  }
  match patch.flex_shrink {
    Override(s) => st = { ..st, flex_shrink: s, }
    Unset => st = { ..st, flex_shrink: fallback.flex_shrink, }
    Unchanged => ()
  }
  match patch.align_items {
    Override(a) => st = { ..st, align_items: tw_align_items_to_taffy(a), }
    Unset => st = { ..st, align_items: fallback.align_items, }
    Unchanged => ()
  }
  match patch.justify_content {
    Override(j) => st = { ..st, justify_content: tw_justify_to_taffy(j), }
    Unset => st = { ..st, justify_content: fallback.justify_content, }
    Unchanged => ()
  }
  match patch.flex_wrap {
    Override(w) => st = { ..st, flex_wrap: tw_flex_wrap_to_taffy(w), }
    Unset => st = { ..st, flex_wrap: fallback.flex_wrap, }
    Unchanged => ()
  }
  st
}
