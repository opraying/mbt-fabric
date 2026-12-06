///|
/// Unified Tailwind v4 cascade, `window-inactive:` + `appearance-*` extraction,
/// deps-masked two-level cache, and dual-mode (`Styled` vs `System`) chrome resolution.

///|
/// Resolve a node's full layout, visuals, dual-mode chrome, and child inherited context
/// with strict deterministic cascade order:
/// 1. `inherited` context -> 2. `base_patch` / `base_class` -> 3. `parent_space` ->
/// 4. `class_str` + `state_patches` + `window-inactive:` -> 5. `inline_patch` -> 6. `ChromeMode` projection.
pub fn StyleEngine::resolve(
  self : StyleEngine,
  class_str~ : StringView = "",
  base_class~ : StringView = "",
  base_patch? : StylePatch,
  inline_patch? : StylePatch,
  state_patches~ : ArrayView[(UInt32, StylePatch)] = [],
  inherited~ : InheritedContext = InheritedContext::default(),
  states~ : UInt32 = 0U,
  position~ : UInt32 = 0U,
  group_states? : Map[String, UInt32],
  peer_states? : Map[String, UInt32],
  data_attrs? : Map[String, String],
  aria_attrs? : Map[String, String],
  default_chrome~ : ChromeMode = Styled,
  chrome_override? : ChromeMode,
  default_row~ : Bool = false,
  parent_space_x? : Double,
  parent_space_y? : Double,
) -> ResolvedNodeStyle {
  let effective_states = mask_states_for_disabled(states)
  let disabled = (states & @Tailwind.TW_STATE_DISABLED) != 0U
  let tw_ctx : @Tailwind.TwContext = {
    ..@Tailwind.TwContext::default(),
    dark: inherited.dark,
    window_width: inherited.viewport_w,
    window_height: inherited.viewport_h,
    container_width: inherited.container_w,
    rtl: inherited.rtl,
    reduce_motion: inherited.reduce_motion,
    states: effective_states,
    position,
    group_states: group_states.unwrap_or(Map([])),
    peer_states: peer_states.unwrap_or(Map([])),
    data_attrs: data_attrs.unwrap_or(Map([])),
    aria_attrs: aria_attrs.unwrap_or(Map([])),
    current_color: inherited.text_color.to_u32(),
  }
  let base_entry = if !base_class.is_empty() {
    Some(self.parse_entry(base_class))
  } else {
    None
  }
  let user_entry = self.parse_entry(class_str)
  let can_use_cache = base_entry is None &&
    group_states is None &&
    peer_states is None &&
    data_attrs is None &&
    aria_attrs is None &&
    !class_str.is_empty()
  let mut deps = user_entry.normal_compiled.deps
  match user_entry.inactive_compiled {
    Some(ic) => deps = deps | ic.deps
    None => ()
  }
  match base_entry {
    Some(be) => {
      deps = deps | be.normal_compiled.deps
      match be.inactive_compiled {
        Some(ic) => deps = deps | ic.deps
        None => ()
      }
    }
    None => ()
  }
  let (resolved, class_props, tw_user_select, tw_scroll) = if can_use_cache {
    let ck : CacheKey = {
      class_str: class_str.to_owned(),
      design_key: self.design.cache_key(),
      dark: (deps & (@Tailwind.TW_DEP_DARK | @Tailwind.TW_DEP_THEME)) != 0U &&
      inherited.dark,
      window_active: !user_entry.has_window_inactive || inherited.window_active,
      rtl: inherited.rtl,
      reduce_motion: (deps & @Tailwind.TW_DEP_MOTION) != 0U &&
      inherited.reduce_motion,
      states: if (deps & @Tailwind.TW_DEP_STATE) != 0U {
        effective_states
      } else {
        0U
      },
      position: if (deps & @Tailwind.TW_DEP_POSITION) != 0U {
        position
      } else {
        0U
      },
      current_color: if (deps & @Tailwind.TW_DEP_CURRENT_COLOR) != 0U {
        inherited.text_color.to_u32()
      } else {
        0U
      },
      viewport_w: if (deps & @Tailwind.TW_DEP_WIDTH) != 0U {
        inherited.viewport_w.round().to_int()
      } else {
        0
      },
      viewport_h: if (deps & @Tailwind.TW_DEP_HEIGHT) != 0U {
        inherited.viewport_h.round().to_int()
      } else {
        0
      },
      container_w: if (deps & @Tailwind.TW_DEP_CONTAINER) != 0U {
        inherited.container_w.round().to_int()
      } else {
        0
      },
    }
    match self.resolved_cache.get(ck) {
      Some(hit) => {
        self.cache_hits += 1L
        hit
      }
      None => {
        self.cache_misses += 1L
        let rs = @Tailwind.ResolvedStyle::default()
        let cp = @Tailwind.ClassProps::default()
        user_entry.normal_compiled.apply_with_props(tw_ctx, self.design, rs, cp)
        if !inherited.window_active {
          match user_entry.inactive_compiled {
            Some(ic) => ic.apply_with_props(tw_ctx, self.design, rs, cp)
            None => ()
          }
        }
        let (us, sc) = resolve_interactivity_entries(
          None,
          user_entry,
          tw_ctx,
          inherited.window_active,
          inherited.rtl,
        )
        if self.resolved_cache.length() >= 2048 {
          self.resolved_cache.clear()
        }
        self.resolved_cache[ck] = (rs, cp, us, sc)
        (rs, cp, us, sc)
      }
    }
  } else {
    let rs = @Tailwind.ResolvedStyle::default()
    let cp = @Tailwind.ClassProps::default()
    match base_entry {
      Some(be) => {
        be.normal_compiled.apply_with_props(tw_ctx, self.design, rs, cp)
        if !inherited.window_active {
          match be.inactive_compiled {
            Some(ic) => ic.apply_with_props(tw_ctx, self.design, rs, cp)
            None => ()
          }
        }
      }
      None => ()
    }
    user_entry.normal_compiled.apply_with_props(tw_ctx, self.design, rs, cp)
    if !inherited.window_active {
      match user_entry.inactive_compiled {
        Some(ic) => ic.apply_with_props(tw_ctx, self.design, rs, cp)
        None => ()
      }
    }
    let (us, sc) = resolve_interactivity_entries(
      base_entry,
      user_entry,
      tw_ctx,
      inherited.window_active,
      inherited.rtl,
    )
    (rs, cp, us, sc)
  }
  // Build ViewVisuals and TextVisuals starting from InheritedContext -> base_patch -> Tailwind -> state_patches -> inline_patch.
  let mut view = ViewVisuals::default()
  let mut text : TextVisuals = {
    color: inherited.text_color,
    color_explicit: false,
    font_size: inherited.font_size,
    font_weight: inherited.font_weight,
    font_family: inherited.font_family,
    italic: inherited.italic,
    line_height: inherited.line_height,
    letter_spacing: inherited.letter_spacing,
    text_align: inherited.text_align,
    max_lines: 0,
    text_decoration: 0,
    placeholder_color: None,
  }
  // 1. Lowest-priority base_patch (masked by any inline_patch `Unset`).
  let effective_base_patch = mask_base_patch_by_inline(base_patch, inline_patch)
  match effective_base_patch {
    Some(bp) => {
      let (nv, nt) = apply_visual_patch(view, text, bp)
      view = nv
      text = nt
    }
    None => ()
  }
  // 2. Tailwind resolved visuals.
  let has_bg_from_tw = resolved.background_color.a() > 0
  if has_bg_from_tw {
    view = { ..view, background: resolved.background_color, }
  }
  match resolved.border_sides {
    Some(bs) => view = { ..view, border_sides: Some(bs), }
    None =>
      if resolved.border_width > 0.0 {
        view = {
          ..view,
          border_sides: Some(
            @TailwindTokens.BorderSides::uniform(
              resolved.border_width,
              resolved.border_color.to_u32(),
            ),
          ),
        }
      }
  }
  match resolved.corner_radii {
    Some(cr) => view = { ..view, corner_radii: Some(cr), }
    None =>
      if resolved.border_radius > 0.0 {
        view = {
          ..view,
          corner_radii: Some(
            @TailwindTokens.CornerRadiiSpec::all(
              resolved.border_radius,
              curve=self.design.tokens.corner_curve,
            ),
          ),
        }
      }
  }
  match resolved.outline {
    Some(o) => view = { ..view, outline: Some(o), }
    None =>
      if resolved.outline_width > 0.0 {
        view = {
          ..view,
          outline: Some({
            width: resolved.outline_width,
            offset: resolved.outline_offset,
            color: resolved.outline_color.to_u32(),
            style: @TailwindTokens.BorderLineStyle::Solid,
          }),
        }
      }
  }
  if !resolved.box_shadows.is_empty() {
    view = { ..view, shadows: resolved.box_shadows, }
  }
  match resolved.gradient {
    Some(g) => view = { ..view, gradient: Some(g), }
    None => ()
  }
  match resolved.filter {
    Some(f) => view = { ..view, filter: Some(f), }
    None => ()
  }
  match resolved.backdrop_filter {
    Some(f) => view = { ..view, backdrop_filter: Some(f), }
    None =>
      match resolved.backdrop_blur {
        Some(blur) => {
          let f = @TailwindTokens.FilterSpec::default()
          f.blur_px = Some(blur)
          view = { ..view, backdrop_filter: Some(f), }
        }
        None => ()
      }
  }
  if resolved.opacity != 1.0 {
    view = { ..view, opacity: resolved.opacity, }
  }
  if !resolved.transforms.is_empty() {
    view = { ..view, transform: extract_transform_2d(resolved.transforms), }
  }
  if resolved.overflow_hidden ||
    resolved.overflow_x == Some(@TailwindTokens.OverflowMode::Hidden) ||
    resolved.overflow_x == Some(@TailwindTokens.OverflowMode::Clip) ||
    resolved.overflow_y == Some(@TailwindTokens.OverflowMode::Hidden) ||
    resolved.overflow_y == Some(@TailwindTokens.OverflowMode::Clip) {
    view = { ..view, clips: true, }
  }
  if resolved.hidden {
    view = { ..view, hidden: true, }
  }
  match resolved.cursor {
    Some(c) => view = { ..view, cursor: Some(c), }
    None => ()
  }
  if resolved.pointer_events == Some(@TailwindTokens.PointerEvents::None_) {
    view = { ..view, pointer_events_none: true, }
  }
  if tw_user_select != Default {
    view = { ..view, user_select: tw_user_select, }
  }
  if tw_scroll.is_specified() {
    view = { ..view, scroll: tw_scroll, }
  }
  // Typography from Tailwind.
  match resolved.text_color {
    Some(tc) => text = { ..text, color: tc, color_explicit: true, }
    None => ()
  }
  match resolved.font_size {
    Some(fs) => text = { ..text, font_size: fs, }
    None => ()
  }
  match resolved.font_weight {
    Some(fw) => text = { ..text, font_weight: fw, }
    None => ()
  }
  match resolved.font_family {
    Some(ff) => text = { ..text, font_family: Some(ff), }
    None => ()
  }
  match resolved.italic {
    Some(it) => text = { ..text, italic: it, }
    None => ()
  }
  match
    resolved.resolved_line_height_points(fallback_font_size=text.font_size) {
    Some(lh) => text = { ..text, line_height: lh, }
    None => ()
  }
  match resolved.letter_spacing {
    Some(ls) => text = { ..text, letter_spacing: ls, }
    None => ()
  }
  match resolved.text_align {
    Some(ta) => text = { ..text, text_align: tw_text_align_code(ta), }
    None => ()
  }
  match resolved.number_of_lines {
    Some(ml) => text = { ..text, max_lines: ml, }
    None => if resolved.truncate { text = { ..text, max_lines: 1, } }
  }
  match resolved.text_decoration {
    Some(td) => text = { ..text, text_decoration: tw_text_decoration_code(td), }
    None => ()
  }
  // 3. Typed state patches (`hover`, `active`, `focus`, `disabled`, `window_inactive`).
  let pre_state_view = view
  let pre_state_text = text
  let full_states = effective_states |
    (if inherited.window_active { 0U } else { STATE_WINDOW_INACTIVE })
  for sp in state_patches {
    if (full_states & sp.0) == sp.0 {
      let (nv, nt) = apply_visual_patch(
        view,
        text,
        sp.1,
        fallback_view=pre_state_view,
        fallback_text=pre_state_text,
      )
      view = nv
      text = nt
    }
  }
  // 4. Highest-priority inline overrides.
  let mut explicit_tint : @TailwindTokens.RgbaColor? = None
  let mut explicit_control_size : ControlSize? = None
  match effective_base_patch {
    Some(bp) => {
      match bp.tint_color {
        Override(c) => explicit_tint = Some(c)
        _ => ()
      }
      match bp.control_size {
        Override(cs) => explicit_control_size = Some(cs)
        _ => ()
      }
    }
    None => ()
  }
  match inline_patch {
    Some(ip) => {
      let (nv, nt) = apply_visual_patch(
        view,
        text,
        ip,
        fallback_view=pre_state_view,
        fallback_text=pre_state_text,
      )
      view = nv
      text = nt
      match ip.tint_color {
        Override(c) => explicit_tint = Some(c)
        Unset => explicit_tint = None
        Unchanged => ()
      }
      match ip.control_size {
        Override(cs) => explicit_control_size = Some(cs)
        Unset => explicit_control_size = None
        Unchanged => ()
      }
    }
    None => ()
  }
  // 5. Dual-mode ChromeMode resolution (`Styled` vs `System`).
  let appearance_hint = if user_entry.appearance_hint != 0 {
    user_entry.appearance_hint
  } else {
    match resolved.appearance {
      Some("none") => 1
      Some("auto") => 2
      _ => 0
    }
  }
  let chrome_mode = match chrome_override {
    Some(c) => c
    None =>
      if appearance_hint == 1 {
        ChromeMode::Styled
      } else if appearance_hint == 2 {
        match default_chrome {
          System(_) => default_chrome
          Styled => ChromeMode::System(SystemChromeSpec::new(Button(Push)))
        }
      } else {
        default_chrome
      }
  }
  let resolved_height_px : Double? = match inline_patch {
    Some(ip) =>
      match ip.height {
        Override(Points(h)) => Some(h)
        _ =>
          match resolved.height {
            Some(Points(h)) => Some(h)
            _ => None
          }
      }
    None =>
      match resolved.height {
        Some(Points(h)) => Some(h)
        _ => None
      }
  }
  let (final_view, system_opt, uses_intrinsic_measure) = match chrome_mode {
    Styled => (view, None, false)
    System(spec) => {
      let sys = resolve_system_chrome(
        spec,
        resolved_height_px,
        if view.background.a() > 0 {
          Some(view.background)
        } else {
          None
        },
        resolved.accent_color,
        text,
        disabled,
        inherited.window_active,
        explicit_tint?,
        explicit_control_size?,
      )
      // Suppress conflicting outer box decorations for OS system controls (except GlassSurface).
      let cleaned_view = match spec.kind {
        GlassSurface => view
        _ =>
          {
            ..view,
            background: @TailwindTokens.RgbaColor::transparent(),
            border_sides: None,
            shadows: [],
            gradient: None,
            outline: None,
          }
      }
      (cleaned_view, Some(sys), true)
    }
  }
  // Compute child InheritedContext (propagating typography + `--*` CSS custom props).
  let mut has_css_vars = false
  resolved.custom_props.each(fn(k, _v) {
    if k.has_prefix("--") {
      has_css_vars = true
    }
  })
  let next_custom_props = if !has_css_vars {
    inherited.custom_props
  } else {
    let merged : Map[String, String] = Map([])
    inherited.custom_props.each(fn(k, v) { merged[k] = v })
    resolved.custom_props.each(fn(k, v) {
      if k.has_prefix("--") {
        merged[k] = v
      }
    })
    merged
  }
  let child_inherited : InheritedContext = {
    ..inherited,
    text_color: text.color,
    font_size: text.font_size,
    font_weight: text.font_weight,
    font_family: text.font_family,
    italic: text.italic,
    line_height: text.line_height,
    letter_spacing: text.letter_spacing,
    text_align: text.text_align,
    custom_props: next_custom_props,
  }
  let layout = to_taffy_style(
    resolved,
    base_patch?,
    inline_patch?,
    default_row~,
    rtl=inherited.rtl,
    viewport_w=inherited.viewport_w,
    viewport_h=inherited.viewport_h,
    parent_space_x?,
    parent_space_y?,
  )
  let visuals : NodeVisuals = {
    chrome_mode,
    view: final_view,
    text,
    system: system_opt,
    transition: resolved.transition,
    transition_property: resolved.transition_property,
    uses_intrinsic_measure,
  }
  let mut tracked = user_entry.normal_compiled.tracked_states
  match user_entry.inactive_compiled {
    Some(ic) => tracked = tracked | ic.tracked_states
    None => ()
  }
  if user_entry.has_window_inactive {
    tracked = tracked | STATE_WINDOW_INACTIVE
  }
  for sp in state_patches {
    tracked = tracked | sp.0
  }
  let base_has_inactive = match base_entry {
    Some(be) => be.has_window_inactive
    None => false
  }
  {
    layout,
    visuals,
    child_inherited,
    class_props,
    tracked_states: tracked,
    deps,
    has_window_inactive: user_entry.has_window_inactive || base_has_inactive,
  }
}
