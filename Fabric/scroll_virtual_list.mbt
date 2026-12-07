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
/// Optional grid layout parameters enabling `LazyGrid` on `VirtualListState`
/// (cells in the same row share the same `y` offset, aligned via `grid_row_start`).
#derive(Eq, @debug.Debug)
pub(all) struct GridGeometry {
  columns : Int32
  min_cell_width : Double
  col_spacing : Double
  row_spacing : Double
  cell_height : Double
}

///|
/// Construct a normalized `GridGeometry` (clamping `columns >= 1` and non-negative spacings).
pub fn GridGeometry::new(
  columns~ : Int32 = 2,
  min_cell_width~ : Double = 0.0,
  col_spacing~ : Double = 0.0,
  row_spacing~ : Double = 0.0,
  cell_height~ : Double = 0.0,
) -> GridGeometry {
  {
    columns: if columns < 1 {
      1
    } else {
      columns
    },
    min_cell_width: if min_cell_width > 0.0 {
      min_cell_width
    } else {
      0.0
    },
    col_spacing: if col_spacing > 0.0 {
      col_spacing
    } else {
      0.0
    },
    row_spacing: if row_spacing > 0.0 {
      row_spacing
    } else {
      0.0
    },
    cell_height: if cell_height > 0.0 {
      cell_height
    } else {
      0.0
    },
  }
}

///|
/// Compute the effective column count for `container_width` (adaptive when `min_cell_width > 0`).
pub fn GridGeometry::resolve_columns(
  self : GridGeometry,
  container_width : Double,
) -> Int32 {
  if self.min_cell_width <= 0.0 || container_width <= 0.0 {
    return if self.columns < 1 { 1 } else { self.columns }
  }
  let denom = self.min_cell_width + self.col_spacing
  if denom <= 0.0 {
    return 1
  }
  let cols = ((container_width + self.col_spacing) / denom).floor().to_int()
  if cols < 1 {
    1
  } else {
    cols
  }
}

///|
/// Retained virtualized list state tracking variable item extents, recycled slots,
/// sticky headers, optional `LazyGrid` geometry, and tail-following behavior.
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
  mut grid : GridGeometry?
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
  grid~ : GridGeometry? = None,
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
    grid,
    slots: [],
    by_index: Map([]),
    free_slots: [],
    active_sticky: [],
    load_more_sent_at: None,
  }
}

///|
/// Align item index `i` to the first item in its grid row (identity for 1D lists).
pub fn VirtualListState::grid_row_start(
  self : VirtualListState,
  i : Int32,
) -> Int32 {
  if i <= 0 {
    return 0
  }
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      i / cols * cols
    }
    None => i
  }
}

///|
/// Return the inclusive last item index in `i`'s grid row (clamped to `count - 1`).
pub fn VirtualListState::grid_row_end(
  self : VirtualListState,
  i : Int32,
) -> Int32 {
  if self.count <= 0 {
    return 0
  }
  let max_idx = self.count - 1
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      let end = self.grid_row_start(i) + cols - 1
      if end > max_idx {
        max_idx
      } else {
        end
      }
    }
    None => if i > max_idx { max_idx } else if i < 0 { 0 } else { i }
  }
}

///|
fn VirtualListState::grid_row_extent(
  self : VirtualListState,
  row_start : Int32,
  g : GridGeometry,
) -> Double {
  if g.cell_height > 0.0 {
    return g.cell_height
  }
  let row_end = self.grid_row_end(row_start)
  let mut max_h = 0.0
  for idx = row_start; idx <= row_end; idx = idx + 1 {
    let h = self.item_extent(idx)
    if h > max_h {
      max_h = h
    }
  }
  max_h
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
/// In `LazyGrid` mode, all cells in the same row share the exact same `y` offset.
pub fn VirtualListState::item_offset(
  self : VirtualListState,
  index : Int32,
) -> Double {
  let limit = if index < self.count { index } else { self.count }
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      let row_gap = if g.row_spacing > 0.0 { g.row_spacing } else { self.gap }
      let target_row_start = self.grid_row_start(limit)
      let mut pos = self.padding_start
      let mut row_start = 0
      while row_start < target_row_start {
        pos = pos + self.grid_row_extent(row_start, g) + row_gap
        row_start += cols
      }
      pos
    }
    None => {
      let mut pos = self.padding_start
      for i in 0..<limit {
        pos = pos + self.item_extent(i) + self.gap
      }
      pos
    }
  }
}

///|
/// Return the total content length of the list/grid including gaps and padding.
pub fn VirtualListState::content_len(self : VirtualListState) -> Double {
  if self.count == 0 {
    return self.padding_start + self.padding_end
  }
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      let row_gap = if g.row_spacing > 0.0 { g.row_spacing } else { self.gap }
      let mut total = self.padding_start + self.padding_end
      let mut row_start = 0
      while row_start < self.count {
        total = total + self.grid_row_extent(row_start, g)
        if row_start + cols < self.count {
          total = total + row_gap
        }
        row_start += cols
      }
      total
    }
    None => {
      let mut total = self.padding_start + self.padding_end
      for i in 0..<self.count {
        total = total + self.item_extent(i)
        if i + 1 < self.count {
          total = total + self.gap
        }
      }
      total
    }
  }
}

///|
/// Compute the 2D layout `Rect` of item `index` within a container of width/height `cross_extent`.
pub fn VirtualListState::item_rect(
  self : VirtualListState,
  index : Int32,
  cross_extent : Double,
) -> Rect {
  let y = self.item_offset(index)
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      let col = if index >= 0 { index % cols } else { 0 }
      let avail = (cross_extent - g.col_spacing * (cols - 1).to_double()).max(
        0.0,
      )
      let cell_w = avail / cols.to_double()
      let x = col.to_double() * (cell_w + g.col_spacing)
      let h = self.grid_row_extent(self.grid_row_start(index), g)
      if self.horizontal {
        Rect::new(x=y, y=x, w=h, h=cell_w)
      } else {
        Rect::new(x~, y~, w=cell_w, h~)
      }
    }
    None => {
      let ext = self.item_extent(index)
      if self.horizontal {
        Rect::new(x=y, y=0.0, w=ext, h=cross_extent)
      } else {
        Rect::new(x=0.0, y~, w=cross_extent, h=ext)
      }
    }
  }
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
/// In `LazyGrid` mode, aligns boundaries to full grid rows (`grid_row_start`..`grid_row_end`).
pub fn VirtualListState::items_in(
  self : VirtualListState,
  start : Double,
  end : Double,
) -> (Int32, Int32)? {
  if self.count == 0 {
    return None
  }
  match self.grid {
    Some(g) => {
      let cols = if g.columns < 1 { 1 } else { g.columns }
      let row_gap = if g.row_spacing > 0.0 { g.row_spacing } else { self.gap }
      let mut pos = self.padding_start
      let mut first = -1
      let mut last = -1
      let mut row_start = 0
      while row_start < self.count {
        let ext = self.grid_row_extent(row_start, g)
        let row_end_pos = pos + ext
        if row_end_pos > start && pos < end {
          if first < 0 {
            first = self.grid_row_start(row_start)
          }
          last = self.grid_row_end(row_start)
        }
        pos = row_end_pos + row_gap
        if pos >= end && last >= 0 {
          break
        }
        row_start += cols
      }
      if first < 0 {
        None
      } else {
        Some((first, last))
      }
    }
    None => {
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
  }
}

///|
/// Hit-test the item index at `(main_offset, cross_offset)` within `cross_extent`.
pub fn VirtualListState::hit_index_at(
  self : VirtualListState,
  main_offset : Double,
  cross_offset~ : Double = 0.0,
  cross_extent~ : Double = 0.0,
) -> Int32? {
  match self.items_in(main_offset, main_offset + 1.0e-3) {
    None => None
    Some((first, last)) =>
      match self.grid {
        Some(g) => {
          let row_start = self.grid_row_start(first)
          let cols = if g.columns < 1 { 1 } else { g.columns }
          let col = if cross_extent > 0.0 && cols > 1 {
            let avail = (cross_extent - g.col_spacing * (cols - 1).to_double()).max(
              0.0,
            )
            let stride = avail / cols.to_double() + g.col_spacing
            let raw = if stride > 0.0 {
              (cross_offset / stride).floor().to_int()
            } else {
              0
            }
            if raw < 0 {
              0
            } else if raw >= cols {
              cols - 1
            } else {
              raw
            }
          } else {
            0
          }
          let cand = row_start + col
          if cand <= last {
            Some(cand)
          } else {
            Some(last)
          }
        }
        None => Some(first)
      }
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
