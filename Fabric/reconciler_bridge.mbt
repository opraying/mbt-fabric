///|
/// Turnkey `opraying/reconciler` host adapter over `FabricTree[Handle]`.
/// Supports O(1) `node_id` lookup, single-commit `begin_commit`/`end_commit` batching,
/// controlled input guards (`value`, `checked`), and auto-blur on unmount/park.

///|
/// Build a `@Reconciler.ReconcilerHost` driving `self`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle : Eq] FabricTree::reconciler_host(
  self : FabricTree[Handle],
) -> @Reconciler.ReconcilerHost[Int32, FabricNodeSpec, FabricProp, FabricEvent] {
  @Reconciler.ReconcilerHost::make(
    create=fn(spec) { self.create_node(spec.kind, chrome?=spec.chrome) },
    insert_before=fn(parent, child, anchor) {
      self.insert_before(parent, child, anchor)
    },
    remove=fn(parent, child) { self.remove_child(parent, child) },
    destroy=fn(node) { self.destroy_node(node) },
    set_prop=fn(node, _key, val) {
      match val {
        ClassName(c) => self.set_class(node, c)
        BaseClass(c) => self.set_base_class(node, c)
        BasePatch(p) => self.set_base_patch(node, Some(p))
        InlinePatch(p) => self.set_inline_patch(node, Some(p))
        Chrome(c) => self.set_chrome_mode(node, Some(c))
        Text(t) => self.set_text(node, t)
        Value(v) => self.set_input(node, value=v)
        Placeholder(p) => self.set_input(node, placeholder=p)
        Editable(e) => self.set_input(node, editable=e)
        Disabled(d) =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_DISABLED, d)
        Checked(c) =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_CHECKED, c)
        Selected(s) =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_SELECTED, s)
      }
    },
    remove_prop=fn(node, key) {
      match key {
        "class" => self.set_class(node, "")
        "base_class" => self.set_base_class(node, "")
        "base_patch" => self.set_base_patch(node, None)
        "inline_patch" => self.set_inline_patch(node, None)
        "chrome" => self.set_chrome_mode(node, None)
        "text" => self.set_text(node, "")
        "value" => self.set_input(node, value="")
        "placeholder" => self.set_input(node, placeholder="")
        "editable" => self.set_input(node, editable=true)
        "disabled" =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_DISABLED, false)
        "checked" =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_CHECKED, false)
        "selected" =>
          self.set_node_state_flag(node, @Tailwind.TW_STATE_SELECTED, false)
        _ => ()
      }
    },
    set_events=fn(node, evs) {
      let names : Array[String] = []
      for pair in evs {
        names.push(pair.0)
      }
      self.set_events(node, names[:])
    },
    blur=fn(node) {
      if self.focused_id == Some(node) {
        self.set_focused(None)
      }
      match self.handle_of(node) {
        Some(h) => (self.backend.blur)(node, h)
        None => ()
      }
    },
    begin_commit=fn() { () },
    end_commit=fn() { ignore(self.commit()) },
    is_controlled_prop=fn(spec, key) {
      match spec.kind {
        Input => key == "value"
        SystemControl(Switch) | SystemControl(Checkbox) => key == "checked"
        _ => false
      }
    },
    node_id=fn(id) { id },
  )
}
