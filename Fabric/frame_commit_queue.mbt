///|
/// Zero-FFI single-commit frame coalescing queue (`FrameCommitQueue`):
/// coalesces asynchronous visual deliveries (decoded images, canvas bitmaps,
/// text updates) per node key in insertion order with last-write-wins semantics
/// so at most one native transaction commit runs per frame.

///|
/// Coalesces async visual deliveries per `Int32` node key so at most one
/// host transaction commit executes per frame.
pub struct FrameCommitQueue {
  priv order : Array[Int32]
  priv actions : Map[Int32, () -> Unit]
  priv mut total_commits : Int32
  priv mut total_actions : Int32
}

///|
/// Construct an empty `FrameCommitQueue`.
pub fn FrameCommitQueue::new() -> FrameCommitQueue {
  { order: [], actions: Map([]), total_commits: 0, total_actions: 0, }
}

///|
/// Enqueue an async visual update keyed by `key` (last-write-wins within a frame,
/// preserving first-enqueue insertion order).
pub fn FrameCommitQueue::enqueue(
  self : FrameCommitQueue,
  key : Int32,
  action : () -> Unit,
) -> Unit {
  if !self.actions.contains(key) {
    self.order.push(key)
  }
  self.actions.set(key, action)
}

///|
/// Return the number of distinct pending node keys queued for the next commit.
pub fn FrameCommitQueue::pending_len(self : FrameCommitQueue) -> Int32 {
  self.order.length()
}

///|
/// Return the cumulative number of non-empty commits drained.
pub fn FrameCommitQueue::total_commits(self : FrameCommitQueue) -> Int32 {
  self.total_commits
}

///|
/// Return the cumulative number of coalesced actions executed.
pub fn FrameCommitQueue::total_actions(self : FrameCommitQueue) -> Int32 {
  self.total_actions
}

///|
/// Discard all pending unexecuted actions without running them.
pub fn FrameCommitQueue::clear(self : FrameCommitQueue) -> Unit {
  self.order.clear()
  self.actions.clear()
}

///|
/// Drain all coalesced deliveries inside a single `commit_scope` (e.g. a quiet
/// Core Animation transaction or batched DOM/GTK/Win32 commit). Returns the
/// number of executed actions (`0` when empty, without invoking `commit_scope`).
pub fn FrameCommitQueue::drain_in_single_commit(
  self : FrameCommitQueue,
  commit_scope : (() -> Unit) -> Unit,
) -> Int32 {
  if self.order.is_empty() {
    return 0
  }
  let keys = self.order.copy()
  let batch : Array[() -> Unit] = Array(capacity=keys.length())
  for k in keys {
    match self.actions.get(k) {
      Some(act) => batch.push(act)
      None => ()
    }
  }
  self.order.clear()
  self.actions.clear()
  let count = batch.length()
  if count == 0 {
    return 0
  }
  commit_scope(fn() {
    for act in batch {
      act()
    }
  })
  self.total_commits += 1
  self.total_actions += count
  count
}
