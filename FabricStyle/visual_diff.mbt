///|
/// Reset-safe visual patch computed by `diff_visuals(prev, next)`.
#derive(Eq, @debug.Debug)
pub(all) struct VisualPatch {
  chrome_mode : PatchVal[ChromeMode]
  background : PatchVal[@TailwindTokens.RgbaColor]
  border_sides : PatchVal[@TailwindTokens.BorderSides?]
  corner_radii : PatchVal[@TailwindTokens.CornerRadiiSpec?]
  outline : PatchVal[@TailwindTokens.OutlineSpec?]
  shadows : PatchVal[Array[@TailwindTokens.BoxShadowSpec]]
  gradient : PatchVal[@TailwindTokens.GradientSpec?]
  filter : PatchVal[@TailwindTokens.FilterSpec?]
  backdrop_filter : PatchVal[@TailwindTokens.FilterSpec?]
  opacity : PatchVal[Double]
  transform : PatchVal[Transform2D]
  clips : PatchVal[Bool]
  hidden : PatchVal[Bool]
  cursor : PatchVal[CursorMode?]
  pointer_events : PatchVal[PointerEventsMode?]
  user_select : PatchVal[UserSelectMode]
  scroll : PatchVal[ScrollStyleSpec]
  touch_action : PatchVal[TouchActionSpec]
  tab_index : PatchVal[Int32?]
  text_color : PatchVal[@TailwindTokens.RgbaColor]
  font_size : PatchVal[Double]
  font_weight : PatchVal[Int32]
  font_family : PatchVal[String?]
  italic : PatchVal[Bool]
  line_height : PatchVal[Double]
  letter_spacing : PatchVal[Double]
  text_align : PatchVal[Int32]
  max_lines : PatchVal[Int32]
  text_decoration : PatchVal[Int32]
  placeholder_color : PatchVal[@TailwindTokens.RgbaColor?]
  system : PatchVal[SystemWidgetVisuals?]
}

///|
fn[T : Eq] diff_field(prev : T?, next : T, changed : Ref[Bool]) -> PatchVal[T] {
  match prev {
    Some(p) if p == next => Keep
    _ => {
      changed.val = true
      Set(next)
    }
  }
}

///|
/// Compute a reset-safe `VisualPatch` between `prev` and `next`, returning `(patch, any_changed)`.
pub fn diff_visuals(
  prev : NodeVisuals?,
  next : NodeVisuals,
) -> (VisualPatch, Bool) {
  let changed : Ref[Bool] = { val: false, }
  let pv = match prev {
    Some(p) => Some(p.view)
    None => None
  }
  let pt = match prev {
    Some(p) => Some(p.text)
    None => None
  }
  let patch : VisualPatch = {
    chrome_mode: diff_field(
      prev.map(fn(p) { p.chrome_mode }),
      next.chrome_mode,
      changed,
    ),
    background: diff_field(
      pv.map(fn(v) { v.background }),
      next.view.background,
      changed,
    ),
    border_sides: diff_field(
      pv.map(fn(v) { v.border_sides }),
      next.view.border_sides,
      changed,
    ),
    corner_radii: diff_field(
      pv.map(fn(v) { v.corner_radii }),
      next.view.corner_radii,
      changed,
    ),
    outline: diff_field(pv.map(fn(v) { v.outline }), next.view.outline, changed),
    shadows: diff_field(pv.map(fn(v) { v.shadows }), next.view.shadows, changed),
    gradient: diff_field(
      pv.map(fn(v) { v.gradient }),
      next.view.gradient,
      changed,
    ),
    filter: diff_field(pv.map(fn(v) { v.filter }), next.view.filter, changed),
    backdrop_filter: diff_field(
      pv.map(fn(v) { v.backdrop_filter }),
      next.view.backdrop_filter,
      changed,
    ),
    opacity: diff_field(pv.map(fn(v) { v.opacity }), next.view.opacity, changed),
    transform: diff_field(
      pv.map(fn(v) { v.transform }),
      next.view.transform,
      changed,
    ),
    clips: diff_field(pv.map(fn(v) { v.clips }), next.view.clips, changed),
    hidden: diff_field(pv.map(fn(v) { v.hidden }), next.view.hidden, changed),
    cursor: diff_field(pv.map(fn(v) { v.cursor }), next.view.cursor, changed),
    pointer_events: diff_field(
      pv.map(fn(v) { v.pointer_events }),
      next.view.pointer_events,
      changed,
    ),
    user_select: diff_field(
      pv.map(fn(v) { v.user_select }),
      next.view.user_select,
      changed,
    ),
    scroll: diff_field(pv.map(fn(v) { v.scroll }), next.view.scroll, changed),
    touch_action: diff_field(
      pv.map(fn(v) { v.touch_action }),
      next.view.touch_action,
      changed,
    ),
    tab_index: diff_field(
      pv.map(fn(v) { v.tab_index }),
      next.view.tab_index,
      changed,
    ),
    text_color: diff_field(pt.map(fn(t) { t.color }), next.text.color, changed),
    font_size: diff_field(
      pt.map(fn(t) { t.font_size }),
      next.text.font_size,
      changed,
    ),
    font_weight: diff_field(
      pt.map(fn(t) { t.font_weight }),
      next.text.font_weight,
      changed,
    ),
    font_family: diff_field(
      pt.map(fn(t) { t.font_family }),
      next.text.font_family,
      changed,
    ),
    italic: diff_field(pt.map(fn(t) { t.italic }), next.text.italic, changed),
    line_height: diff_field(
      pt.map(fn(t) { t.line_height }),
      next.text.line_height,
      changed,
    ),
    letter_spacing: diff_field(
      pt.map(fn(t) { t.letter_spacing }),
      next.text.letter_spacing,
      changed,
    ),
    text_align: diff_field(
      pt.map(fn(t) { t.text_align }),
      next.text.text_align,
      changed,
    ),
    max_lines: diff_field(
      pt.map(fn(t) { t.max_lines }),
      next.text.max_lines,
      changed,
    ),
    text_decoration: diff_field(
      pt.map(fn(t) { t.text_decoration }),
      next.text.text_decoration,
      changed,
    ),
    placeholder_color: diff_field(
      pt.map(fn(t) { t.placeholder_color }),
      next.text.placeholder_color,
      changed,
    ),
    system: diff_field(prev.map(fn(p) { p.system }), next.system, changed),
  }
  (patch, changed.val)
}
