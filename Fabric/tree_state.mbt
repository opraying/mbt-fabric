///|
/// Interactive state, viewport/environment setters, and diagnostic queries for `FabricTree[Handle]`.

///|
/// Set or clear an interaction/value state flag (`@Tailwind.TW_STATE_*`) on `node_id`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
    self.mark_subtree_style_dirty(node_id)
  }
}

///|
/// Update the currently hovered node (clears previous hover chain, marks new chain).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_window_active(
  self : FabricTree[Handle],
  active : Bool,
) -> Unit {
  if self.window_active != active {
    self.window_active = active
    self.global_env_dirty = true
    self.tree_dirty = true
  }
}

///|
/// Update Light/Dark appearance.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_dark_mode(
  self : FabricTree[Handle],
  dark : Bool,
) -> Unit {
  if self.dark != dark {
    self.dark = dark
    self.global_env_dirty = true
    self.tree_dirty = true
  }
}

///|
/// Update the active `DesignSystemSpec` (e.g. switching `default` / `shadcn` / `8bit`).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_design_system(
  self : FabricTree[Handle],
  design : @TailwindTokens.DesignSystemSpec,
) -> Unit {
  if self.style_engine.design().cache_key() != design.cache_key() {
    self.style_engine.set_design(design)
    self.force_full_restyle = true
    self.tree_dirty = true
  }
}

///|
/// Update root viewport size and backing scale factor.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
    self.global_env_dirty = true
  }
}

///|
/// Update reduce-motion preference.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_reduce_motion(
  self : FabricTree[Handle],
  reduce : Bool,
) -> Unit {
  if self.reduce_motion != reduce {
    self.reduce_motion = reduce
    self.global_env_dirty = true
    self.tree_dirty = true
  }
}

///|
/// Update right-to-left layout direction.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_rtl(
  self : FabricTree[Handle],
  rtl : Bool,
) -> Unit {
  if self.rtl != rtl {
    self.rtl = rtl
    self.global_env_dirty = true
    self.tree_dirty = true
  }
}

///|
/// Return the current safe-area insets `(top, right, bottom, left)` in points.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::safe_area(
  self : FabricTree[Handle],
) -> (Double, Double, Double, Double) {
  self.safe_area
}

///|
/// Update safe-area insets `(top, right, bottom, left)` in points (clamped `>= 0.0`).
/// Triggers an incremental restyle pass that skips all nodes without `TW_DEP_SAFE_AREA`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::set_safe_area(
  self : FabricTree[Handle],
  top : Double,
  right : Double,
  bottom : Double,
  left : Double,
) -> Unit {
  let next = (
    if top > 0.0 {
      top
    } else {
      0.0
    },
    if right > 0.0 {
      right
    } else {
      0.0
    },
    if bottom > 0.0 {
      bottom
    } else {
      0.0
    },
    if left > 0.0 {
      left
    } else {
      0.0
    },
  )
  if self.safe_area != next {
    self.safe_area = next
    self.global_env_dirty = true
    self.tree_dirty = true
  }
}

///|
/// Return `true` when the tree has uncommitted mutations.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::is_dirty(self : FabricTree[Handle]) -> Bool {
  self.tree_dirty
}

///|
/// Return `true` when active CSS transitions require display frame ticks.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::has_active_transitions(
  self : FabricTree[Handle],
) -> Bool {
  self.transitions.has_active()
}

///|
/// Return the resolved `NodeVisuals` for `node_id` (for diagnostics & tests).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::visuals_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> @FabricStyle.NodeVisuals? {
  self.nodes.get(node_id).map(fn(n) { n.resolved_visuals })
}

///|
/// Return the current `@Tailwind.TW_STATE_*` bitmask for `node_id` (for diagnostics & tests).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::states_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> UInt32? {
  self.nodes.get(node_id).map(fn(n) { n.states })
}

///|
/// Return the materialized backend handle of `node_id`, or `None` if elided (virtual).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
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
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::frame_of(
  self : FabricTree[Handle],
  node_id : Int32,
) -> @Taffy.Rect? {
  match self.nodes.get(node_id) {
    Some(n) => n.committed_frame
    None => None
  }
}
