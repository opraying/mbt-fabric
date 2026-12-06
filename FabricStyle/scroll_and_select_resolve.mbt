///|
/// Cascade extraction of `UserSelectMode` and `ScrollStyleSpec` from compiled
/// `@Tailwind.CompiledClassList` rules plus thin `StyleEngine` query helpers.

///|
fn parse_css_double_opt(s : StringView) -> Double? {
  let trimmed = s.trim()
  if trimmed.is_empty() {
    return None
  }
  Some(@string.parse_double(trimmed)) catch {
    _ => None
  }
}

///|
fn parse_css_px_value(raw : StringView) -> Double? {
  let s = raw.trim()
  if s.is_empty() {
    return None
  }
  match s.strip_suffix("px") {
    Some(n) => return parse_css_double_opt(n)
    None => ()
  }
  match s.strip_suffix("rem") {
    Some(n) => return parse_css_double_opt(n).map(fn(v) { v * 16.0 })
    None => ()
  }
  match s.strip_suffix("pt") {
    Some(n) => return parse_css_double_opt(n)
    None => ()
  }
  parse_css_double_opt(s)
}

///|
fn apply_snap_type_css(
  cur : ScrollStyleSpec,
  raw : StringView,
) -> ScrollStyleSpec {
  let s = raw.trim()
  if s == "none" {
    return { ..cur, snap_axis: None_, }
  }
  if s.contains("var(--tw-scroll-snap-strictness") {
    if s.has_prefix("x ") {
      return { ..cur, snap_axis: X, }
    } else if s.has_prefix("y ") {
      return { ..cur, snap_axis: Y, }
    } else if s.has_prefix("both ") {
      return { ..cur, snap_axis: Both, }
    }
  }
  match s {
    "x" | "x proximity" => { ..cur, snap_axis: X, snap_strictness: Proximity, }
    "x mandatory" => { ..cur, snap_axis: X, snap_strictness: Mandatory, }
    "y" | "y proximity" => { ..cur, snap_axis: Y, snap_strictness: Proximity, }
    "y mandatory" => { ..cur, snap_axis: Y, snap_strictness: Mandatory, }
    "both" | "both proximity" =>
      { ..cur, snap_axis: Both, snap_strictness: Proximity, }
    "both mandatory" => { ..cur, snap_axis: Both, snap_strictness: Mandatory, }
    _ => cur
  }
}

///|
fn apply_scroll_edge_prop(
  cur : ScrollStyleSpec,
  prop : String,
  px : Double,
  rtl : Bool,
) -> ScrollStyleSpec {
  match prop {
    "scroll-padding" =>
      {
        ..cur,
        pad_top: Some(px),
        pad_right: Some(px),
        pad_bottom: Some(px),
        pad_left: Some(px),
      }
    "scroll-padding-inline" =>
      { ..cur, pad_left: Some(px), pad_right: Some(px), }
    "scroll-padding-block" =>
      { ..cur, pad_top: Some(px), pad_bottom: Some(px), }
    "scroll-padding-top" => { ..cur, pad_top: Some(px), }
    "scroll-padding-right" => { ..cur, pad_right: Some(px), }
    "scroll-padding-bottom" => { ..cur, pad_bottom: Some(px), }
    "scroll-padding-left" => { ..cur, pad_left: Some(px), }
    "scroll-padding-inline-start" =>
      if rtl {
        { ..cur, pad_right: Some(px), }
      } else {
        { ..cur, pad_left: Some(px), }
      }
    "scroll-padding-inline-end" =>
      if rtl {
        { ..cur, pad_left: Some(px), }
      } else {
        { ..cur, pad_right: Some(px), }
      }
    "scroll-margin" =>
      {
        ..cur,
        margin_top: Some(px),
        margin_right: Some(px),
        margin_bottom: Some(px),
        margin_left: Some(px),
      }
    "scroll-margin-inline" =>
      { ..cur, margin_left: Some(px), margin_right: Some(px), }
    "scroll-margin-block" =>
      { ..cur, margin_top: Some(px), margin_bottom: Some(px), }
    "scroll-margin-top" => { ..cur, margin_top: Some(px), }
    "scroll-margin-right" => { ..cur, margin_right: Some(px), }
    "scroll-margin-bottom" => { ..cur, margin_bottom: Some(px), }
    "scroll-margin-left" => { ..cur, margin_left: Some(px), }
    "scroll-margin-inline-start" =>
      if rtl {
        { ..cur, margin_right: Some(px), }
      } else {
        { ..cur, margin_left: Some(px), }
      }
    "scroll-margin-inline-end" =>
      if rtl {
        { ..cur, margin_left: Some(px), }
      } else {
        { ..cur, margin_right: Some(px), }
      }
    _ => cur
  }
}

///|
fn apply_compiled_interactivity_list(
  compiled : @Tailwind.CompiledClassList,
  tw_ctx : @Tailwind.TwContext,
  rtl : Bool,
  user_select : Ref[UserSelectMode],
  scroll : Ref[ScrollStyleSpec],
  touch_action : Ref[TouchActionSpec],
  pointer_events : Ref[PointerEventsMode?],
  cursor : Ref[CursorMode?],
) -> Unit {
  for rule in compiled.rules {
    if !rule.cond.matches(tw_ctx) {
      continue
    }
    for decl in rule.decls {
      match decl {
        @Tailwind.TwDecl::SetCursor(c) =>
          cursor.val = Some(CursorMode::from_tailwind(c))
        @Tailwind.TwDecl::SetPointerEvents(pe) =>
          pointer_events.val = Some(
            match pe {
              Auto => Auto
              None_ => None_
            },
          )
        @Tailwind.TwDecl::SetUserSelectMode(mode) =>
          user_select.val = match mode {
            None_ => None_
            Text => Text
            Auto => Auto
            All => All
          }
        @Tailwind.TwDecl::SetUserSelect(us) =>
          user_select.val = match us {
            Some(false) => None_
            Some(true) => Text
            None => Auto
          }
        @Tailwind.TwDecl::SetCssProp(prop, val) =>
          match prop {
            "cursor" =>
              match CursorMode::parse(val) {
                Some(cm) => cursor.val = Some(cm)
                None => ()
              }
            "pointer-events" =>
              match PointerEventsMode::parse(val) {
                Some(pm) => pointer_events.val = Some(pm)
                None => ()
              }
            "touch-action" =>
              touch_action.val = touch_action.val.apply_css_value(val)
            "user-select" =>
              match UserSelectMode::parse(val) {
                Some(m) => user_select.val = m
                None => ()
              }
            "scroll-behavior" =>
              match ScrollBehaviorMode::parse(val) {
                Some(b) => scroll.val = { ..scroll.val, behavior: b, }
                None => ()
              }
            "--tw-scroll-snap-strictness" =>
              match val.trim() {
                "mandatory" =>
                  scroll.val = { ..scroll.val, snap_strictness: Mandatory, }
                "proximity" =>
                  scroll.val = { ..scroll.val, snap_strictness: Proximity, }
                _ => ()
              }
            "scroll-snap-type" =>
              scroll.val = apply_snap_type_css(scroll.val, val)
            "scroll-snap-align" =>
              match ScrollSnapAlign::parse(val) {
                Some(a) => scroll.val = { ..scroll.val, snap_align: a, }
                None => ()
              }
            "scroll-snap-stop" =>
              match ScrollSnapStop::parse(val) {
                Some(st) => scroll.val = { ..scroll.val, snap_stop: st, }
                None => ()
              }
            "overscroll-behavior" =>
              match OverscrollMode::parse(val) {
                Some(m) =>
                  scroll.val = {
                    ..scroll.val,
                    overscroll: m,
                    overscroll_x: Default,
                    overscroll_y: Default,
                  }
                None => ()
              }
            "overscroll-behavior-x" =>
              match OverscrollMode::parse(val) {
                Some(m) => scroll.val = { ..scroll.val, overscroll_x: m, }
                None => ()
              }
            "overscroll-behavior-y" =>
              match OverscrollMode::parse(val) {
                Some(m) => scroll.val = { ..scroll.val, overscroll_y: m, }
                None => ()
              }
            _ =>
              if prop.has_prefix("scroll-padding") ||
                prop.has_prefix("scroll-margin") {
                match parse_css_px_value(val) {
                  Some(px) =>
                    scroll.val = apply_scroll_edge_prop(
                      scroll.val,
                      prop,
                      px,
                      rtl,
                    )
                  None => ()
                }
              }
          }
        _ => ()
      }
    }
  }
}

///|
fn resolve_interactivity_entries(
  base_entry : ParsedClassEntry?,
  user_entry : ParsedClassEntry,
  tw_ctx : @Tailwind.TwContext,
  window_active : Bool,
  rtl : Bool,
) -> InteractivityResolved {
  let user_select : Ref[UserSelectMode] = { val: Default, }
  let scroll : Ref[ScrollStyleSpec] = { val: ScrollStyleSpec::default(), }
  let touch_action : Ref[TouchActionSpec] = { val: TouchActionSpec::default(), }
  let pointer_events : Ref[PointerEventsMode?] = { val: None, }
  let cursor : Ref[CursorMode?] = { val: None, }
  match base_entry {
    Some(be) => {
      apply_compiled_interactivity_list(
        be.normal_compiled,
        tw_ctx,
        rtl,
        user_select,
        scroll,
        touch_action,
        pointer_events,
        cursor,
      )
      if !window_active {
        match be.inactive_compiled {
          Some(ic) =>
            apply_compiled_interactivity_list(
              ic, tw_ctx, rtl, user_select, scroll, touch_action, pointer_events,
              cursor,
            )
          None => ()
        }
      }
    }
    None => ()
  }
  apply_compiled_interactivity_list(
    user_entry.normal_compiled,
    tw_ctx,
    rtl,
    user_select,
    scroll,
    touch_action,
    pointer_events,
    cursor,
  )
  if !window_active {
    match user_entry.inactive_compiled {
      Some(ic) =>
        apply_compiled_interactivity_list(
          ic, tw_ctx, rtl, user_select, scroll, touch_action, pointer_events, cursor,
        )
      None => ()
    }
  }
  let final_scroll = if scroll.val.snap_axis == Default ||
    scroll.val.snap_axis == None_ {
    { ..scroll.val, snap_strictness: Proximity, }
  } else {
    scroll.val
  }
  let tab_index = match user_entry.tab_index {
    Some(_) as ti => ti
    None =>
      match base_entry {
        Some(be) => be.tab_index
        None => None
      }
  }
  {
    user_select: user_select.val,
    scroll: final_scroll,
    touch_action: touch_action.val,
    pointer_events: pointer_events.val,
    cursor: cursor.val,
    tab_index,
  }
}

///|
/// Resolve `ScrollStyleSpec` for `class_str` through the single-track `StyleEngine` cascade.
/// When `inherited` is omitted, evaluates against a mobile-first `0x0` base context (`states = 0`)
/// so unactivated responsive/pseudo variants (`md:*`, `hover:*`, `focus:*`) remain inactive.
pub fn StyleEngine::resolve_scroll_style(
  self : StyleEngine,
  class_str : StringView,
  inherited? : InheritedContext,
  states~ : UInt32 = 0U,
) -> ScrollStyleSpec {
  let inh = inherited.unwrap_or({
    ..InheritedContext::default(),
    viewport_w: 0.0,
    viewport_h: 0.0,
    container_w: 0.0,
  })
  self.resolve(class_str~, inherited=inh, states~).visuals.view.scroll
}

///|
/// Resolve `UserSelectMode` for `class_str` through the single-track `StyleEngine` cascade.
/// When `inherited` is omitted, evaluates against a mobile-first `0x0` base context (`states = 0`)
/// so unactivated responsive/pseudo variants (`md:*`, `hover:*`, `focus:*`) remain inactive.
pub fn StyleEngine::resolve_user_select(
  self : StyleEngine,
  class_str : StringView,
  inherited? : InheritedContext,
  states~ : UInt32 = 0U,
) -> UserSelectMode {
  let inh = inherited.unwrap_or({
    ..InheritedContext::default(),
    viewport_w: 0.0,
    viewport_h: 0.0,
    container_w: 0.0,
  })
  self.resolve(class_str~, inherited=inh, states~).visuals.view.user_select
}
