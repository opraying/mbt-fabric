///|
/// Unified Tailwind v4 cascade, `window-inactive:` + `appearance-*` extraction,
/// deps-masked two-level cache, and dual-mode (`Styled` vs `System`) chrome resolution.

///|
/// Tailwind evaluation context for one `resolve` call. Only built on a cache
/// miss / uncached path, so cache hits allocate no context or empty maps.
fn build_tw_context(
  inherited : InheritedContext,
  tw_states : UInt32,
  position : UInt32,
  group_states : Map[String, UInt32]?,
  peer_states : Map[String, UInt32]?,
  data_attrs : Map[String, String]?,
  aria_attrs : Map[String, String]?,
) -> @Tailwind.TwContext {
  {
    ..@Tailwind.TwContext::default(),
    dark: inherited.dark,
    window_width: inherited.viewport_w,
    window_height: inherited.viewport_h,
    container_width: inherited.container_w,
    rtl: inherited.rtl,
    reduce_motion: inherited.reduce_motion,
    states: tw_states,
    position,
    group_states: group_states.unwrap_or(Map([])),
    peer_states: peer_states.unwrap_or(Map([])),
    data_attrs: data_attrs.unwrap_or(Map([])),
    aria_attrs: aria_attrs.unwrap_or(Map([])),
    current_color: inherited.text_color.to_u32(),
  }
}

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
  let effective_window_active = inherited.window_active &&
    (states & STATE_WINDOW_INACTIVE) == 0U
  let tw_states = (effective_states & STATE_WINDOW_INACTIVE.lnot()) |
    (if effective_window_active { 0U } else { STATE_WINDOW_INACTIVE })
  let base_entry = if !base_class.is_empty() {
    Some(self.parse_entry(base_class))
  } else {
    None
  }
  // The entry owns the class string; reused for the static and resolved cache
  // keys (no per-call `to_owned` copy or rehash on a front-cache hit).
  let user_entry = self.parse_entry(class_str)
  let class_key = user_entry.key
  let can_use_cache = base_entry is None &&
    group_states is None &&
    peer_states is None &&
    data_attrs is None &&
    aria_attrs is None &&
    !class_str.is_empty()
  let mut deps = user_entry.compiled.deps
  match base_entry {
    Some(be) => deps = deps | be.compiled.deps
    None => ()
  }
  let is_static_shareable = can_use_cache &&
    deps == 0U &&
    !user_entry.has_window_inactive &&
    base_patch is None &&
    inline_patch is None &&
    state_patches.is_empty() &&
    chrome_override is None &&
    default_chrome == Styled &&
    !default_row &&
    parent_space_x is None &&
    parent_space_y is None &&
    inherited == InheritedContext::default()
  if is_static_shareable {
    match self.static_style_cache.get(class_key) {
      Some(shared) => {
        self.cache_hits += 1L
        return shared
      }
      None => ()
    }
  }
  let (resolved, class_props, interactivity) = if can_use_cache {
    let design_key = self.design_key()
    let ck : CacheKey = {
      class_str: class_key,
      class_hash: user_entry.key_hash,
      design_hash: self.design_key_hash,
      design_key,
      dark: (deps & (@Tailwind.TW_DEP_DARK | @Tailwind.TW_DEP_THEME)) != 0U &&
      inherited.dark,
      window_active: !user_entry.has_window_inactive || effective_window_active,
      rtl: inherited.rtl,
      reduce_motion: (deps & @Tailwind.TW_DEP_MOTION) != 0U &&
      inherited.reduce_motion,
      states: if (deps & @Tailwind.TW_DEP_STATE) != 0U {
        effective_states & STATE_WINDOW_INACTIVE.lnot()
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
        let tw_ctx = build_tw_context(
          inherited, tw_states, position, group_states, peer_states, data_attrs,
          aria_attrs,
        )
        let rs = @Tailwind.ResolvedStyle::default()
        let cp = @Tailwind.ClassProps::default()
        user_entry.compiled.apply_with_props_typed(tw_ctx, self.design, rs, cp)
        let inter = resolve_interactivity_entries(
          None,
          user_entry,
          tw_ctx,
          inherited.rtl,
        )
        if self.resolved_cache.length() >= 2048 {
          self.resolved_cache.clear()
        }
        self.resolved_cache[ck] = (rs, cp, inter)
        (rs, cp, inter)
      }
    }
  } else {
    let tw_ctx = build_tw_context(
      inherited, tw_states, position, group_states, peer_states, data_attrs, aria_attrs,
    )
    let rs = @Tailwind.ResolvedStyle::default()
    let cp = @Tailwind.ClassProps::default()
    match base_entry {
      Some(be) =>
        be.compiled.apply_with_props_typed(tw_ctx, self.design, rs, cp)
      None => ()
    }
    user_entry.compiled.apply_with_props_typed(tw_ctx, self.design, rs, cp)
    let inter = resolve_interactivity_entries(
      base_entry,
      user_entry,
      tw_ctx,
      inherited.rtl,
    )
    (rs, cp, inter)
  }
  let corner_curve = self.design.tokens.corner_curve
  // Patch-free cached path: every input of `finalize_resolved_style` is either
  // the resolved-cache tuple (compared by identity) or a small value compared
  // below, so an equal call reuses the finished `ResolvedNodeStyle`.
  let memo_ok = can_use_cache &&
    base_patch is None &&
    inline_patch is None &&
    state_patches.is_empty() &&
    chrome_override is None &&
    parent_space_x is None &&
    parent_space_y is None &&
    inherited.custom_props.is_empty()
  if memo_ok {
    for m in user_entry.final_memo {
      if physical_equal(m.src, resolved) &&
        m.states == states &&
        m.default_row == default_row &&
        m.default_chrome == default_chrome &&
        m.corner_curve == corner_curve &&
        inherited_equal(m.inherited, inherited) {
        let out = m.out
        if is_static_shareable {
          if self.static_style_cache.length() >= 4096 {
            self.static_style_cache.clear()
          }
          self.static_style_cache[class_key] = out
        }
        return out
      }
    }
  }
  let effective_base_patch = mask_base_patch_by_inline(base_patch, inline_patch)
  let out = finalize_resolved_style(
    self.design,
    corner_curve,
    resolved,
    class_props,
    interactivity,
    user_entry,
    base_entry,
    effective_base_patch,
    base_patch,
    inline_patch,
    state_patches,
    inherited,
    effective_states,
    disabled,
    default_chrome,
    chrome_override,
    default_row,
    parent_space_x,
    parent_space_y,
    deps,
  )
  if memo_ok {
    let m : FinalMemo = {
      src: resolved,
      inherited,
      states,
      default_chrome,
      default_row,
      corner_curve,
      out,
    }
    let memo = user_entry.final_memo
    if memo.length() < final_memo_slots {
      memo.push(m)
    } else {
      memo[user_entry.final_memo_next] = m
      user_entry.final_memo_next = (user_entry.final_memo_next + 1) %
        final_memo_slots
    }
  }
  if is_static_shareable {
    if self.static_style_cache.length() >= 4096 {
      self.static_style_cache.clear()
    }
    self.static_style_cache[class_key] = out
  }
  out
}

///|
/// Field-wise `InheritedContext` equality (identity short-cut first). Only used
/// by the finalize memo, which requires both `custom_props` maps to be empty.
fn inherited_equal(a : InheritedContext, b : InheritedContext) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  a.text_color == b.text_color &&
  a.font_size == b.font_size &&
  a.font_weight == b.font_weight &&
  a.font_family == b.font_family &&
  a.italic == b.italic &&
  a.line_height == b.line_height &&
  a.line_height_ratio == b.line_height_ratio &&
  a.letter_spacing == b.letter_spacing &&
  a.text_align == b.text_align &&
  a.text_transform == b.text_transform &&
  a.dark == b.dark &&
  a.window_active == b.window_active &&
  a.reduce_motion == b.reduce_motion &&
  a.rtl == b.rtl &&
  a.viewport_w == b.viewport_w &&
  a.viewport_h == b.viewport_h &&
  a.container_w == b.container_w &&
  a.safe_area == b.safe_area &&
  a.custom_props.is_empty() &&
  b.custom_props.is_empty()
}

///|
#inline(never)
fn finalize_resolved_style(
  design : @TailwindTokens.DesignSystemSpec,
  corner_curve : @TailwindTokens.CornerCurve,
  resolved : @Tailwind.ResolvedStyle,
  class_props : @Tailwind.ClassProps,
  interactivity : InteractivityResolved,
  user_entry : ParsedClassEntry,
  base_entry : ParsedClassEntry?,
  effective_base_patch : StylePatch?,
  base_patch : StylePatch?,
  inline_patch : StylePatch?,
  state_patches : ArrayView[(UInt32, StylePatch)],
  inherited : InheritedContext,
  effective_states : UInt32,
  disabled : Bool,
  default_chrome : ChromeMode,
  chrome_override : ChromeMode?,
  default_row : Bool,
  parent_space_x : Double?,
  parent_space_y : Double?,
  deps : UInt32,
) -> ResolvedNodeStyle {
  // Build ViewVisuals and TextVisuals starting from InheritedContext -> base_patch -> Tailwind -> state_patches -> inline_patch.
  let view = ViewVisualsBuf::default()
  let text = TextVisualsBuf::from_inherited(inherited)
  let mut own_mask = 0
  // 1. Lowest-priority base_patch (masked by any inline_patch `Unset`).
  if effective_base_patch is Some(bp) {
    apply_visual_patch_into(view, text, bp, None, None)
    own_mask = apply_patch_own_text_mask(own_mask, bp, 0)
  }
  // 2. Tailwind resolved visuals.
  if resolved.background_color.a() > 0 {
    view.background = resolved.background_color
  }
  match resolved.border_sides {
    Some(bs) => view.border_sides = Some(bs)
    None =>
      if resolved.border_width > 0.0 {
        view.border_sides = Some(
          @TailwindTokens.BorderSides::uniform(
            resolved.border_width,
            resolved.border_color.to_u32(),
          ),
        )
      }
  }
  match resolved.corner_radii {
    Some(cr) => view.corner_radii = Some(cr)
    None =>
      if resolved.border_radius > 0.0 {
        view.corner_radii = Some(
          @TailwindTokens.CornerRadiiSpec::all(
            resolved.border_radius,
            curve=corner_curve,
          ),
        )
      }
  }
  match resolved.outline {
    Some(o) => view.outline = Some(o)
    None =>
      if resolved.outline_width > 0.0 {
        view.outline = Some({
          width: resolved.outline_width,
          offset: resolved.outline_offset,
          color: resolved.outline_color.to_u32(),
          style: @TailwindTokens.BorderLineStyle::Solid,
        })
      }
  }
  if !resolved.box_shadows.is_empty() {
    view.shadows = resolved.box_shadows
    // `[--tw-shadow-color:var(--color-primary-edge)]`: CSS recolors every
    // outer layer of the element's own shadow (`var(--tw-shadow-color, …)`).
    // Resolved here, against the live appearance, so dark-only edge tokens
    // (e.g. Pixel's neon clash) match the Web.
    match resolved.custom_props.get("--tw-shadow-color") {
      Some(raw) =>
        match
          resolve_css_paint_color(
            raw,
            design,
            dark=inherited.dark,
            current=text.color,
          ) {
          Some(c) => {
            let u = c.to_u32()
            view.shadows = resolved.box_shadows.map(fn(l) {
              if l.inset {
                l
              } else {
                { ..l, color: u, token: "", }
              }
            })
          }
          None => ()
        }
      None => ()
    }
  }
  if resolved.gradient is Some(g) {
    view.gradient = Some(g)
  }
  if resolved.filter is Some(f) {
    view.filter = Some(f)
  }
  match resolved.backdrop_filter {
    Some(f) => view.backdrop_filter = Some(f)
    None =>
      if resolved.backdrop_blur is Some(blur) {
        let f = @TailwindTokens.FilterSpec::default()
        f.blur_px = Some(blur)
        view.backdrop_filter = Some(f)
      }
  }
  if resolved.opacity != 1.0 {
    view.opacity = resolved.opacity
  }
  // Arbitrary paint properties tailwind keeps raw: multi-layer
  // `background-image` (+ size / blend) and `[opacity:var(--token)]`.
  if !resolved.custom_props.is_empty() {
    if resolved.custom_props.get("background-image") is Some(img) {
      view.background_paint = parse_background_paint(
        img,
        design,
        size=resolved.custom_props.get("background-size").unwrap_or("auto"),
        blend=match resolved.custom_props.get("mix-blend-mode") {
          Some(b) => b
          None => resolved.mix_blend_mode.unwrap_or("normal")
        },
        attachment=resolved.custom_props
          .get("background-attachment")
          .unwrap_or("scroll"),
        dark=inherited.dark,
        current_color=text.color,
      )
    }
    if resolved.custom_props.get("opacity") is Some(op) {
      let v : Double? = Some(
        @string.parse_double(resolve_css_var_value(op, design)),
      ) catch {
        _ => None
      }
      if v is Some(x) {
        view.opacity = x.max(0.0).min(1.0)
      }
    }
  }
  if !resolved.transforms.is_empty() {
    view.transform = extract_transform_2d(resolved.transforms)
  }
  if resolved.overflow_hidden ||
    resolved.overflow_x == Some(@TailwindTokens.OverflowMode::Hidden) ||
    resolved.overflow_x == Some(@TailwindTokens.OverflowMode::Clip) ||
    resolved.overflow_y == Some(@TailwindTokens.OverflowMode::Hidden) ||
    resolved.overflow_y == Some(@TailwindTokens.OverflowMode::Clip) {
    view.clips = true
  }
  if resolved.hidden {
    view.hidden = true
  }
  apply_interactivity_into_view(view, interactivity)
  // Typography from Tailwind.
  if resolved.text_color is Some(tc) {
    text.color = tc
    text.color_explicit = true
  }
  if resolved.font_size is Some(fs) {
    text.font_size = fs
  }
  if resolved.font_weight is Some(fw) {
    text.font_weight = fw
  }
  if resolved.font_family is Some(ff) {
    text.font_family = Some(ff)
  }
  if resolved.italic is Some(it) {
    text.italic = it
  }
  // Unitless line-heights (`leading-tight`, the ratio paired with `text-*`)
  // inherit as a ratio and rescale with the descendant's own font-size; lengths
  // (`leading-6`, `leading-[20px]`, em) inherit as the computed value.
  let mut lh_ratio = inherited.line_height_ratio
  match
    resolved.resolved_line_height_points(fallback_font_size=text.font_size) {
    Some(lh) => {
      text.line_height = lh
      lh_ratio = match resolved.line_height {
        Some(m) if resolved.line_height_points is None &&
          resolved.line_height_em is None => m
        _ => 0.0
      }
    }
    None => if lh_ratio > 0.0 { text.line_height = lh_ratio * text.font_size }
  }
  if resolved.resolved_letter_spacing_points(fallback_font_size=text.font_size)
    is Some(ls) {
    text.letter_spacing = ls
  }
  if resolved.text_align is Some(ta) {
    text.text_align = tw_text_align_code(ta)
  }
  match resolved.number_of_lines {
    Some(ml) => text.max_lines = ml
    None => if resolved.truncate { text.max_lines = 1 }
  }
  if resolved.text_decoration is Some(td) {
    text.text_decoration = tw_text_decoration_code(td)
  }
  if resolved.text_transform is Some(tt) {
    text.text_transform = tw_text_transform_code(tt)
  }
  if resolved.text_shadow is Some(raw) {
    text.text_shadows = parse_text_shadows(
      raw,
      design,
      dark=inherited.dark,
      font_size=text.font_size,
      current_color=text.color,
    )
  }
  own_mask = own_mask | resolved.own_text_mask
  // 3. Typed state patches (`hover`, `active`, `focus`, `disabled`, `window_inactive`).
  let need_pre_state = !state_patches.is_empty() || inline_patch is Some(_)
  let pre_state_view = if need_pre_state { Some(view.to_view()) } else { None }
  let pre_state_text = if need_pre_state { Some(text.to_text()) } else { None }
  let pre_state_own_mask = own_mask
  let full_states = effective_states |
    (if inherited.window_active { 0U } else { STATE_WINDOW_INACTIVE })
  for sp in state_patches {
    if (full_states & sp.0) == sp.0 {
      apply_visual_patch_into(view, text, sp.1, pre_state_view, pre_state_text)
      own_mask = apply_patch_own_text_mask(own_mask, sp.1, pre_state_own_mask)
    }
  }
  // 4. Highest-priority inline overrides.
  let mut explicit_tint : @TailwindTokens.RgbaColor? = None
  let mut explicit_control_size : ControlSize? = None
  if effective_base_patch is Some(bp) {
    if bp.tint_color is Override(c) {
      explicit_tint = Some(c)
    }
    if bp.control_size is Override(cs) {
      explicit_control_size = Some(cs)
    }
  }
  if inline_patch is Some(ip) {
    apply_visual_patch_into(view, text, ip, pre_state_view, pre_state_text)
    own_mask = apply_patch_own_text_mask(own_mask, ip, pre_state_own_mask)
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
  let final_text = text.to_text()
  if final_text.color_explicit {
    own_mask = own_mask | OWN_TEXT_COLOR
  }
  let (system_opt, uses_intrinsic_measure) = match chrome_mode {
    Styled => (None, false)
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
        final_text,
        disabled,
        inherited.window_active,
        explicit_tint?,
        explicit_control_size?,
      )
      // Suppress conflicting outer box decorations for OS system controls (except GlassSurface).
      if !(spec.kind is GlassSurface) {
        view.background = @TailwindTokens.RgbaColor::transparent()
        view.border_sides = None
        view.shadows = []
        view.gradient = None
        view.background_paint = None
        view.outline = None
      }
      (Some(sys), true)
    }
  }
  let final_view = view.to_view()
  // Compute child InheritedContext (propagating typography + `--*` CSS custom props).
  let mut has_css_vars = false
  for k, _ in resolved.custom_props {
    if k.has_prefix("--") {
      has_css_vars = true
      break
    }
  }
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
    text_color: final_text.color,
    font_size: final_text.font_size,
    font_weight: final_text.font_weight,
    font_family: final_text.font_family,
    italic: final_text.italic,
    line_height: final_text.line_height,
    line_height_ratio: lh_ratio,
    letter_spacing: final_text.letter_spacing,
    text_align: final_text.text_align,
    text_transform: final_text.text_transform,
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
    safe_area=inherited.safe_area,
  )
  let base_transition_layout = match base_entry {
    Some(be) => be.has_transition_layout
    None => false
  }
  let transition_layout = user_entry.has_transition_layout ||
    base_transition_layout ||
    resolved.transition_property == Some("layout")
  let visuals : NodeVisuals = {
    chrome_mode,
    view: final_view,
    text: final_text,
    rare: RareVisualBox::from_view(final_view),
    system: system_opt,
    transition: resolved.transition,
    transition_property: resolved.transition_property,
    transition_timing: resolved.transition_timing,
    transition_layout,
    uses_intrinsic_measure,
  }
  let mut tracked = user_entry.compiled.tracked_states
  match base_entry {
    Some(be) => tracked = tracked | be.compiled.tracked_states
    None => ()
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
    own_text_mask: own_mask,
  }
}
