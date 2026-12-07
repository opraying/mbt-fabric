///|
fn[Handle] FabricTree::mark_subtree_style_dirty(
  self : FabricTree[Handle],
  node_id : Int32,
) -> Unit {
  match self.nodes.get(node_id) {
    Some(n) => {
      n.style_dirty = true
      n.subtree_style_dirty = true
      let mut cur = n.parent
      for _ in 0..<128 {
        if cur <= 0 {
          break
        }
        match self.nodes.get(cur) {
          Some(p) => {
            if p.subtree_style_dirty {
              break
            }
            p.subtree_style_dirty = true
            if p.parent == cur {
              break
            }
            cur = p.parent
          }
          None => break
        }
      }
    }
    None => ()
  }
  self.tree_dirty = true
}

///|
fn inherited_text_eq(
  a : @FabricStyle.InheritedContext,
  b : @FabricStyle.InheritedContext,
) -> Bool {
  a.text_color == b.text_color &&
  a.font_size == b.font_size &&
  a.font_weight == b.font_weight &&
  a.line_height == b.line_height &&
  a.font_family == b.font_family &&
  a.letter_spacing == b.letter_spacing &&
  a.text_align == b.text_align &&
  a.italic == b.italic
}

///|
fn inherited_to_tw_ctx(
  inh : @FabricStyle.InheritedContext,
  states : UInt32,
  pos_bits : UInt32,
) -> @Tailwind.TwContext {
  {
    ..@Tailwind.TwContext::default(),
    dark: inh.dark,
    window_width: inh.viewport_w,
    window_height: inh.viewport_h,
    container_width: inh.container_w,
    rtl: inh.rtl,
    reduce_motion: inh.reduce_motion,
    states,
    position: pos_bits,
    current_color: inh.text_color.to_u32(),
    safe_area: inh.safe_area,
  }
}

///|
fn[Handle] node_is_elidable(node : ShadowNode[Handle]) -> Bool {
  match node.kind {
    PrimitiveKind::View =>
      @FabricStyle.can_elide_view(
        node.resolved_visuals,
        has_events=!node.event_names.is_empty(),
        tracked_states=node.tracked_states,
      )
    _ => false
  }
}

///|
fn[Handle] FabricTree::resolve_styles_pass(
  self : FabricTree[Handle],
  node_id : Int32,
  inherited : @FabricStyle.InheritedContext,
  pos_bits : UInt32,
  parent_space_x : Double?,
  parent_space_y : Double?,
  force_restyle : Bool,
  env_changed : Bool,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let inputs_unchanged = node.last_inherited == Some(inherited) &&
    node.last_pos_bits == pos_bits &&
    node.last_states == node.states &&
    node.last_space_x == parent_space_x &&
    node.last_space_y == parent_space_y
  if !force_restyle &&
    !env_changed &&
    !node.style_dirty &&
    !node.subtree_style_dirty &&
    inputs_unchanged {
    return
  }
  let mut can_skip_self = false
  if !force_restyle &&
    !node.style_dirty &&
    node.last_pos_bits == pos_bits &&
    node.last_states == node.states &&
    node.last_space_x == parent_space_x &&
    node.last_space_y == parent_space_y {
    match node.last_inherited {
      Some(prev_inh) =>
        if prev_inh == inherited {
          can_skip_self = true
        } else if inherited_text_eq(prev_inh, inherited) &&
          node.resolved_visuals.chrome_mode == @FabricStyle.ChromeMode::Styled &&
          node.base_patch is None &&
          node.inline_patch is None &&
          (
            node_id != self.root_id_val ||
            (
              prev_inh.viewport_w == inherited.viewport_w &&
              prev_inh.viewport_h == inherited.viewport_h
            )
          ) {
          let prev_ctx = inherited_to_tw_ctx(prev_inh, node.states, pos_bits)
          let next_ctx = inherited_to_tw_ctx(inherited, node.states, pos_bits)
          let win_changed = prev_inh.window_active != inherited.window_active
          let needs_cls = self.style_engine.should_restyle(
            node.class_str,
            prev_ctx,
            next_ctx,
            window_active_changed=win_changed,
          )
          let needs_base = self.style_engine.should_restyle(
            node.base_class,
            prev_ctx,
            next_ctx,
            window_active_changed=win_changed,
          )
          if !needs_cls && !needs_base {
            can_skip_self = true
            node.last_inherited = Some(inherited)
            node.last_child_inherited = {
              ..node.last_child_inherited,
              dark: inherited.dark,
              window_active: inherited.window_active,
              reduce_motion: inherited.reduce_motion,
              rtl: inherited.rtl,
              viewport_w: inherited.viewport_w,
              viewport_h: inherited.viewport_h,
              container_w: inherited.container_w,
              safe_area: inherited.safe_area,
            }
          }
        }
      None => ()
    }
  }
  let (child_inherited, space_x_px, space_y_px) = if can_skip_self {
    (node.last_child_inherited, node.last_space_x_out, node.last_space_y_out)
  } else {
    let res = self.style_engine.resolve(
      class_str=node.class_str,
      base_class=node.base_class,
      base_patch?=node.base_patch,
      inline_patch?=node.inline_patch,
      inherited~,
      states=node.states,
      position=pos_bits,
      default_chrome=node.kind.default_chrome(),
      chrome_override?=node.chrome_override,
      parent_space_x?,
      parent_space_y?,
    )
    let next_visuals = self.transitions.sync_target(
      node_id,
      node.committed_visuals,
      res.visuals,
      reduce_motion=self.reduce_motion,
    )
    node.resolved_visuals = next_visuals
    node.tracked_states = res.tracked_states
    let next_layout : @Taffy.LayoutStyle = if node_id == self.root_id_val {
      {
        ..res.layout,
        width: @Taffy.Dimension::length(self.viewport_w),
        height: @Taffy.Dimension::length(self.viewport_h),
      }
    } else {
      res.layout
    }
    if self.layout_tree.style(node.layout_id) != next_layout {
      self.layout_tree.set_style(node.layout_id, next_layout)
    }
    let sx_out : Double? = match res.class_props.space_x {
      Some(Points(v)) => Some(v)
      _ => None
    }
    let sy_out : Double? = match res.class_props.space_y {
      Some(Points(v)) => Some(v)
      _ => None
    }
    node.last_inherited = Some(inherited)
    node.last_child_inherited = res.child_inherited
    node.last_pos_bits = pos_bits
    node.last_states = node.states
    node.last_space_x = parent_space_x
    node.last_space_y = parent_space_y
    node.last_space_x_out = sx_out
    node.last_space_y_out = sy_out
    node.style_dirty = false
    (res.child_inherited, sx_out, sy_out)
  }
  node.subtree_style_dirty = false
  let n_children = node.children.length()
  for i, cid in node.children {
    let mut cpos = 0U
    if i == 0 {
      cpos = cpos | @Tailwind.TW_POS_FIRST
    }
    if i == n_children - 1 {
      cpos = cpos | @Tailwind.TW_POS_LAST
    }
    if i % 2 == 0 {
      cpos = cpos | @Tailwind.TW_POS_ODD
    } else {
      cpos = cpos | @Tailwind.TW_POS_EVEN
    }
    if n_children == 1 {
      cpos = cpos | @Tailwind.TW_POS_ONLY
    }
    let sx = if i > 0 { space_x_px } else { None }
    let sy = if i > 0 { space_y_px } else { None }
    self.resolve_styles_pass(
      cid, child_inherited, cpos, sx, sy, force_restyle, env_changed,
    )
  }
}

///|
fn[Handle : Eq] FabricTree::first_materialized_in(
  self : FabricTree[Handle],
  node_id : Int32,
  parent_handle : Handle,
) -> Handle? {
  guard self.nodes.get(node_id) is Some(node) else { return None }
  if !node.order_dirty && node.mounted_in == Some(parent_handle) {
    match node.handle {
      Some(h) => return Some(h)
      None => ()
    }
  }
  if node_id != self.root_id_val && node_is_elidable(node) {
    for cid in node.children {
      match self.first_materialized_in(cid, parent_handle) {
        Some(h) => return Some(h)
        None => ()
      }
    }
  }
  None
}

///|
fn[Handle : Eq] FabricTree::find_next_materialized_sibling(
  self : FabricTree[Handle],
  siblings : Array[Int32],
  start_index : Int32,
  parent_handle : Handle,
  trailing_anchor : Handle?,
) -> Handle? {
  for j = start_index; j < siblings.length(); j = j + 1 {
    match self.first_materialized_in(siblings[j], parent_handle) {
      Some(h) => return Some(h)
      None => ()
    }
  }
  trailing_anchor
}

///|
fn[Handle : Eq] FabricTree::emit_mount_pass(
  self : FabricTree[Handle],
  node_id : Int32,
  parent_handle : Handle,
  trailing_anchor : Handle?,
  offset_x : Double,
  offset_y : Double,
  rounded : Map[@Taffy.NodeId, @Taffy.LayoutBox],
  ops : Array[MountOp[Handle]],
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  let box = rounded
    .get(node.layout_id)
    .unwrap_or(self.layout_tree.unrounded_layout(node.layout_id))
  let frame : @Taffy.Rect = {
    x: box.x + offset_x,
    y: box.y + offset_y,
    w: box.width,
    h: box.height,
  }
  let elided = node_id != self.root_id_val && node_is_elidable(node)
  if elided {
    // In-place elision: remove old wrapper handle if previously materialized,
    // and reparent children directly into `parent_handle` with accumulated offset.
    match node.handle {
      Some(old_h) => {
        match node.mounted_in {
          Some(prev_parent) => ops.push(Remove(node_id, prev_parent, old_h))
          None => ()
        }
        ops.push(Destroy(node_id, old_h))
        node.handle = None
        node.mounted_in = None
        node.committed_visuals = None
        node.committed_frame = None
      }
      None => ()
    }
    node.order_dirty = false
    for i, cid in node.children {
      let next_anchor = self.find_next_materialized_sibling(
        node.children,
        i + 1,
        parent_handle,
        trailing_anchor,
      )
      self.emit_mount_pass(
        cid,
        parent_handle,
        next_anchor,
        frame.x,
        frame.y,
        rounded,
        ops,
      )
    }
    return
  }
  let h = match node.handle {
    Some(existing) => existing
    None => {
      let created = (self.backend.alloc_handle)(node_id, node.kind)
      node.handle = Some(created)
      ops.push(Create(node_id, created, node.kind))
      created
    }
  }
  if node_id != self.root_id_val &&
    (node.mounted_in != Some(parent_handle) || node.order_dirty) {
    match node.mounted_in {
      Some(prev_parent) => ops.push(Remove(node_id, prev_parent, h))
      None => ()
    }
    ops.push(InsertBefore(node_id, parent_handle, h, trailing_anchor))
    node.mounted_in = Some(parent_handle)
  }
  node.order_dirty = false
  let (vpatch, vchanged) = @FabricStyle.diff_visuals(
    node.committed_visuals,
    node.resolved_visuals,
  )
  if vchanged {
    ops.push(PatchVisuals(node_id, h, vpatch))
    node.committed_visuals = Some(node.resolved_visuals)
  }
  if node.committed_text != Some(node.text) &&
    (node.kind == PrimitiveKind::Text || node.text != "") {
    ops.push(SetText(node_id, h, node.text))
    node.committed_text = Some(node.text)
  }
  if node.kind == PrimitiveKind::Input {
    let next_in = (
      node.input_value,
      node.input_placeholder,
      node.input_editable,
    )
    if node.committed_input != Some(next_in) {
      ops.push(
        SetInput(
          node_id,
          h,
          node.input_value,
          node.input_placeholder,
          node.input_editable,
        ),
      )
      node.committed_input = Some(next_in)
    }
  }
  if node.committed_tracked_states != node.tracked_states {
    ops.push(SetTrackedStates(node_id, h, node.tracked_states))
    node.committed_tracked_states = node.tracked_states
  }
  if node.committed_events != node.event_names {
    ops.push(SetEvents(node_id, h, node.event_names.copy()))
    node.committed_events = node.event_names.copy()
  }
  let tr = node.resolved_visuals.view.transform
  let op = node.resolved_visuals.view.opacity
  if node.committed_frame != Some(frame) ||
    node.committed_transform != Some(tr) ||
    node.committed_opacity != Some(op) {
    ops.push(SetFrame(node_id, h, frame, tr, op))
    node.committed_frame = Some(frame)
    node.committed_transform = Some(tr)
    node.committed_opacity = Some(op)
  }
  for i, cid in node.children {
    let next_anchor = self.find_next_materialized_sibling(
      node.children,
      i + 1,
      h,
      None,
    )
    self.emit_mount_pass(cid, h, next_anchor, 0.0, 0.0, rounded, ops)
  }
}

///|
/// Run the 5-stage deterministic commit pipeline and submit one `MountBatch` to `backend`.
/// Returns the number of `MountOp`s emitted.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle : Eq] FabricTree::commit(self : FabricTree[Handle]) -> Int32 {
  let ops : Array[MountOp[Handle]] = []
  if !self.pending_destroys.is_empty() {
    for pair in self.pending_destroys {
      ops.push(Destroy(pair.0, pair.1))
    }
    self.pending_destroys.clear()
  }
  guard self.nodes.get(self.root_id_val) is Some(root) else {
    if !ops.is_empty() {
      (self.backend.apply_batch)(ops[:])
    }
    return ops.length()
  }
  let root_inh : @FabricStyle.InheritedContext = {
    ..@FabricStyle.InheritedContext::default(),
    dark: self.dark,
    window_active: self.window_active,
    reduce_motion: self.reduce_motion,
    rtl: self.rtl,
    viewport_w: self.viewport_w,
    viewport_h: self.viewport_h,
    container_w: self.viewport_w,
    safe_area: self.safe_area,
  }
  self.resolve_styles_pass(
    self.root_id_val,
    root_inh,
    0U,
    None,
    None,
    self.force_full_restyle,
    self.global_env_dirty,
  )
  self.force_full_restyle = false
  self.global_env_dirty = false
  let lid_to_node : Map[@Taffy.NodeId, ShadowNode[Handle]] = Map([])
  self.nodes.each(fn(_id, n) { lid_to_node[n.layout_id] = n })
  let measure_fn = fn(
    input : @Taffy.LayoutInput,
    lid : @Taffy.NodeId,
    _ctx : @Taffy.LeafContext?,
    _style : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    let aw = match input.available.width {
      Definite(v) => v
      MinContent => 0.0
      MaxContent => self.viewport_w
    }
    let ah = match input.available.height {
      Definite(v) => v
      MinContent => 0.0
      MaxContent => self.viewport_h
    }
    match lid_to_node.get(lid) {
      Some(n) if n.kind.is_leaf() || n.resolved_visuals.uses_intrinsic_measure => {
        let h = match n.handle {
          Some(existing) => existing
          None => {
            let created = (self.backend.alloc_handle)(n.id, n.kind)
            n.handle = Some(created)
            ops.push(Create(n.id, created, n.kind))
            created
          }
        }
        let sz = (self.backend.measure_leaf)(n.id, h, n.kind, aw, ah)
        @Taffy.LayoutOutput::new(width=sz.width, height=sz.height)
      }
      _ => @Taffy.LayoutOutput::zero()
    }
  }
  ignore(
    self.layout_tree.compute_layout_with_measure(
      root.layout_id,
      @Taffy.SizeSpace::definite(width=self.viewport_w, height=self.viewport_h),
      measure_fn,
    ),
  )
  let rounded = self.layout_tree.round_tree_cumulative(
    root.layout_id,
    self.scale_factor,
  )
  let root_h = root.handle.unwrap()
  self.emit_mount_pass(self.root_id_val, root_h, None, 0.0, 0.0, rounded, ops)
  self.tree_dirty = false
  if !ops.is_empty() {
    (self.backend.apply_batch)(ops[:])
  }
  ops.length()
}

///|
/// Advance active `TransitionTracker` animations by `dt_ms` and submit a visual-only `MountBatch`.
/// Returns the number of `MountOp`s emitted.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricTree::step_frame(
  self : FabricTree[Handle],
  dt_ms : Double,
) -> Int32 {
  let updates = self.transitions.step(dt_ms)
  if updates.is_empty() {
    return 0
  }
  let ops : Array[MountOp[Handle]] = []
  for pair in updates {
    let nid = pair.0
    let next_vis = pair.1
    match self.nodes.get(nid) {
      Some(node) if !node.disposed => {
        node.resolved_visuals = next_vis
        match node.handle {
          Some(h) => {
            let (vpatch, vchanged) = @FabricStyle.diff_visuals(
              node.committed_visuals,
              next_vis,
            )
            if vchanged {
              ops.push(PatchVisuals(nid, h, vpatch))
              node.committed_visuals = Some(next_vis)
            }
            match node.committed_frame {
              Some(frame) => {
                let tr = next_vis.view.transform
                let op = next_vis.view.opacity
                if node.committed_transform != Some(tr) ||
                  node.committed_opacity != Some(op) {
                  ops.push(SetFrame(nid, h, frame, tr, op))
                  node.committed_transform = Some(tr)
                  node.committed_opacity = Some(op)
                }
              }
              None => ()
            }
          }
          None => ()
        }
      }
      _ => ()
    }
  }
  if !ops.is_empty() {
    (self.backend.apply_batch)(ops[:])
  }
  ops.length()
}
