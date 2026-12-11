///|
/// Closed-form curve math for the non-compositor `TransitionTracker` fallback:
/// damped harmonic springs in all three damping regimes and CSS `cubic-bezier()`
/// timing functions.
///
/// Exact mathematical parity with `@MotionCore.Spring::motion` and
/// `@MotionCore.solve_x` in `opraying/motion` (kept FFI-free in `mbt-fabric`
/// because `mbt-fabric` is strict Ring-0 `native+js`). Bypassed whenever a
/// compositor `HostMotionOps` backend is attached.

///|
/// Normalized progress (`0.0` at rest start, settling at `1.0`, may overshoot)
/// of a damped spring `t_sec` seconds after release, with initial normalized
/// `velocity` (progress units per second). Exact for under-, critically and
/// over-damped springs.
pub fn spring_progress(
  stiffness : Double,
  damping : Double,
  mass : Double,
  t_sec : Double,
  velocity~ : Double = 0.0,
) -> Double {
  if t_sec <= 0.0 {
    return 0.0
  }
  let m = if mass > 0.0 { mass } else { 1.0 }
  let k = if stiffness > 0.0 { stiffness } else { 180.0 }
  let c = if damping > 0.0 { damping } else { 0.0 }
  let w0 = (k / m).sqrt()
  let zeta = c / (2.0 * (k * m).sqrt())
  // y(t): remaining displacement, y(0) = 1, y'(0) = -velocity.
  let y = if zeta < 1.0 - 1.0e-9 {
    let wd = w0 * (1.0 - zeta * zeta).sqrt()
    @math.exp(-zeta * w0 * t_sec) *
    (
      @math.cos(wd * t_sec) +
      (zeta * w0 - velocity) / wd * @math.sin(wd * t_sec)
    )
  } else if zeta <= 1.0 + 1.0e-9 {
    @math.exp(-w0 * t_sec) * (1.0 + (w0 - velocity) * t_sec)
  } else {
    let s = (zeta * zeta - 1.0).sqrt()
    let r1 = -w0 * (zeta - s)
    let r2 = -w0 * (zeta + s)
    let a = (-velocity - r2) / (r1 - r2)
    a * @math.exp(r1 * t_sec) + (1.0 - a) * @math.exp(r2 * t_sec)
  }
  1.0 - y
}

///|
/// Seconds until the spring's envelope decays to `epsilon` of its travel.
pub fn spring_settle_sec(
  stiffness : Double,
  damping : Double,
  mass : Double,
  epsilon~ : Double = 1.0e-3,
) -> Double {
  let m = if mass > 0.0 { mass } else { 1.0 }
  let k = if stiffness > 0.0 { stiffness } else { 180.0 }
  let w0 = (k / m).sqrt()
  let zeta = damping / (2.0 * (k * m).sqrt())
  // Envelope amplitude over decay rate. Near critical damping the envelope
  // is (1 + w0 t) e^(-w0 t), bounded here by an amplitude of 10.
  let (amp, decay) = if zeta <= 0.0 {
    return 4.0
  } else if zeta < 1.0 {
    let a = 1.0 / (1.0 - zeta * zeta).sqrt()
    (if a > 10.0 { 10.0 } else { a }, zeta * w0)
  } else {
    let s = (zeta * zeta - 1.0).sqrt()
    let a = if s < 0.05 { 10.0 } else { (zeta + s) / (2.0 * s) }
    (if a > 10.0 { 10.0 } else { a }, w0 * (zeta - s))
  }
  let t = @math.ln(amp / epsilon) / decay
  if t > 4.0 {
    4.0
  } else if t < 0.05 {
    0.05
  } else {
    t
  }
}

///|
fn bezier_axis(p1 : Double, p2 : Double, s : Double) -> Double {
  let u = 1.0 - s
  3.0 * u * u * s * p1 + 3.0 * u * s * s * p2 + s * s * s
}

///|
/// Evaluate CSS `cubic-bezier(x1, y1, x2, y2)` at input progress `x` in `[0, 1]`.
pub fn cubic_bezier_progress(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  x : Double,
) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  if x >= 1.0 {
    return 1.0
  }
  let mut lo = 0.0
  let mut hi = 1.0
  for _i in 0..<40 {
    let mid = (lo + hi) * 0.5
    if bezier_axis(x1, x2, mid) < x {
      lo = mid
    } else {
      hi = mid
    }
  }
  bezier_axis(y1, y2, (lo + hi) * 0.5)
}

///|
/// Parsed CSS transition timing function.
#derive(Eq, @debug.Debug)
pub(all) enum TimingFn {
  /// No `ease-*` utility: the engine default (`1 - (1 - x)^3`).
  Default
  Linear
  Bezier(Double, Double, Double, Double)
}

///|
fn parse_css_number(s : StringView) -> Double? {
  let t = s.trim()
  if t.is_empty() {
    return None
  }
  let padded : String = if t.has_prefix(".") {
    "0" + t.to_owned()
  } else if t.has_prefix("-.") {
    "-0" + t.to_owned().replace(old="-", new="")
  } else {
    t.to_owned()
  }
  Some(@string.parse_double(padded)) catch {
    _ => None
  }
}

///|
/// Parse a CSS timing-function string as produced by Tailwind `ease-*`
/// (`linear`, `ease`, `ease-in`, `ease-out`, `ease-in-out`,
/// `cubic-bezier(x1, y1, x2, y2)`). Unknown strings (`initial`, `steps()`…)
/// fall back to `Default`.
pub fn TimingFn::parse(raw : String?) -> TimingFn {
  guard raw is Some(s) else { return Default }
  let t = s.trim().to_owned()
  if t == "linear" || t == "ease-linear" {
    return Linear
  }
  if t == "ease" {
    return Bezier(0.25, 0.1, 0.25, 1.0)
  }
  if t == "ease-in" {
    return Bezier(0.42, 0.0, 1.0, 1.0)
  }
  if t == "ease-out" {
    return Bezier(0.0, 0.0, 0.58, 1.0)
  }
  if t == "ease-in-out" {
    return Bezier(0.42, 0.0, 0.58, 1.0)
  }
  if t.has_prefix("cubic-bezier(") && t.has_suffix(")") {
    let inner = t.replace(old="cubic-bezier(", new="").replace(old=")", new="")
    let nums : Array[Double] = []
    for part in inner.split(",") {
      match parse_css_number(part) {
        Some(v) => nums.push(v)
        None => return Default
      }
    }
    if nums.length() == 4 {
      let x1 = if nums[0] < 0.0 {
        0.0
      } else if nums[0] > 1.0 {
        1.0
      } else {
        nums[0]
      }
      let x2 = if nums[2] < 0.0 {
        0.0
      } else if nums[2] > 1.0 {
        1.0
      } else {
        nums[2]
      }
      return Bezier(x1, nums[1], x2, nums[3])
    }
  }
  Default
}

///|
/// Evaluate the timing function at linear progress `x` in `[0, 1]`.
pub fn TimingFn::eval(self : TimingFn, x : Double) -> Double {
  match self {
    Default => {
      let inv = 1.0 - x
      1.0 - inv * inv * inv
    }
    Linear => x
    Bezier(x1, y1, x2, y2) => cubic_bezier_progress(x1, y1, x2, y2, x)
  }
}
