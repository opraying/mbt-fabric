///|
/// Pure-MoonBit continuous rounded-corner multi-line text selection polygon builder
/// (ported from Loom's `SelectionShape`): snaps inter-line gaps to the midline,
/// traces merged outer contours, prunes duplicate/collinear vertices, and computes
/// adaptive corner radii for both convex outer and concave inner transitions.

///|
/// A single vertex of a closed selection contour paired with its adaptive corner fillet radius.
#derive(Eq, @debug.Debug)
pub(all) struct SelectionCorner {
  x : Double
  y : Double
  radius : Double
}

///|
/// A closed selection polygon whose vertices carry per-corner adaptive fillet radii.
#derive(Eq, @debug.Debug)
pub(all) struct SelectionPolygon {
  corners : Array[SelectionCorner]
}

///|
priv struct LineBox {
  left : Double
  right : Double
  mut top : Double
  mut bottom : Double
}

///|
fn sel_dist(ax : Double, ay : Double, bx : Double, by : Double) -> Double {
  let dx = bx - ax
  let dy = by - ay
  (dx * dx + dy * dy).sqrt()
}

///|
fn prune_polygon_vertices(
  pts : Array[(Double, Double)],
) -> Array[(Double, Double)] {
  let eps = 1.0e-4
  let dedup : Array[(Double, Double)] = []
  for p in pts {
    if dedup.is_empty() {
      dedup.push(p)
    } else {
      let last = dedup[dedup.length() - 1]
      if (p.0 - last.0).abs() > eps || (p.1 - last.1).abs() > eps {
        dedup.push(p)
      }
    }
  }
  while dedup.length() > 1 {
    let first = dedup[0]
    let last = dedup[dedup.length() - 1]
    if (first.0 - last.0).abs() <= eps && (first.1 - last.1).abs() <= eps {
      ignore(dedup.pop())
    } else {
      break
    }
  }
  let mut cur = dedup
  let mut changed = true
  while changed && cur.length() >= 3 {
    changed = false
    let n = cur.length()
    let next : Array[(Double, Double)] = []
    for i = 0; i < n; i = i + 1 {
      let prev = cur[(i + n - 1) % n]
      let p = cur[i]
      let nxt = cur[(i + 1) % n]
      let cross = (p.0 - prev.0) * (nxt.1 - p.1) -
        (p.1 - prev.1) * (nxt.0 - p.0)
      if cross.abs() <= eps {
        changed = true
      } else {
        next.push(p)
      }
    }
    cur = next
  }
  if cur.length() < 3 {
    []
  } else {
    cur
  }
}

///|
fn build_run_polygon(
  run : Array[LineBox],
  max_radius : Double?,
) -> SelectionPolygon? {
  if run.is_empty() {
    return None
  }
  let mut min_h = run[0].bottom - run[0].top
  let raw : Array[(Double, Double)] = []
  for b in run {
    let h = b.bottom - b.top
    if h < min_h {
      min_h = h
    }
    raw.push((b.right, b.top))
    raw.push((b.right, b.bottom))
  }
  for i = run.length() - 1; i >= 0; i = i - 1 {
    let b = run[i]
    raw.push((b.left, b.bottom))
    raw.push((b.left, b.top))
  }
  let verts = prune_polygon_vertices(raw)
  let n = verts.length()
  if n < 3 {
    return None
  }
  let default_r = if min_h > 0.0 { min_h * 0.25 } else { 0.0 }
  let base_r = match max_radius {
    Some(r) => if r < 0.0 { 0.0 } else { r.min(default_r) }
    None => default_r
  }
  let corners : Array[SelectionCorner] = Array(capacity=n)
  for i = 0; i < n; i = i + 1 {
    let prev = verts[(i + n - 1) % n]
    let p = verts[i]
    let nxt = verts[(i + 1) % n]
    let d_prev = sel_dist(prev.0, prev.1, p.0, p.1)
    let d_next = sel_dist(p.0, p.1, nxt.0, nxt.1)
    let r = base_r.min((d_prev * 0.5).min(d_next * 0.5))
    corners.push({ x: p.0, y: p.1, radius: r, })
  }
  Some({ corners, })
}

///|
/// Build continuous rounded-corner selection polygons from line `rects`.
/// Adjacent lines that overlap horizontally with vertical gap `<= 0.5 * min(h1, h2)`
/// are snapped to their midline and merged into a single bubble-like polygon.
pub fn build_selection_polygons(
  rects : ArrayView[Rect],
  max_radius? : Double,
) -> Array[SelectionPolygon] {
  let boxes : Array[LineBox] = []
  for r in rects {
    if r.w > 0.0 && r.h > 0.0 {
      boxes.push({ left: r.x, right: r.x + r.w, top: r.y, bottom: r.y + r.h, })
    }
  }
  if boxes.is_empty() {
    return []
  }
  for i = 1; i < boxes.length(); i = i + 1 {
    let key = boxes[i]
    let key_mid = (key.top + key.bottom) * 0.5
    let mut j = i - 1
    while j >= 0 && (boxes[j].top + boxes[j].bottom) * 0.5 > key_mid {
      boxes[j + 1] = boxes[j]
      j -= 1
    }
    boxes[j + 1] = key
  }
  let out : Array[SelectionPolygon] = []
  let mut run : Array[LineBox] = [boxes[0]]
  for i = 1; i < boxes.length(); i = i + 1 {
    let prev = run[run.length() - 1]
    let cur = boxes[i]
    let horiz_overlap = prev.right.min(cur.right) > prev.left.max(cur.left)
    let gap = cur.top - prev.bottom
    let min_h = (prev.bottom - prev.top).min(cur.bottom - cur.top)
    if horiz_overlap && gap <= 0.5 * min_h {
      let mid = (prev.bottom + cur.top) * 0.5
      prev.bottom = mid
      cur.top = mid
      run.push(cur)
    } else {
      match build_run_polygon(run, max_radius) {
        Some(poly) => out.push(poly)
        None => ()
      }
      run = [cur]
    }
  }
  match build_run_polygon(run, max_radius) {
    Some(poly) => out.push(poly)
    None => ()
  }
  out
}
