///|
/// Virtualized list slot pool, variable-extent offset queries, and sticky-header ranges.

///|
/// Slot state for virtualized cell recycling.
#derive(Eq, @debug.Debug)
pub(all) struct VirtualSlot {
  slot : Int32
  cell_id : Int32
  mut index : Int32?
  mut rendered : Int32?
  mut spare : Bool
}

///|
/// Active sticky header pin interval along the scroll axis.
#derive(Eq, @debug.Debug)
pub(all) struct StickyRange {
  index : Int32
  cell_id : Int32
  start : Double
  end : Double
}

///|
/// Retained virtualized list state tracking variable item extents, recycled slots,
/// sticky headers, and tail-following behavior.
pub(all) struct VirtualListState {
  list_id : Int32
  mut count : Int32
  mut estimated_size : Double
  mut gap : Double
  mut padding_start : Double
  mut padding_end : Double
  mut horizontal : Bool
  mut follow_end_threshold : Double?
  mut following_tail : Bool
  mut sizes : Array[Double]
  mut sticky_indices : Array[Int32]
  slots : Array[VirtualSlot]
  by_index : Map[Int32, Int32]
  free_slots : Array[Int32]
  mut active_sticky : Array[StickyRange]
  mut load_more_sent_at : Int32?
}

///|
/// Construct a `VirtualListState` for list node `list_id`.
pub fn VirtualListState::new(
  list_id : Int32,
  count~ : Int32 = 0,
  estimated_size~ : Double = 50.0,
  gap~ : Double = 0.0,
  padding_start~ : Double = 0.0,
  padding_end~ : Double = 0.0,
  horizontal~ : Bool = false,
  follow_end_threshold~ : Double? = None,
  sticky_indices~ : Array[Int32] = [],
) -> VirtualListState {
  let est = if estimated_size > 1.0 { estimated_size } else { 50.0 }
  let sizes : Array[Double] = []
  for _ in 0..<count {
    sizes.push(-1.0)
  }
  let sorted_sticky = sticky_indices.copy()
  sorted_sticky.sort()
  {
    list_id,
    count,
    estimated_size: est,
    gap,
    padding_start,
    padding_end,
    horizontal,
    follow_end_threshold,
    following_tail: follow_end_threshold is Some(_),
    sizes,
    sticky_indices: sorted_sticky,
    slots: [],
    by_index: Map([]),
    free_slots: [],
    active_sticky: [],
    load_more_sent_at: None,
  }
}

///|
/// Return the measured or estimated extent of item `i`.
pub fn VirtualListState::item_extent(
  self : VirtualListState,
  i : Int32,
) -> Double {
  if i < 0 || i >= self.sizes.length() {
    self.estimated_size
  } else {
    let s = self.sizes[i]
    if s > 0.0 {
      s
    } else {
      self.estimated_size
    }
  }
}

///|
/// Return the cumulative start offset of `index` along the scroll axis.
pub fn VirtualListState::item_offset(
  self : VirtualListState,
  index : Int32,
) -> Double {
  let mut pos = self.padding_start
  let limit = if index < self.count { index } else { self.count }
  for i in 0..<limit {
    pos = pos + self.item_extent(i) + self.gap
  }
  pos
}

///|
/// Return the total content length of the list including gaps and padding.
pub fn VirtualListState::content_len(self : VirtualListState) -> Double {
  if self.count == 0 {
    return self.padding_start + self.padding_end
  }
  let mut total = self.padding_start + self.padding_end
  for i in 0..<self.count {
    total = total + self.item_extent(i)
    if i + 1 < self.count {
      total = total + self.gap
    }
  }
  total
}

///|
/// Register a reusable cell node `(slot, cell_id)` in this list's slot pool.
pub fn VirtualListState::add_slot(
  self : VirtualListState,
  slot : Int32,
  cell_id : Int32,
) -> Unit {
  for s in self.slots {
    if s.slot == slot {
      return
    }
  }
  self.slots.push({ slot, cell_id, index: None, rendered: None, spare: true, })
  self.free_slots.push(slot)
}

///|
fn VirtualListState::find_slot_idx(
  self : VirtualListState,
  slot : Int32,
) -> Int32? {
  for i, s in self.slots {
    if s.slot == slot {
      return Some(i)
    }
  }
  None
}

///|
fn VirtualListState::unbind_slot(
  self : VirtualListState,
  slot_arr_idx : Int32,
) -> Int32? {
  let s = self.slots[slot_arr_idx]
  match s.index {
    None => None
    Some(prev) => {
      s.index = None
      s.spare = true
      self.by_index.remove(prev)
      if !self.free_slots.contains(s.slot) {
        self.free_slots.push(s.slot)
      }
      Some(s.cell_id)
    }
  }
}

///|
fn VirtualListState::bind_index(
  self : VirtualListState,
  index : Int32,
) -> (Int32, Int32)? {
  if self.by_index.contains(index) {
    return None
  }
  let slot_id = match self.free_slots.pop() {
    Some(s) => s
    None => {
      // No free pre-registered slot; synthesize deterministic virtual slot id.
      let next_slot = self.slots.length()
      let synthetic_cell = self.list_id * 1000 + next_slot + 1
      self.slots.push({
        slot: next_slot,
        cell_id: synthetic_cell,
        index: None,
        rendered: None,
        spare: true,
      })
      next_slot
    }
  }
  match self.find_slot_idx(slot_id) {
    None => None
    Some(si) => {
      let s = self.slots[si]
      s.index = Some(index)
      s.rendered = Some(index)
      s.spare = false
      self.by_index.set(index, s.slot)
      Some((s.slot, s.cell_id))
    }
  }
}

///|
/// Compute inclusive item index range `[first, last]` overlapping `[start, end)`.
pub fn VirtualListState::items_in(
  self : VirtualListState,
  start : Double,
  end : Double,
) -> (Int32, Int32)? {
  if self.count == 0 {
    return None
  }
  let mut pos = self.padding_start
  let mut first = -1
  let mut last = -1
  for i in 0..<self.count {
    let ext = self.item_extent(i)
    let item_end = pos + ext
    if item_end > start && pos < end {
      if first < 0 {
        first = i
      }
      last = i
    }
    pos = item_end + self.gap
    if pos >= end && last >= 0 {
      break
    }
  }
  if first < 0 {
    None
  } else {
    Some((first, last))
  }
}

///|
/// Active sticky header index at `offset` (largest sticky index <= top of viewport).
pub fn VirtualListState::active_sticky_index(
  self : VirtualListState,
  offset : Double,
) -> Int32? {
  let mut active : Int32? = None
  for s in self.sticky_indices {
    if s < 0 || s >= self.count {
      continue
    }
    if self.item_offset(s) > offset {
      break
    }
    active = Some(s)
  }
  active
}

///|
/// Compute active `StickyRange` pin intervals at scroll `offset`.
pub fn VirtualListState::compute_sticky_ranges(
  self : VirtualListState,
  offset : Double,
) -> Array[StickyRange] {
  let out : Array[StickyRange] = []
  let active = self.active_sticky_index(offset)
  for s in self.sticky_indices {
    if s < 0 || s >= self.count {
      continue
    }
    let bound_to_cell = self.by_index.contains(s) || active == Some(s)
    if !bound_to_cell {
      continue
    }
    match self.by_index.get(s) {
      None => ()
      Some(slot_id) =>
        match self.find_slot_idx(slot_id) {
          None => ()
          Some(si) => {
            let cell_id = self.slots[si].cell_id
            let start = self.item_offset(s)
            let size = self.item_extent(s)
            let mut next_sticky : Int32? = None
            for cand in self.sticky_indices {
              if cand > s && cand < self.count {
                next_sticky = Some(cand)
                break
              }
            }
            let end = match next_sticky {
              Some(n) => (self.item_offset(n) - size).max(start)
              None => @double.infinity
            }
            out.push({ index: s, cell_id, start, end, })
          }
        }
    }
  }
  out
}

///|
/// Return currently bound `(slot, cell_id, item_index)` triples sorted by `item_index`.
pub fn VirtualListState::bound_items(
  self : VirtualListState,
) -> Array[(Int32, Int32, Int32)] {
  let out : Array[(Int32, Int32, Int32)] = []
  for s in self.slots {
    match s.index {
      Some(idx) => out.push((s.slot, s.cell_id, idx))
      None => ()
    }
  }
  out.sort_by((a, b) => a.2.compare(b.2))
  out
}

///|
/// Return the cell IDs of currently unbound spare slots.
pub fn VirtualListState::spare_cell_ids(
  self : VirtualListState,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for s in self.slots {
    if s.spare {
      out.push(s.cell_id)
    }
  }
  out
}
