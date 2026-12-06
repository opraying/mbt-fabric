///|
/// Native OS input event vocabulary (`HostInputEvent`) and synchronous / frame-driven
/// input queue dispatch for `FabricCoordinator[D]`.

///|
/// Native OS input event queued into `FabricCoordinator::push_input`.
#derive(Eq, @debug.Debug)
pub(all) enum HostInputEvent {
  PointerDown(x~ : Double, y~ : Double, hit_id~ : Int32)
  PointerMove(x~ : Double, y~ : Double, hit_id~ : Int32)
  PointerUp(x~ : Double, y~ : Double, hit_id~ : Int32)
  ContextMenu(x~ : Double, y~ : Double, hit_id~ : Int32)
  Pinch(
    x~ : Double,
    y~ : Double,
    hit_id~ : Int32,
    scale~ : Double,
    phase~ : Int32,
  )
  Rotation(
    x~ : Double,
    y~ : Double,
    hit_id~ : Int32,
    rotation~ : Double,
    phase~ : Int32,
  )
  ScrollDragBegin(scroll_id~ : Int32)
  ScrollDragMove(scroll_id~ : Int32, dx~ : Double, dy~ : Double)
  ScrollDragEnd(scroll_id~ : Int32, vx~ : Double?, vy~ : Double?)
  WheelStep(scroll_id~ : Int32, dx~ : Double, dy~ : Double)
  KeyDown(stroke~ : Keystroke, repeat~ : Bool)
  KeyUp(stroke~ : Keystroke)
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
/// Enqueue a native OS input event for the next display-frame tick or `flush_pending_inputs`.
pub fn[D] FabricCoordinator::push_input(
  self : FabricCoordinator[D],
  ev : HostInputEvent,
) -> Unit {
  self.input_queue.push(ev)
}

///|
/// Immediately process any queued `HostInputEvent`s (such as synchronous IME `TextEdit`s)
/// and flush subsystem `GuestEvent`s without advancing scroll or navigation animations.
pub fn[D : ToolkitDriver] FabricCoordinator::flush_pending_inputs(
  self : FabricCoordinator[D],
  now_ms : Double,
) -> Unit {
  if self.input_queue.is_empty() {
    return
  }
  self.process_inputs(now_ms)
  self.flush_sub_events()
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
      // ContextMenu, Pinch, Rotation, and KeyUp never synthesize primary presses,
      // scroll drags, KeyDown keymap shortcuts, or Tab focus traversal.
      ContextMenu(..) | Pinch(..) | Rotation(..) | KeyUp(..) => ()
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
