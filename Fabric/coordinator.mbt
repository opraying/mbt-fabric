///|
/// Unified Platform-Neutral `FabricCoordinator[D : ToolkitDriver]` composing
/// Scroll/VirtualList, Nav/Overlay, Keymap, ElementDeliveryRouter, and AX sync.

///|
/// Native OS input event queued into `FabricCoordinator::push_input`.
#derive(Eq, @debug.Debug)
pub(all) enum HostInputEvent {
  PointerDown(x~ : Double, y~ : Double, hit_id~ : Int32)
  PointerMove(x~ : Double, y~ : Double, hit_id~ : Int32)
  PointerUp(x~ : Double, y~ : Double, hit_id~ : Int32)
  ScrollDragBegin(scroll_id~ : Int32)
  ScrollDragMove(scroll_id~ : Int32, dx~ : Double, dy~ : Double)
  ScrollDragEnd(scroll_id~ : Int32, vx~ : Double?, vy~ : Double?)
  WheelStep(scroll_id~ : Int32, dx~ : Double, dy~ : Double)
  KeyDown(stroke~ : Keystroke, repeat~ : Bool)
  TextEdit(
    node_id~ : Int32,
    text~ : String,
    edit_count~ : Int32,
    composing~ : Bool,
  )
  TextSelection(node_id~ : Int32, start~ : Int32, end~ : Int32)
  TextSubmit(node_id~ : Int32)
  AxActivate(node_id~ : Int32, action_name~ : String)
  SystemBack
}

///|
/// Diagnostic summary returned by `FabricCoordinator::step_display_frame`.
#derive(Eq, @debug.Debug)
pub(all) struct DisplayFrameSummary {
  scrolls_active : Bool
  nav_active : Bool
  ax_updates : Int32
  wants_next_frame : Bool
  emitted_events : Int32
}

///|
/// Unified platform-neutral coordinator driving any `ToolkitDriver` implementation.
pub struct FabricCoordinator[D] {
  driver : D
  scrolls : ScrollAndVirtualList
  nav : NavAndOverlayController
  keymap : KeymapDispatcher
  elements : ElementDeliveryRouter
  ax : AxTreeSynchronizer
  node_kinds : Map[Int32, ViewKind]
  node_parents : Map[Int32, Int32]
  mut input_queue : Array[HostInputEvent]
  mut guest_events : Array[GuestEvent]
  mut hovered_node : Int32
  mut has_app_back_handler : Bool
  mut frame_seq : Int32
  priv mut last_input_config : (Int32, Int32, Int32)?
  priv node_transforms : Map[Int32, Transform2D]
  priv node_opacities : Map[Int32, Double]
  priv last_layout_emitted : Map[Int32, (Rect, Transform2D, Double)]
}

///|
/// Compatibility alias for `FabricCoordinator[D]` during migration from `HostRing`.
pub type HostRing[D] = FabricCoordinator[D]

///|
/// Create a new `FabricCoordinator[D]` wrapping `driver`.
pub fn[D] FabricCoordinator::new(
  driver : D,
  reduce_motion~ : Bool = false,
  dev_reload_guard~ : Bool = false,
) -> FabricCoordinator[D] {
  let node_kinds : Map[Int32, ViewKind] = Map([])
  let node_parents : Map[Int32, Int32] = Map([])
  node_kinds.set(1, View)
  node_parents.set(1, 0)
  {
    driver,
    scrolls: ScrollAndVirtualList::new(),
    nav: NavAndOverlayController::new(reduce_motion~),
    keymap: KeymapDispatcher::new(dev_reload_guard~),
    elements: ElementDeliveryRouter::new(),
    ax: AxTreeSynchronizer::new(),
    node_kinds,
    node_parents,
    input_queue: [],
    guest_events: [],
    hovered_node: 0,
    has_app_back_handler: false,
    frame_seq: 0,
    last_input_config: None,
    node_transforms: Map([]),
    node_opacities: Map([]),
    last_layout_emitted: Map([]),
  }
}

///|
/// Register whether the application intercepts hardware/system Back events.
pub fn[D] FabricCoordinator::set_app_back_handler(
  self : FabricCoordinator[D],
  on : Bool,
) -> Unit {
  self.has_app_back_handler = on
}

///|
/// Return the `PlatformKind` reported by the underlying `ToolkitDriver`.
pub fn[D : ToolkitDriver] FabricCoordinator::platform_kind(
  self : FabricCoordinator[D],
) -> PlatformKind {
  self.driver.platform_kind()
}

///|
/// Allocate and register a driver view node `id` of `kind`.
pub fn[D : ToolkitDriver] FabricCoordinator::create_node(
  self : FabricCoordinator[D],
  id : Int32,
  kind : ViewKind,
) -> Unit {
  self.node_kinds.set(id, kind)
  self.elements.register_node(id, 0, kind)
  self.driver.create_node(id, kind)
}

///|
/// Mount `child` under `parent` before sibling `before` (`-1` appends).
pub fn[D : ToolkitDriver] FabricCoordinator::insert_node(
  self : FabricCoordinator[D],
  parent : Int32,
  child : Int32,
  before~ : Int32 = -1,
) -> Unit {
  let kind = self.node_kinds.get(child).unwrap_or(View)
  if self.node_parents.get(child) != Some(parent) {
    self.last_layout_emitted.remove(child)
  }
  self.node_parents.set(child, parent)
  self.elements.set_node_parent(child, parent)
  self.driver.mount_node(parent, child, before)
  self.nav.on_inserted(parent, child, kind, self.driver)
  self.sync_sub_layout_commits()
}

///|
/// Unmount `id` without destroying it (optionally deferring removal for leave animation).
pub fn[D : ToolkitDriver] FabricCoordinator::remove_node(
  self : FabricCoordinator[D],
  id : Int32,
  animate_leave~ : Bool = false,
  scale_out~ : Bool = false,
) -> Unit {
  let deferred = self.nav.on_removing(
    id,
    false,
    animate_leave,
    scale_out,
    self.driver,
  )
  self.node_parents.remove(id)
  self.last_layout_emitted.remove(id)
  if !deferred {
    self.driver.unmount_node(id, false)
  }
}

///|
/// Unmount and permanently destroy node `id` across all parity subsystems.
pub fn[D : ToolkitDriver] FabricCoordinator::delete_node(
  self : FabricCoordinator[D],
  id : Int32,
  animate_leave~ : Bool = false,
  scale_out~ : Bool = false,
) -> Unit {
  let deferred = self.nav.on_removing(
    id,
    true,
    animate_leave,
    scale_out,
    self.driver,
  )
  self.node_parents.remove(id)
  self.node_kinds.remove(id)
  self.node_transforms.remove(id)
  self.node_opacities.remove(id)
  self.last_layout_emitted.remove(id)
  self.keymap.remove_node(id)
  self.elements.remove_node(id)
  self.ax.remove_node(id)
  self.scrolls.remove_node(id)
  self.nav.overlays.retain(o => o.id != id)
  if !deferred {
    self.driver.unmount_node(id, true)
  }
}

///|
/// Unified frame + transform + opacity commit into `ToolkitDriver`, deduplicating
/// unchanged `(frame, transform, opacity)` triples across all platform drivers.
pub fn[D : ToolkitDriver] FabricCoordinator::set_layout_transform(
  self : FabricCoordinator[D],
  id : Int32,
  frame : Rect,
  transform : Transform2D,
  opacity : Double,
) -> Unit {
  let op = clamp_opacity(opacity)
  self.nav.record_node_frame(id, frame)
  self.scrolls.set_viewport(id, frame.w, frame.h)
  self.node_transforms.set(id, transform)
  self.node_opacities.set(id, op)
  let sig = (frame, transform, op)
  if self.last_layout_emitted.get(id) == Some(sig) {
    return
  }
  self.last_layout_emitted.set(id, sig)
  self.driver.apply_layout_and_transform(id, frame, transform, op)
}

///|
/// Commit layout `frame` for `id`, preserving its current transform and opacity.
pub fn[D : ToolkitDriver] FabricCoordinator::set_layout_frame(
  self : FabricCoordinator[D],
  id : Int32,
  frame : Rect,
) -> Unit {
  let tr = self.node_transforms.get(id).unwrap_or(Transform2D::identity())
  let op = self.node_opacities.get(id).unwrap_or(1.0)
  self.set_layout_transform(id, frame, tr, op)
}

///|
fn[D] FabricCoordinator::sync_sub_layout_commits(
  self : FabricCoordinator[D],
) -> Unit {
  if self.nav.layout_commits.length() > 0 {
    for item in self.nav.layout_commits {
      let (id, frame, tr, op) = item
      self.node_transforms.set(id, tr)
      self.node_opacities.set(id, op)
      self.last_layout_emitted.set(id, (frame, tr, op))
    }
    self.nav.layout_commits.clear()
  }
  if self.scrolls.layout_commits.length() > 0 {
    for item in self.scrolls.layout_commits {
      let (id, frame, tr, op) = item
      self.node_transforms.set(id, tr)
      self.node_opacities.set(id, op)
      self.last_layout_emitted.set(id, (frame, tr, op))
    }
    self.scrolls.layout_commits.clear()
  }
}

///|
/// Apply a `ViewPropsPatch` to node `id`, synchronizing focusability/hidden state.
pub fn[D : ToolkitDriver] FabricCoordinator::patch_props(
  self : FabricCoordinator[D],
  id : Int32,
  patch : ViewPropsPatch,
) -> Unit {
  match patch.focusable {
    Some(f) => self.elements.set_node_focus_flags(id, focusable=Some(f > 0))
    None => ()
  }
  match patch.hidden {
    Some(h) => self.elements.set_node_focus_flags(id, hidden=Some(h))
    None => ()
  }
  match patch.scroll {
    Some(s) => self.scrolls.set_scroll_style(id, s)
    None => ()
  }
  self.driver.patch_node_props(id, patch)
}

///|
/// Register a `ScrollViewState` and initialize its viewport from any recorded frame.
pub fn[D] FabricCoordinator::register_scroll(
  self : FabricCoordinator[D],
  state : ScrollViewState,
) -> Unit {
  self.scrolls.register_scroll(state)
  match self.nav.node_frames.get(state.id) {
    Some(f) if state.viewport_w == 0.0 && state.viewport_h == 0.0 =>
      self.scrolls.set_viewport(state.id, f.w, f.h)
    _ => ()
  }
}

///|
/// Register a `VirtualListState` and initialize its viewport from any recorded frame.
pub fn[D] FabricCoordinator::register_list(
  self : FabricCoordinator[D],
  list : VirtualListState,
) -> Unit {
  self.scrolls.register_list(list)
  match self.nav.node_frames.get(list.list_id) {
    Some(f) => self.scrolls.set_viewport(list.list_id, f.w, f.h)
    None => ()
  }
}

///|
/// Compile and install root-level keyboard shortcuts.
pub fn[D : ToolkitDriver] FabricCoordinator::set_root_keymap(
  self : FabricCoordinator[D],
  specs : Array[KeyBindingSpec],
) -> Array[String] {
  let errs = self.keymap.set_root_keymap(specs, self.driver.platform_kind())
  self.sync_input_config()
  errs
}

///|
/// Compile and install node-scoped keyboard shortcuts on `owner_id`.
pub fn[D : ToolkitDriver] FabricCoordinator::set_scoped_keymap(
  self : FabricCoordinator[D],
  owner_id : Int32,
  specs : Array[KeyBindingSpec],
) -> Array[String] {
  let errs = self.keymap.set_scoped_keymap(
    owner_id,
    specs,
    self.driver.platform_kind(),
  )
  self.sync_input_config()
  errs
}

///|
/// Open an overlay layer and synchronize modal/sheet focus trapping.
pub fn[D : ToolkitDriver] FabricCoordinator::open_overlay(
  self : FabricCoordinator[D],
  entry : OverlayEntry,
) -> Unit {
  self.last_layout_emitted.remove(entry.id)
  self.nav.open_overlay(entry, self.driver)
  self.sync_overlay_focus_trap()
}

///|
/// Close overlay `id` with `reason` and restore any trapped focus scope.
pub fn[D : ToolkitDriver] FabricCoordinator::close_overlay(
  self : FabricCoordinator[D],
  id : Int32,
  reason~ : OpenChangeReason = Programmatic,
) -> Bool {
  self.last_layout_emitted.remove(id)
  let closed = self.nav.dismiss_overlay(id, reason, self.driver)
  self.sync_overlay_focus_trap()
  closed
}

///|
/// Update the desired accessibility attributes of node `id`.
pub fn[D] FabricCoordinator::set_ax_node(
  self : FabricCoordinator[D],
  id : Int32,
  spec : AxDesired,
) -> Unit {
  self.ax.set_node(id, spec)
}

///|
/// Enqueue a native OS input event for the next display-frame tick.
pub fn[D] FabricCoordinator::push_input(
  self : FabricCoordinator[D],
  ev : HostInputEvent,
) -> Unit {
  self.input_queue.push(ev)
}

///|
/// Enqueue a semantic guest event directly into the outgoing event queue.
pub fn[D] FabricCoordinator::push_guest_event(
  self : FabricCoordinator[D],
  ev : GuestEvent,
) -> Unit {
  self.guest_events.push(ev)
}

///|
fn[D] FabricCoordinator::hit_chain(
  self : FabricCoordinator[D],
  hit_id : Int32,
) -> Array[Int32] {
  let chain : Array[Int32] = []
  let mut cur = hit_id
  for _ in 0..<64 {
    if cur <= 0 {
      break
    }
    chain.push(cur)
    match self.node_parents.get(cur) {
      Some(p) if p > 0 && p != cur => cur = p
      _ => break
    }
  }
  chain
}

///|
fn[D : ToolkitDriver] FabricCoordinator::sync_input_config(
  self : FabricCoordinator[D],
) -> Unit {
  let cfg = (
    self.elements.focused_id,
    self.nav.active_focus_scope,
    self.keymap.active_binding_count(),
  )
  if self.last_input_config == Some(cfg) {
    return
  }
  self.last_input_config = Some(cfg)
  self.driver.configure_input_and_focus(cfg.0, cfg.1, cfg.2)
}

///|
fn[D : ToolkitDriver] FabricCoordinator::sync_overlay_focus_trap(
  self : FabricCoordinator[D],
) -> Unit {
  let (scope, move_to) = self.nav.resolve_focus_trap(self.elements.focused_id, scope_id => {
    self.elements.tab_stops(scope_root=scope_id).get(0)
  })
  match move_to {
    Some(target) => {
      let km_count = self.keymap.active_binding_count()
      ignore(
        self.elements.focus_node(
          target,
          visible=true,
          focus_scope=scope,
          keymap_count=km_count,
          self.driver,
        ),
      )
      self.last_input_config = Some((self.elements.focused_id, scope, km_count))
    }
    None => self.sync_input_config()
  }
}

///|
fn[D : ToolkitDriver] FabricCoordinator::process_inputs(
  self : FabricCoordinator[D],
  now_ms : Double,
) -> Unit {
  let inputs = self.input_queue
  self.input_queue = []
  let platform = self.driver.platform_kind()
  for ev in inputs {
    match ev {
      PointerDown(hit_id~, ..) => {
        let chain = self.hit_chain(hit_id)
        ignore(self.nav.handle_press_down(hit_id, chain, self.driver))
      }
      PointerMove(hit_id~, ..) => self.hovered_node = hit_id
      PointerUp(hit_id~, ..) => ignore(self.elements.deliver_press(hit_id))
      ScrollDragBegin(scroll_id~) => self.scrolls.drag_begin(scroll_id, now_ms)
      ScrollDragMove(scroll_id~, dx~, dy~) =>
        self.scrolls.drag_move(scroll_id, dx, dy, now_ms)
      ScrollDragEnd(scroll_id~, vx~, vy~) =>
        self.scrolls.drag_end(scroll_id, now_ms, vx_override=vx, vy_override=vy)
      WheelStep(scroll_id~, dx~, dy~) =>
        self.scrolls.wheel_step(scroll_id, dx, dy, now_ms)
      KeyDown(stroke~, repeat~) => {
        let focus_path = self.elements.focus_path()
        let editing = self.elements.is_editing()
        let outcome = self.keymap.dispatch(
          stroke,
          focus_path,
          editing~,
          repeat~,
          platform~,
          claim_target=(target, key_name, rep) => {
            self.elements.claim_key(target, key_name, repeat=rep)
          },
          overlay_escape=() => self.nav.handle_escape(self.driver),
        )
        match outcome {
          Fired(owner_id~, binding_id~, ..) =>
            self.guest_events.push(KeyCommand(owner_id~, binding_id~))
          ConsumedByOverlay => self.sync_overlay_focus_trap()
          _ => ()
        }
      }
      TextEdit(node_id~, text~, edit_count~, composing~) =>
        ignore(
          self.elements.deliver_input_text(
            node_id,
            text,
            edit_count,
            composing~,
          ),
        )
      TextSelection(node_id~, start~, end~) =>
        self.elements.deliver_input_selection(node_id, start, end)
      TextSubmit(node_id~) => self.elements.deliver_input_submit(node_id)
      AxActivate(node_id~, action_name~) =>
        if self.ax.handle_ax_action(node_id, action_name) {
          ignore(self.elements.deliver_press(node_id))
        }
      SystemBack => {
        ignore(self.nav.handle_back(self.has_app_back_handler, self.driver))
        self.sync_overlay_focus_trap()
      }
    }
  }
}

///|
/// Canonical single display-frame tick: inputs -> scrolls -> nav/overlays -> AX -> events.
pub fn[D : ToolkitDriver] FabricCoordinator::step_display_frame(
  self : FabricCoordinator[D],
  now_ms : Double,
) -> DisplayFrameSummary {
  self.frame_seq += 1
  self.process_inputs(now_ms)
  let scrolls_active = self.scrolls.tick_scrolls(now_ms, self.driver)
  let nav_active = self.nav.tick_nav(now_ms, self.driver)
  self.sync_sub_layout_commits()
  self.nav.tick_tooltips(self.hovered_node, now_ms, self.driver)
  self.sync_overlay_focus_trap()
  let ax_updates = self.ax.flush(self.driver)
  let wants_next_frame = scrolls_active || nav_active
  self.driver.request_display_frame(wants_next_frame, now_ms)

  let before_len = self.guest_events.length()
  self.flush_sub_events()
  let emitted_events = self.guest_events.length() - before_len

  { scrolls_active, nav_active, ax_updates, wants_next_frame, emitted_events, }
}

///|
fn[D] FabricCoordinator::flush_sub_events(self : FabricCoordinator[D]) -> Unit {
  self.guest_events.append(self.scrolls.take_events())
  self.guest_events.append(self.nav.take_events())
  self.guest_events.append(self.elements.take_events())
  self.guest_events.append(self.ax.take_events())
}

///|
/// Drain all accumulated semantic `GuestEvent`s from the coordinator and subsystems.
pub fn[D] FabricCoordinator::take_guest_events(
  self : FabricCoordinator[D],
) -> Array[GuestEvent] {
  self.flush_sub_events()
  let out = self.guest_events
  self.guest_events = []
  out
}

///|
/// Clear all retained runtime state across subsystems for hot-reload.
pub fn[D] FabricCoordinator::reset_for_reload(
  self : FabricCoordinator[D],
) -> Unit {
  self.scrolls.reset()
  self.nav.reset()
  self.keymap.root = []
  self.keymap.scoped.clear()
  self.keymap.errors = []
  self.elements.controls.clear()
  self.elements.part_owners.clear()
  self.elements.focus_nodes.clear()
  self.elements.mount_order.clear()
  self.elements.focused_id = 0
  self.elements.focus_visible = false
  self.elements.pending_events = []
  self.ax.desired.clear()
  self.ax.applied.clear()
  self.ax.dirty.clear()
  self.ax.pending_events = []
  self.node_kinds.clear()
  self.node_parents.clear()
  self.node_transforms.clear()
  self.node_opacities.clear()
  self.last_layout_emitted.clear()
  self.node_kinds.set(1, View)
  self.node_parents.set(1, 0)
  self.input_queue.clear()
  self.guest_events.clear()
  self.hovered_node = 0
  self.has_app_back_handler = false
  self.frame_seq = 0
  self.last_input_config = None
}
