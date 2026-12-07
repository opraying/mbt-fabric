///|
/// `StyleEngine` struct, `ParsedClassEntry` / `CacheKey`, design system management,
/// and O(1) dependency / restyle query methods.

///|
priv struct ParsedClassEntry {
  normal_compiled : @Tailwind.CompiledClassList
  inactive_compiled : @Tailwind.CompiledClassList?
  appearance_hint : Int32 // 0 = none, 1 = appearance-none (Styled), 2 = appearance-auto (System)
  has_window_inactive : Bool
  has_transition_layout : Bool
  tab_index : Int32?
}

///|
#derive(Eq, Hash)
priv struct CacheKey {
  class_str : String
  design_key : String
  dark : Bool
  window_active : Bool
  rtl : Bool
  reduce_motion : Bool
  states : UInt32
  position : UInt32
  current_color : UInt32
  viewport_w : Int32
  viewport_h : Int32
  container_w : Int32
}

///|
/// Complete output of `StyleEngine::resolve` for a node.
#derive(Eq, @debug.Debug)
pub(all) struct ResolvedNodeStyle {
  layout : @Taffy.LayoutStyle
  visuals : NodeVisuals
  child_inherited : InheritedContext
  class_props : @Tailwind.ClassProps
  tracked_states : UInt32
  deps : UInt32
  has_window_inactive : Bool
}

///|
/// Reusable dual-mode styling engine owning a cached `@Tailwind.TailwindCompiler`,
/// `DesignSystemSpec`, parsed `window-inactive:`/`appearance-*` metadata, and a bounded
/// deps-masked resolution cache.
pub struct StyleEngine {
  priv compiler : @Tailwind.TailwindCompiler
  priv mut design : @TailwindTokens.DesignSystemSpec
  priv parsed_cache : Map[String, ParsedClassEntry]
  priv resolved_cache : Map[
    CacheKey,
    (@Tailwind.ResolvedStyle, @Tailwind.ClassProps, InteractivityResolved),
  ]
  priv static_style_cache : Map[String, ResolvedNodeStyle]
  priv mut cache_hits : Int64
  priv mut cache_misses : Int64
}

///|
/// Create a new `StyleEngine` initialized with `design` (defaults to `@TailwindTokens.default_design_system()`).
pub fn StyleEngine::new(
  design? : @TailwindTokens.DesignSystemSpec,
) -> StyleEngine {
  let ds = design.unwrap_or(@TailwindTokens.default_design_system())
  {
    compiler: @Tailwind.TailwindCompiler::new(design=ds),
    design: ds,
    parsed_cache: Map([]),
    resolved_cache: Map([]),
    static_style_cache: Map([]),
    cache_hits: 0L,
    cache_misses: 0L,
  }
}

///|
/// Return the active `DesignSystemSpec`.
pub fn StyleEngine::design(
  self : StyleEngine,
) -> @TailwindTokens.DesignSystemSpec {
  self.design
}

///|
/// Switch the active `DesignSystemSpec` (O(1) no-op when `cache_key` matches).
pub fn StyleEngine::set_design(
  self : StyleEngine,
  design : @TailwindTokens.DesignSystemSpec,
) -> Unit {
  if self.design.cache_key() == design.cache_key() {
    return
  }
  self.design = design
  self.compiler.set_design(design)
  self.parsed_cache.clear()
  self.resolved_cache.clear()
  self.static_style_cache.clear()
}

///|
/// Return resolved style cache hits count (for diagnostics & tests).
pub fn StyleEngine::cache_hits(self : StyleEngine) -> Int64 {
  self.cache_hits
}

///|
/// Return resolved style cache misses count (for diagnostics & tests).
pub fn StyleEngine::cache_misses(self : StyleEngine) -> Int64 {
  self.cache_misses
}

///|
fn StyleEngine::parse_entry(
  self : StyleEngine,
  class_str : StringView,
) -> ParsedClassEntry {
  let key = class_str.to_owned()
  match self.parsed_cache.get(key) {
    Some(e) => return e
    None => ()
  }
  let normal_buf = StringBuilder()
  let inactive_buf = StringBuilder()
  let mut has_normal = false
  let mut has_inactive = false
  let mut has_transition_layout = false
  let mut appearance_hint = 0
  let mut tab_index : Int32? = None
  for raw_tok in class_str.split(" ") {
    let tok = raw_tok.trim()
    if tok.is_empty() {
      continue
    }
    if tok == "appearance-none" {
      appearance_hint = 1
    } else if tok == "appearance-auto" {
      appearance_hint = 2
    } else if tok == "transition-layout" {
      has_transition_layout = true
      continue
    }
    match parse_tab_index_utility(tok) {
      Some(ti) => {
        tab_index = Some(ti)
        continue
      }
      None => ()
    }
    if tok.has_prefix("window-inactive:") {
      let rest = tok[16:]
      if !rest.is_empty() {
        if has_inactive {
          inactive_buf.write_char(' ')
        }
        inactive_buf.write_string(normalize_interactivity_token(rest))
        has_inactive = true
      }
    } else {
      if has_normal {
        normal_buf.write_char(' ')
      }
      normal_buf.write_string(normalize_interactivity_token(tok))
      has_normal = true
    }
  }
  let normal_compiled = if has_normal {
    self.compiler.compile(normal_buf.to_string())
  } else {
    @Tailwind.CompiledClassList::empty()
  }
  let inactive_compiled = if has_inactive {
    Some(self.compiler.compile(inactive_buf.to_string()))
  } else {
    None
  }
  let entry : ParsedClassEntry = {
    normal_compiled,
    inactive_compiled,
    appearance_hint,
    has_window_inactive: has_inactive,
    has_transition_layout,
    tab_index,
  }
  if self.parsed_cache.length() >= 4096 {
    self.parsed_cache.clear()
  }
  self.parsed_cache[key] = entry
  entry
}

///|
/// Return the combined `@Tailwind.TW_DEP_*` dependency bitmask of `class_str`.
pub fn StyleEngine::class_deps(
  self : StyleEngine,
  class_str : StringView,
) -> UInt32 {
  if class_str.is_empty() {
    return 0U
  }
  let entry = self.parse_entry(class_str)
  let mut deps = entry.normal_compiled.deps
  match entry.inactive_compiled {
    Some(ic) => deps = deps | ic.deps
    None => ()
  }
  deps
}

///|
/// Return the `@Tailwind.TW_STATE_*` interactive state bits that `class_str` tracks (for demand-driven OS listeners).
pub fn StyleEngine::tracked_states(
  self : StyleEngine,
  class_str : StringView,
) -> UInt32 {
  if class_str.is_empty() {
    return 0U
  }
  let entry = self.parse_entry(class_str)
  let mut bits = entry.normal_compiled.tracked_states
  match entry.inactive_compiled {
    Some(ic) => bits = bits | ic.tracked_states
    None => ()
  }
  if entry.has_window_inactive {
    bits = bits | STATE_WINDOW_INACTIVE
  }
  bits
}

///|
/// Return `true` when `class_str` depends on any dynamic runtime context (pseudo-states, dark mode,
/// viewport/container breakpoints, sibling position, group/peer, theme tokens, or `window-inactive:`).
/// Static utility strings like `"flex items-center p-4"` return `false`.
pub fn StyleEngine::has_dynamic_deps(
  self : StyleEngine,
  class_str : StringView,
) -> Bool {
  if class_str.is_empty() {
    return false
  }
  let entry = self.parse_entry(class_str)
  entry.has_window_inactive ||
  (entry.normal_compiled.deps & DYNAMIC_DEPS_MASK) != 0U
}

///|
/// Fast O(1) filter determining whether `class_str` needs re-evaluation when moving from
/// `prev_ctx` to `next_ctx` (or when `window_active_changed` is true).
pub fn StyleEngine::should_restyle(
  self : StyleEngine,
  class_str : StringView,
  prev_ctx : @Tailwind.TwContext,
  next_ctx : @Tailwind.TwContext,
  window_active_changed~ : Bool = false,
) -> Bool {
  if class_str.is_empty() {
    return false
  }
  let entry = self.parse_entry(class_str)
  if window_active_changed && entry.has_window_inactive {
    return true
  }
  let diff = prev_ctx.diff_deps(next_ctx)
  let inactive_deps = match entry.inactive_compiled {
    Some(ic) => ic.deps
    None => 0U
  }
  let deps = entry.normal_compiled.deps | inactive_deps
  (deps & diff) != 0U
}

///|
/// Fast O(1) filter determining whether `class_str` needs re-evaluation when
/// transitioning from `prev` to `next` `InheritedContext` / `StyleContext`
/// (including `safe_area`, dark mode, viewport/container breakpoints, RTL,
/// reduce-motion, `currentColor`, and `window_active`).
pub fn StyleEngine::should_restyle_context(
  self : StyleEngine,
  class_str : StringView,
  prev : InheritedContext,
  next : InheritedContext,
  states~ : UInt32 = 0U,
  position~ : UInt32 = 0U,
) -> Bool {
  let prev_ctx : @Tailwind.TwContext = {
    ..@Tailwind.TwContext::default(),
    dark: prev.dark,
    window_width: prev.viewport_w,
    window_height: prev.viewport_h,
    container_width: prev.container_w,
    rtl: prev.rtl,
    reduce_motion: prev.reduce_motion,
    states,
    position,
    current_color: prev.text_color.to_u32(),
    safe_area: prev.safe_area,
  }
  let next_ctx : @Tailwind.TwContext = {
    ..@Tailwind.TwContext::default(),
    dark: next.dark,
    window_width: next.viewport_w,
    window_height: next.viewport_h,
    container_width: next.container_w,
    rtl: next.rtl,
    reduce_motion: next.reduce_motion,
    states,
    position,
    current_color: next.text_color.to_u32(),
    safe_area: next.safe_area,
  }
  self.should_restyle(
    class_str,
    prev_ctx,
    next_ctx,
    window_active_changed=prev.window_active != next.window_active,
  )
}
