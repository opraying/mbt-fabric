///|
/// Headless in-memory `FabricBackend[Int32]` for deterministic unit & integration tests.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub struct MockFabricBackend {
  priv mut next_handle : Int32
  priv live_handles : Map[Int32, PrimitiveKind]
  priv frames : Map[Int32, @Taffy.Rect]
  priv texts : Map[Int32, String]
  priv patches : Array[MountOp[Int32]]
  priv mut batches : Int32
  priv blurred : Array[Int32]
}

///|
/// Create a new `MockFabricBackend`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::new() -> MockFabricBackend {
  {
    next_handle: 100,
    live_handles: Map([]),
    frames: Map([]),
    texts: Map([]),
    patches: [],
    batches: 0,
    blurred: [],
  }
}

///|
/// Return the number of currently live materialized native handles.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::live_count(self : MockFabricBackend) -> Int32 {
  self.live_handles.length()
}

///|
/// Return the number of submitted `MountBatch`es.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::batch_count(self : MockFabricBackend) -> Int32 {
  self.batches
}

///|
/// Return all recorded `MountOp`s across commits.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::recorded_ops(
  self : MockFabricBackend,
) -> Array[MountOp[Int32]] {
  self.patches
}

///|
/// Return the last frame applied to `handle`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::frame_of_handle(
  self : MockFabricBackend,
  handle : Int32,
) -> @Taffy.Rect? {
  self.frames.get(handle)
}

///|
/// Return the list of node IDs passed to `blur`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::blurred_ids(self : MockFabricBackend) -> Array[Int32] {
  self.blurred
}

///|
/// Convert `MockFabricBackend` into a `FabricBackend[Int32]`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn MockFabricBackend::to_backend(
  self : MockFabricBackend,
) -> FabricBackend[Int32] {
  FabricBackend::make(
    alloc_handle=fn(_id, kind) {
      let h = self.next_handle
      self.next_handle += 1
      self.live_handles[h] = kind
      h
    },
    apply_batch=fn(ops) {
      self.batches += 1
      for op in ops {
        self.patches.push(op)
        match op {
          Create(_id, h, kind) => self.live_handles[h] = kind
          Destroy(_id, h) => {
            self.live_handles.remove(h)
            self.frames.remove(h)
            self.texts.remove(h)
          }
          SetFrame(_id, h, rect, _tr, _op) => self.frames[h] = rect
          SetText(_id, h, s) => self.texts[h] = s
          _ => ()
        }
      }
    },
    measure_leaf=fn(_id, _h, kind, aw, _ah) {
      match kind {
        Text => @Taffy.Size::new(width=64.0, height=20.0)
        SystemControl(sys_kind) =>
          @FabricStyle.measure_system_control(MacOS, sys_kind, max_width=aw)
        _ => @Taffy.Size::new(width=40.0, height=24.0)
      }
    },
    blur=fn(id, _h) { self.blurred.push(id) },
  )
}
