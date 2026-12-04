///|
/// Retained cross-platform shadow tree (`FabricTree[Handle]`) implementing the 5-stage
/// deterministic frame commit pipeline:
/// 1. Tree/Prop mutations -> 2. Sibling position + focus_within + StyleEngine cascade ->
/// 3. `@Taffy.LayoutTree` incremental compute + 1/64px rounding -> 4. `TransitionTracker` ->
/// 5. In-place view flattening (`is_elidable`) + single ordered `MountBatch`.

///|
priv struct ShadowNode[Handle] {
  id : Int32
  kind : PrimitiveKind
  mut parent : Int32
  children : Array[Int32]
  layout_id : @Taffy.NodeId
  mut handle : Handle?
  mut mounted_in : Handle?
  mut class_str : String
  mut base_class : String
  mut base_patch : @FabricStyle.StylePatch?
  mut inline_patch : @FabricStyle.StylePatch?
  mut chrome_override : @FabricStyle.ChromeMode?
  mut text : String
  mut committed_text : String?
  mut input_value : String
  mut input_placeholder : String
  mut input_editable : Bool
  mut committed_input : (String, String, Bool)?
  mut states : UInt32
  mut event_names : Array[String]
  mut committed_events : Array[String]
  mut tracked_states : UInt32
  mut committed_tracked_states : UInt32
  mut resolved_visuals : @FabricStyle.NodeVisuals
  mut committed_visuals : @FabricStyle.NodeVisuals?
  mut committed_frame : @Taffy.Rect?
  mut committed_transform : @FabricStyle.Transform2D?
  mut committed_opacity : Double?
  mut disposed : Bool
}

///|
/// Cross-platform retained UI scheduler bridging `opraying/reconciler`, `FabricStyle`,
/// `opraying/taffy`, and any `FabricBackend[Handle]`.
pub struct FabricTree[Handle] {
  priv backend : FabricBackend[Handle]
  priv style_engine : @FabricStyle.StyleEngine
  priv transitions : @FabricStyle.TransitionTracker
  priv layout_tree : @Taffy.LayoutTree
  priv nodes : Map[Int32, ShadowNode[Handle]]
  priv mut next_id : Int32
  priv root_id_val : Int32
  priv mut viewport_w : Double
  priv mut viewport_h : Double
  priv mut scale_factor : Double
  priv mut dark : Bool
  priv mut window_active : Bool
  priv mut reduce_motion : Bool
  priv mut rtl : Bool
  priv mut hovered_id : Int32?
  priv mut pressed_id : Int32?
  priv mut focused_id : Int32?
  priv mut focus_via_keyboard : Bool
  priv pending_destroys : Array[(Int32, Handle)]
  priv mut tree_dirty : Bool
}

///|
/// Create a new `FabricTree[Handle]` with a root container node (`id = 1`).
pub fn[Handle] FabricTree::new(
  backend : FabricBackend[Handle],
  design? : @TailwindTokens.DesignSystemSpec,
  viewport_w~ : Double = 1024.0,
  viewport_h~ : Double = 768.0,
  scale_factor~ : Double = 1.0,
) -> FabricTree[Handle] {
  let layout_tree = @Taffy.LayoutTree::new()
  let root_style : @Taffy.LayoutStyle = {
    ..@Taffy.LayoutStyle::default(),
    width: @Taffy.Dimension::length(viewport_w),
    height: @Taffy.Dimension::length(viewport_h),
  }
  let root_lid = layout_tree.new_leaf(root_style)
  let root_id = 1
  let root_handle = (backend.alloc_handle)(root_id, PrimitiveKind::Root)
  let root_node : ShadowNode[Handle] = {
    id: root_id,
    kind: PrimitiveKind::Root,
    parent: 0,
    children: [],
    layout_id: root_lid,
    handle: Some(root_handle),
    mounted_in: None,
    class_str: "",
    base_class: "",
    base_patch: None,
    inline_patch: None,
    chrome_override: None,
    text: "",
    committed_text: None,
    input_value: "",
    input_placeholder: "",
    input_editable: true,
    committed_input: None,
    states: 0U,
    event_names: [],
    committed_events: [],
    tracked_states: 0U,
    committed_tracked_states: 0U,
    resolved_visuals: @FabricStyle.NodeVisuals::default(),
    committed_visuals: None,
    committed_frame: None,
    committed_transform: None,
    committed_opacity: None,
    disposed: false,
  }
  let nodes : Map[Int32, ShadowNode[Handle]] = Map([])
  nodes[root_id] = root_node
  {
    backend,
    style_engine: @FabricStyle.StyleEngine::new(design?),
    transitions: @FabricStyle.TransitionTracker::new(),
    layout_tree,
    nodes,
    next_id: 2,
    root_id_val: root_id,
    viewport_w,
    viewport_h,
    scale_factor,
    dark: false,
    window_active: true,
    reduce_motion: false,
    rtl: false,
    hovered_id: None,
    pressed_id: None,
    focused_id: None,
    focus_via_keyboard: false,
    pending_destroys: [],
    tree_dirty: true,
  }
}

///|
/// Return the root shadow node ID (`1`).
pub fn[Handle] FabricTree::root_id(self : FabricTree[Handle]) -> Int32 {
  self.root_id_val
}

///|
/// Return the active `StyleEngine` reference.
pub fn[Handle] FabricTree::style_engine(
  self : FabricTree[Handle],
) -> @FabricStyle.StyleEngine {
  self.style_engine
}

///|
/// Allocate a new shadow node of `kind` and return its unique ID.
pub fn[Handle] FabricTree::create_node(
  self : FabricTree[Handle],
  kind : PrimitiveKind,
  chrome? : @FabricStyle.ChromeMode,
) -> Int32 {
  let id = self.next_id
  self.next_id += 1
  let lid = self.layout_tree.new_leaf(@Taffy.LayoutStyle::default())
  let node : ShadowNode[Handle] = {
    id,
    kind,
    parent: 0,
    children: [],
    layout_id: lid,
    handle: None,
    mounted_in: None,
    class_str: "",
    base_class: "",
    base_patch: None,
    inline_patch: None,
    chrome_override: chrome,
    text: "",
    committed_text: None,
    input_value: "",
    input_placeholder: "",
    input_editable: true,
    committed_input: None,
    states: 0U,
    event_names: [],
    committed_events: [],
    tracked_states: 0U,
    committed_tracked_states: 0U,
    resolved_visuals: @FabricStyle.NodeVisuals::default(),
    committed_visuals: None,
    committed_frame: None,
    committed_transform: None,
    committed_opacity: None,
    disposed: false,
  }
  self.nodes[id] = node
  self.tree_dirty = true
  id
}

///|
/// Insert `child_id` into `parent_id` before `anchor_id` (or append when `None`).
pub fn[Handle] FabricTree::insert_before(
  self : FabricTree[Handle],
  parent_id : Int32,
  child_id : Int32,
  anchor_id : Int32?,
) -> Unit {
  guard self.nodes.get(parent_id) is Some(parent) else { return }
  guard self.nodes.get(child_id) is Some(child) else { return }
  if child.parent > 0 {
    self.remove_child(child.parent, child_id)
  }
  child.parent = parent_id
  let mut insert_idx = parent.children.length()
  match anchor_id {
    Some(aid) =>
      for i = 0; i < parent.children.length(); i = i + 1 {
        if parent.children[i] == aid {
          insert_idx = i
          break
        }
      }
    None => ()
  }
  parent.children.insert(insert_idx, child_id)
  self.layout_tree.insert_child_at_index(
    parent.layout_id,
    insert_idx,
    child.layout_id,
  )
  self.tree_dirty = true
}

///|
/// Detach `child_id` from `parent_id` without destroying it (supports reparenting and `keep_alive`).
pub fn[Handle] FabricTree::remove_child(
  self : FabricTree[Handle],
  parent_id : Int32,
  child_id : Int32,
) -> Unit {
  guard self.nodes.get(parent_id) is Some(parent) else { return }
  guard self.nodes.get(child_id) is Some(child) else { return }
  for i = 0; i < parent.children.length(); i = i + 1 {
    if parent.children[i] == child_id {
      ignore(parent.children.remove(i))
      break
    }
  }
  child.parent = 0
  self.layout_tree.remove_child(parent.layout_id, child.layout_id)
  self.tree_dirty = true
}

///|
/// Permanently destroy `node_id` and schedule destruction of its materialized handle (if any).
pub fn[Handle] FabricTree::destroy_node(
  self : FabricTree[Handle],
  node_id : Int32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.disposed {
    return
  }
  node.disposed = true
  self.transitions.remove_node(node_id)
  if self.hovered_id == Some(node_id) {
    self.hovered_id = None
  }
  if self.pressed_id == Some(node_id) {
    self.pressed_id = None
  }
  if self.focused_id == Some(node_id) {
    self.focused_id = None
  }
  match node.handle {
    Some(h) => {
      self.pending_destroys.push((node_id, h))
      node.handle = None
      node.mounted_in = None
    }
    None => ()
  }
  self.layout_tree.remove(node.layout_id)
  self.nodes.remove(node_id)
  self.tree_dirty = true
}

///|
/// Set the Tailwind utility `class_str` on `node_id`.
pub fn[Handle] FabricTree::set_class(
  self : FabricTree[Handle],
  node_id : Int32,
  class_str : StringView,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let s = class_str.to_owned()
  if node.class_str != s {
    node.class_str = s
    self.mark_subtree_style_dirty(node_id)
  }
}

///|
/// Set lowest-priority `base_class` on `node_id`.
pub fn[Handle] FabricTree::set_base_class(
  self : FabricTree[Handle],
  node_id : Int32,
  base_class : StringView,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let s = base_class.to_owned()
  if node.base_class != s {
    node.base_class = s
    self.mark_subtree_style_dirty(node_id)
  }
}

///|
/// Set lowest-priority typed `base_patch` on `node_id`.
pub fn[Handle] FabricTree::set_base_patch(
  self : FabricTree[Handle],
  node_id : Int32,
  patch : @FabricStyle.StylePatch?,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.base_patch != patch {
    node.base_patch = patch
    self.mark_subtree_style_dirty(node_id)
  }
}

///|
/// Set highest-priority inline `inline_patch` on `node_id`.
pub fn[Handle] FabricTree::set_inline_patch(
  self : FabricTree[Handle],
  node_id : Int32,
  patch : @FabricStyle.StylePatch?,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.inline_patch != patch {
    node.inline_patch = patch
    self.mark_subtree_style_dirty(node_id)
  }
}

///|
/// Override `ChromeMode` (`Styled` vs `System`) on `node_id`.
pub fn[Handle] FabricTree::set_chrome_mode(
  self : FabricTree[Handle],
  node_id : Int32,
  chrome : @FabricStyle.ChromeMode?,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.chrome_override != chrome {
    node.chrome_override = chrome
    self.tree_dirty = true
  }
}

///|
/// Set plain text content on a `Text` or `SystemControl` node.
pub fn[Handle] FabricTree::set_text(
  self : FabricTree[Handle],
  node_id : Int32,
  text : StringView,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let s = text.to_owned()
  if node.text != s {
    node.text = s
    self.layout_tree.set_node_context(
      node.layout_id,
      Some(@Taffy.LeafContext::new(text=s)),
    )
    self.layout_tree.mark_dirty(node.layout_id)
    self.tree_dirty = true
  }
}

///|
/// Set input control properties (`value`, `placeholder`, `editable`).
pub fn[Handle] FabricTree::set_input(
  self : FabricTree[Handle],
  node_id : Int32,
  value? : StringView,
  placeholder? : StringView,
  editable? : Bool,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  match value {
    Some(v) => node.input_value = v.to_owned()
    None => ()
  }
  match placeholder {
    Some(p) => node.input_placeholder = p.to_owned()
    None => ()
  }
  match editable {
    Some(e) => node.input_editable = e
    None => ()
  }
  self.tree_dirty = true
}

///|
/// Set event listener names registered on `node_id`.
pub fn[Handle] FabricTree::set_events(
  self : FabricTree[Handle],
  node_id : Int32,
  events : ArrayView[String],
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let arr = events.to_owned()
  if node.event_names != arr {
    node.event_names = arr
    self.tree_dirty = true
  }
}

///|
/// Set or clear an interaction/value state flag (`@Tailwind.TW_STATE_*`) on `node_id`.
pub fn[Handle] FabricTree::set_node_state_flag(
  self : FabricTree[Handle],
  node_id : Int32,
  flag : UInt32,
  active : Bool,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let next = if active { node.states | flag } else { node.states & flag.lnot() }
  if node.states != next {
    node.states = next
    self.tree_dirty = true
  }
}

///|
/// Update the currently hovered node (clears previous hover chain, marks new chain).
pub fn[Handle] FabricTree::set_hovered(
  self : FabricTree[Handle],
  node_id : Int32?,
) -> Unit {
  if self.hovered_id == node_id {
    return
  }
  match self.hovered_id {
    Some(prev) =>
      self.set_node_state_flag(prev, @Tailwind.TW_STATE_HOVERED, false)
    None => ()
  }
  self.hovered_id = node_id
  match node_id {
    Some(next) =>
      self.set_node_state_flag(next, @Tailwind.TW_STATE_HOVERED, true)
    None => ()
  }
}

///|
/// Update the currently pressed node.
pub fn[Handle] FabricTree::set_pressed(
  self : FabricTree[Handle],
  node_id : Int32?,
) -> Unit {
  if self.pressed_id == node_id {
    return
  }
  match self.pressed_id {
    Some(prev) =>
      self.set_node_state_flag(prev, @Tailwind.TW_STATE_PRESSED, false)
    None => ()
  }
  self.pressed_id = node_id
  match node_id {
    Some(next) =>
      self.set_node_state_flag(next, @Tailwind.TW_STATE_PRESSED, true)
    None => ()
  }
}

///|
/// Update focused node, automatically maintaining `TW_STATE_FOCUSED`, `TW_STATE_FOCUS_VISIBLE`,
/// and ancestor `TW_STATE_FOCUS_WITHIN` flags.
pub fn[Handle] FabricTree::set_focused(
  self : FabricTree[Handle],
  node_id : Int32?,
  via_keyboard~ : Bool = false,
) -> Unit {
  if self.focused_id == node_id && self.focus_via_keyboard == via_keyboard {
    return
  }
  match self.focused_id {
    Some(prev) => {
      self.set_node_state_flag(prev, @Tailwind.TW_STATE_FOCUSED, false)
      self.set_node_state_flag(prev, @Tailwind.TW_STATE_FOCUS_VISIBLE, false)
      self.set_ancestor_focus_within(prev, false)
    }
    None => ()
  }
  self.focused_id = node_id
  self.focus_via_keyboard = via_keyboard
  match node_id {
    Some(next) => {
      self.set_node_state_flag(next, @Tailwind.TW_STATE_FOCUSED, true)
      self.set_node_state_flag(
        next,
        @Tailwind.TW_STATE_FOCUS_VISIBLE,
        via_keyboard,
      )
      self.set_ancestor_focus_within(next, true)
    }
    None => ()
  }
}

///|
fn[Handle] FabricTree::set_ancestor_focus_within(
  self : FabricTree[Handle],
  start_id : Int32,
  active : Bool,
) -> Unit {
  let mut cur = start_id
  for _ in 0..<128 {
    match self.nodes.get(cur) {
      Some(n) => {
        self.set_node_state_flag(cur, @Tailwind.TW_STATE_FOCUS_WITHIN, active)
        if n.parent <= 0 || n.parent == cur {
          break
        }
        cur = n.parent
      }
      None => break
    }
  }
}

///|
/// Update host window active/key state (`window-inactive:` variant & inactive accent dimming).
pub fn[Handle] FabricTree::set_window_active(
  self : FabricTree[Handle],
  active : Bool,
) -> Unit {
  if self.window_active != active {
    self.window_active = active
    self.mark_subtree_style_dirty(self.root_id_val)
  }
}

///|
/// Update Light/Dark appearance.
pub fn[Handle] FabricTree::set_dark_mode(
  self : FabricTree[Handle],
  dark : Bool,
) -> Unit {
  if self.dark != dark {
    self.dark = dark
    self.mark_subtree_style_dirty(self.root_id_val)
  }
}

///|
/// Update the active `DesignSystemSpec` (e.g. switching `default` / `shadcn` / `8bit`).
pub fn[Handle] FabricTree::set_design_system(
  self : FabricTree[Handle],
  design : @TailwindTokens.DesignSystemSpec,
) -> Unit {
  if self.style_engine.design().cache_key() != design.cache_key() {
    self.style_engine.set_design(design)
    self.mark_subtree_style_dirty(self.root_id_val)
  }
}

///|
/// Update root viewport size and backing scale factor.
pub fn[Handle] FabricTree::set_viewport(
  self : FabricTree[Handle],
  width : Double,
  height : Double,
  scale_factor~ : Double = 1.0,
) -> Unit {
  if self.viewport_w != width ||
    self.viewport_h != height ||
    self.scale_factor != scale_factor {
    self.viewport_w = width
    self.viewport_h = height
    self.scale_factor = scale_factor
    self.mark_subtree_style_dirty(self.root_id_val)
  }
}

///|
/// Update reduce-motion preference.
pub fn[Handle] FabricTree::set_reduce_motion(
  self : FabricTree[Handle],
  reduce : Bool,
) -> Unit {
  if self.reduce_motion != reduce {
    self.reduce_motion = reduce
    self.tree_dirty = true
  }
}

///|
/// Update right-to-left layout direction.
pub fn[Handle] FabricTree::set_rtl(
  self : FabricTree[Handle],
  rtl : Bool,
) -> Unit {
  if self.rtl != rtl {
    self.rtl = rtl
    self.tree_dirty = true
  }
}

///|
/// Return `true` when the tree has uncommitted mutations.
pub fn[Handle] FabricTree::is_dirty(self : FabricTree[Handle]) -> Bool {
  self.tree_dirty
}

///|
/// Return `true` when active CSS transitions require display frame ticks.
pub fn[Handle] FabricTree::has_active_transitions(
  self : FabricTree[Handle],
) -> Bool {
  self.transitions.has_active()
}

///|
/// Return the resolved `NodeVisuals` for `node_id` (for diagnostics & tests).
pub fn[Handle] FabricTree::visuals_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> @FabricStyle.NodeVisuals? {
  self.nodes.get(node_id).map(fn(n) { n.resolved_visuals })
}

///|
/// Return the materialized backend handle of `node_id`, or `None` if elided (virtual).
pub fn[Handle] FabricTree::handle_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> Handle? {
  match self.nodes.get(node_id) {
    Some(n) => n.handle
    None => None
  }
}

///|
/// Return the last committed layout frame of `node_id`.
pub fn[Handle] FabricTree::frame_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> @Taffy.Rect? {
  match self.nodes.get(node_id) {
    Some(n) => n.committed_frame
    None => None
  }
}
