// Zero-FFI cross-platform native widget scheduling ("Fabric") & dual-mode styling engine (`native + js`).
// Shared by `opraying/ui-native` and `holt`.

name = "opraying/fabric"

version = "0.5.25"

repository = "https://github.com/opraying/mbt-fabric"

readme = "README.md"

license = "Apache-2.0"

keywords = [
  "fabric",
  "style",
  "tailwind",
  "taffy",
  "reconciler",
  "native",
  "ui",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Zero-FFI cross-platform retained UI shadow tree, 5-stage frame commit scheduler, and dual-mode (custom-styled + OS system-chrome) Tailwind v4 cascade & transition engine"

import {
  "opraying/colors@0.4.2",
  "opraying/taffy@0.3.15",
  "opraying/tailwind@0.5.12",
}
