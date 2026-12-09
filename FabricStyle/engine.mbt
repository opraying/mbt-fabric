///|
/// `StyleEngine` struct, `ParsedClassEntry` / `CacheKey`, design system management,
/// and O(1) dependency / restyle query methods.

///|
priv struct ParsedClassEntry {
  compiled : @Tailwind.CompiledClassList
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
  own_text_mask : Int32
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
  self.parse_entry_owned(class_str.to_owned())
}

///|
/// `parse_entry` for a caller that already owns the key string.
fn StyleEngine::parse_entry_owned(
  self : StyleEngine,
  key : String,
) -> ParsedClassEntry {
  let class_str = key[:]
  match self.parsed_cache.get(key) {
    Some(e) => return e
    None => ()
  }
  let norm_buf = StringBuilder()
  let mut has_tok = false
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
    if has_tok {
      norm_buf.write_char(' ')
    }
    norm_buf.write_string(normalize_interactivity_token(tok))
    has_tok = true
  }
  let compiled = if has_tok {
    self.compiler.compile(norm_buf.to_string())
  } else {
    @Tailwind.CompiledClassList::empty()
  }
  let has_window_inactive = (compiled.deps & @Tailwind.TW_DEP_WINDOW_ACTIVE) !=
    0U
  let entry : ParsedClassEntry = {
    compiled,
    appearance_hint,
    has_window_inactive,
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
  self.parse_entry(class_str).compiled.deps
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
  self.parse_entry(class_str).compiled.tracked_states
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
  entry.has_window_inactive || (entry.compiled.deps & DYNAMIC_DEPS_MASK) != 0U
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
  (entry.compiled.deps & diff) != 0U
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
