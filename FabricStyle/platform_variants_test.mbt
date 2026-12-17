///|
test "FabricStyle resolves platform variants against Tailwind's platform source" {
  let inherited = @FabricStyle.InheritedContext::default()
  let classes = "p-1 mobile:p-2 ios:p-3 macos:p-4"
  @Tailwind.set_platform_source(fn() { ("ios", false) })
  let ios = @FabricStyle.StyleEngine::new().resolve(
    class_str=classes,
    inherited~,
  )
  @Tailwind.set_platform_source(fn() { ("android", false) })
  let android = @FabricStyle.StyleEngine::new().resolve(
    class_str=classes,
    inherited~,
  )
  @Tailwind.set_platform_source(fn() { ("macos", true) })
  let macos = @FabricStyle.StyleEngine::new().resolve(
    class_str=classes,
    inherited~,
  )
  @Tailwind.clear_platform_source()
  let unknown = @FabricStyle.StyleEngine::new().resolve(
    class_str=classes,
    inherited~,
  )
  assert_eq(ios.layout.padding.top, 12.0)
  assert_eq(android.layout.padding.top, 8.0)
  assert_eq(macos.layout.padding.top, 16.0)
  assert_eq(unknown.layout.padding.top, 4.0)
  assert_true((ios.deps & @FabricStyle.TW_DEP_PLATFORM) != 0U)
}
