///|
fn opacity_visuals(
  opacity : Double,
  timing : String?,
) -> @FabricStyle.NodeVisuals {
  {
    ..@FabricStyle.NodeVisuals::default(),
    view: { ..@FabricStyle.ViewVisuals::default(), opacity, },
    transition: Some(@TailwindTokens.TransitionSpec::new(duration_ms=100.0)),
    transition_timing: timing,
  }
}

///|
fn opacity_at_half(timing : String?) -> Double {
  let tracker = @FabricStyle.TransitionTracker::new()
  ignore(
    tracker.sync_target(
      1,
      Some(opacity_visuals(0.0, timing)),
      opacity_visuals(1.0, timing),
    ),
  )
  let updates = tracker.step(50.0)
  updates[0].1.view.opacity
}

///|
test "TransitionTracker consumes ease-* timing" {
  // No ease utility: engine default cubic ease-out, 1 - 0.5^3.
  assert_true((opacity_at_half(None) - 0.875).abs() < 1.0e-9)
  assert_true((opacity_at_half(Some("linear")) - 0.5).abs() < 1.0e-9)
  // ease-in (Tailwind v4): slow start, well under linear at the midpoint.
  let ease_in = opacity_at_half(Some("cubic-bezier(0.4, 0, 1, 1)"))
  assert_true(ease_in < 0.4)
}
