///|
/// Cross-platform native UI primitive vocabulary for `FabricTree`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
#derive(Eq, Hash, @debug.Debug)
pub(all) enum PrimitiveKind {
  Root
  View
  Text
  Image
  Scroll
  Input
  Overlay
  Stack
  Canvas
  GpuSurface
  WebView
  SystemControl(@FabricStyle.SystemWidgetKind)
  Custom(String)
}

///|
/// Return the default `ChromeMode` for a `PrimitiveKind`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn PrimitiveKind::default_chrome(
  self : PrimitiveKind,
) -> @FabricStyle.ChromeMode {
  match self {
    SystemControl(kind) =>
      @FabricStyle.ChromeMode::System(@FabricStyle.SystemChromeSpec::new(kind))
    _ => @FabricStyle.ChromeMode::Styled
  }
}

///|
/// Return `true` when `self` is a leaf primitive measured by text/image/OS-control intrinsic sizing.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn PrimitiveKind::is_leaf(self : PrimitiveKind) -> Bool {
  match self {
    Text | Image | Input | SystemControl(_) | Canvas | GpuSurface | WebView =>
      true
    _ => false
  }
}

///|
/// Ordered mounting transaction operations emitted once per `FabricTree::commit()`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
#derive(Eq, @debug.Debug)
pub(all) enum MountOp[Handle] {
  Create(Int32, Handle, PrimitiveKind)
  InsertBefore(Int32, Handle, Handle, Handle?)
  Remove(Int32, Handle, Handle)
  Destroy(Int32, Handle)
  SetFrame(Int32, Handle, @Taffy.Rect, @FabricStyle.Transform2D, Double)
  PatchVisuals(Int32, Handle, @FabricStyle.VisualPatch)
  SetText(Int32, Handle, String)
  SetInput(Int32, Handle, String, String, Bool)
  SetTrackedStates(Int32, Handle, UInt32)
  SetEvents(Int32, Handle, Array[String])
}

///|
/// Minimal backend contract implemented by OS platform drivers (`AppKit`, `UIKit`, `GTK4`,
/// `Android`, `Win32`, `DOM`, `Holt ToolkitDriver`, or `MockFabricBackend`).
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub struct FabricBackend[Handle] {
  alloc_handle : (Int32, PrimitiveKind) -> Handle
  apply_batch : (ArrayView[MountOp[Handle]]) -> Unit
  measure_leaf : (Int32, Handle, PrimitiveKind, Double, Double) -> @Taffy.Size
  blur : (Int32, Handle) -> Unit
}

///|
/// Construct a `FabricBackend[Handle]`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn[Handle] FabricBackend::make(
  alloc_handle~ : (Int32, PrimitiveKind) -> Handle,
  apply_batch~ : (ArrayView[MountOp[Handle]]) -> Unit,
  measure_leaf~ : (Int32, Handle, PrimitiveKind, Double, Double) -> @Taffy.Size = fn(
    _,
    _,
    _,
    _,
    _,
  ) {
    @Taffy.Size::zero()
  },
  blur~ : (Int32, Handle) -> Unit = fn(_, _) { () },
) -> FabricBackend[Handle] {
  { alloc_handle, apply_batch, measure_leaf, blur, }
}

///|
/// Node specification kind used when mounting `FabricTree` via `opraying/reconciler`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
#derive(Eq, @debug.Debug)
pub(all) struct FabricNodeSpec {
  kind : PrimitiveKind
  chrome : @FabricStyle.ChromeMode?
}

///|
/// Construct a `FabricNodeSpec`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
pub fn FabricNodeSpec::make(
  kind : PrimitiveKind,
  chrome? : @FabricStyle.ChromeMode,
) -> FabricNodeSpec {
  { kind, chrome, }
}

///|
/// Typed property value carried by `opraying/reconciler` `SpecNode` props into `FabricTree`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
#derive(Eq, @debug.Debug)
pub(all) enum FabricProp {
  ClassName(String)
  BaseClass(String)
  BasePatch(@FabricStyle.StylePatch)
  InlinePatch(@FabricStyle.StylePatch)
  Chrome(@FabricStyle.ChromeMode)
  Text(String)
  Value(String)
  Placeholder(String)
  Editable(Bool)
  Disabled(Bool)
  Checked(Bool)
  Selected(Bool)
}

///|
/// Event payload dispatched from a platform driver into `opraying/reconciler` via `FabricTree`.
#deprecated("use FabricCoordinator + ToolkitDriver", skip_current_package=true)
#derive(Eq, @debug.Debug)
pub(all) enum FabricEvent {
  Press
  TextChange(String)
  Toggle(Bool)
  Focus(Bool)
  Custom(String)
}
