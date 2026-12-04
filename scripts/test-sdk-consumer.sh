#!/usr/bin/env bash
# Unpack a packed SDK tarball into a temporary workspace and verify a standalone
# consumer app via moon.work on both --target native and --target js.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

export PATH="${HOME}/.moon/bin:${PATH}"
ROOT="$(pwd)"
if [[ -z "${MOON_HOME:-}" && -d "${ROOT}/../../mbt-platforms/local-registry/moon-home" ]]; then
  export MOON_HOME="$(cd "${ROOT}/../../mbt-platforms/local-registry/moon-home" && pwd)"
fi
unset MOON_REGISTRY_API MOONCAKES_REGISTRY

VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' moon.mod | head -1)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mbt-fabric-sdk-consumer.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

mkdir -p _release
TARBALL="${ROOT}/_release/fabric-${VERSION}.tar.gz"
./scripts/pack-sdk.sh

SDK="fabric-${VERSION}"
tar -xzf "${TARBALL}" -C "${WORK}"

DEMO="${WORK}/hello-consumer"
mkdir -p "${DEMO}"

cat > "${WORK}/moon.work" <<EOF
members = [
  "${SDK}",
  "hello-consumer",
]
EOF

cat > "${DEMO}/moon.mod" <<EOF
name = "demo/hello_consumer"
version = "0.1.0"
import {
  "opraying/fabric@${VERSION}",
}
preferred_target = "native"
supported_targets = "native+js"
EOF

cat > "${DEMO}/moon.pkg" <<'EOF'
import {
  "opraying/fabric/Fabric",
  "opraying/fabric/FabricStyle",
}

pkgtype(kind: "executable")

supported_targets = "native+js"
EOF

cat > "${DEMO}/main.mbt" <<'EOF'
///|
fn main {
  let mock = @Fabric.MockFabricBackend::new()
  let tree = @Fabric.FabricTree::new(mock.to_backend())
  let root = tree.root_id()
  let btn = tree.create_node(@Fabric.PrimitiveKind::SystemControl(@FabricStyle.SystemWidgetKind::Button(@FabricStyle.SystemButtonBezel::AccentPush)))
  tree.set_class(btn, "px-4 py-2 text-sm")
  tree.insert_before(root, btn, None)
  let ops = tree.commit()
  println("mbt-fabric sdk consumer: ok (ops=" + ops.to_string() + ", live=" + mock.live_count().to_string() + ")")
}
EOF

echo "==> native consumer check + run"
NATIVE_OUT="$(cd "${DEMO}" && moon check . --target native --deny-warn >/dev/null && moon run . --target native)"
case "${NATIVE_OUT}" in
  "mbt-fabric sdk consumer: ok ("*) ;;
  *) echo "error: unexpected native output: ${NATIVE_OUT}" >&2; exit 1 ;;
esac

echo "==> js consumer check + run"
JS_OUT="$(cd "${DEMO}" && moon check . --target js --deny-warn >/dev/null && moon run . --target js)"
if [[ "${JS_OUT}" != "${NATIVE_OUT}" ]]; then
  echo "error: js output mismatch: ${JS_OUT} vs ${NATIVE_OUT}" >&2
  exit 1
fi

echo "mbt-fabric sdk consumer: ok (native + js)"
