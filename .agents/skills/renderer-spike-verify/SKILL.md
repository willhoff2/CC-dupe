---
name: renderer-spike-verify
description: Build and verify the D3D8-to-Vulkan renderer spike in spikes/renderer, including the pixel comparison, the fixed-function assertions, and the D3D8 call-surface gate. Use for any renderer or MoltenVK change.
---

# Verifying the renderer spike

The exit status of the spike is **not** the assertion. The framebuffer readback and a loaded, silent
validation layer are.

## Build (Linux, software Vulkan)

```sh
sudo apt-get install -y clang cmake ninja-build libvulkan-dev vulkan-validationlayers \
    glslang-tools mesa-vulkan-drivers
ls /usr/share/vulkan/icd.d/lvp_icd*.json                                      # lavapipe present
test -f /usr/share/vulkan/explicit_layer.d/VkLayer_khronos_validation.json    # layer present
cmake -S spikes/renderer -B build/spike -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build/spike
```

Ubuntu 22.04 works, but **not** with jammy's Vulkan headers (1.3.204): they predate
`VK_KHR_portability_enumeration` and cannot compile the MoltenVK portability opt-in. Point CMake at
pinned headers instead of skipping the box:

```sh
git clone --depth 1 -b v1.3.280 https://github.com/KhronosGroup/Vulkan-Headers ~/vk-headers
cmake -S spikes/renderer -B build/spike -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CXX_COMPILER=clang++-14 -DVulkan_INCLUDE_DIR=$HOME/vk-headers/include
```

On a box whose blueprint already provisioned the pinned headers, passing their include directory as a
flag configures and builds the same way — check `$VULKAN_HEADERS_INCLUDE` first and fall back to the
checkout itself, because the variable is not exported in every shell and a bare `-I` makes configure
die in `find_package(Vulkan)`:

```sh
/usr/bin/cmake -S spikes/renderer -B build/spike -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DSPIKE_USE_SDL2=OFF -DCMAKE_CXX_COMPILER=clang++-14 \
  -DCMAKE_CXX_FLAGS="-I${VULKAN_HEADERS_INCLUDE:-$HOME/vulkan-headers/include}"
/usr/bin/cmake --build build/spike
```

Use `/usr/bin/cmake` explicitly here. If a session installed the pip `cmake==4.1.2` that the audio
gate needs (see `native-port-measure`), it shadows the system one on `PATH` and its `FindVulkan`
fails with `Could NOT find Vulkan (missing: Vulkan_LIBRARY) (found version "1.3.204")` even though
`/usr/lib/x86_64-linux-gnu/libvulkan.so` is installed; jammy's 3.22 configures the spike fine. Delete
`build/spike` before retrying so no CMake 4 cache is left behind.

On jammy the lavapipe manifest is `lvp_icd.x86_64.json`, not `lvp_icd.json`:
`VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.x86_64.json`.

## Assert on pixels

```sh
python3 scripts/ci/check-spike-render.py \
  --binary build/spike/zh-renderer-spike \
  --reference spikes/renderer/docs/spike-triangle.png \
  --out spike.png
build/spike/zh-feature-probe
build/spike/zh-fixedfunc-tests --validation
build/spike/zh-resource-lock-tests --validation
ZH_SPIKE_NO_VIEW_SWIZZLE=1 build/spike/zh-fixedfunc-tests --validation
ZH_SPIKE_NO_VIEW_SWIZZLE=1 build/spike/zh-resource-lock-tests --validation
python3 scripts/ci/check-hidpi-scale.py --binary build/spike/zh-hidpi-tests
python3 scripts/ci/check-backend-coverage.py
```

`check-hidpi-scale.py` is the HiDPI rule: the default colour target, the viewport, the scissor and
the readback follow the window's backing scale in pixels while the mouse and the GUI stay in points
(`docs/porting/hidpi-scale.md`). It injects scales of 2.00, 1.00 and 1.25 because no Linux display
has one — at scale 1 the presentation blit is an identity copy and the pre-fix half-resolution code
passes. **The injected scale is not a Retina answer.** On a Mac with a Retina panel run the real
thing, which reads `NSWindow.backingScaleFactor` off the actual display:

```sh
spikes/renderer/tools/macos-window-check.sh          # includes zh-hidpi-tests-cocoa --window
build/spike/zh-hidpi-tests-cocoa --window --min-scale 2.0    # or on its own
```

Key routing through the real Cocoa pump (no spike build needed): Escape, the arrows and the other
plain keys must reach the seam's queue without AppKit's `noResponderFor:keyDown:` alert sound, and
Cmd-Q must still quit (`docs/porting/cocoa-key-routing.md`). It also checks that every event's
`Time_Ms` is on `timeGetTime()`'s clock (`docs/porting/event-clock.md`); that half can only fail on
a Mac that has slept since boot, and the test prints the two clocks' offset so a run says whether it
could tell them apart. It needs the window to become key, so run it on an unlocked login session; it
takes keyboard focus while it runs:

```sh
python3 scripts/macos-cocoa-key-routing-test.py --require-display
```

Typing into a real text box of the running game (`docs/porting/text-entry.md` has the setup; it works
on a locked screen):

```sh
python3 scripts/macos-text-entry-probe.py --run-dir <run dir> --executable zh --out /tmp/text.json
```

The SDL2 backend's half of the same clock check, which the `window-seam-linux` job runs under Xvfb
(it needs `libsdl2-dev`, a loadable `libvulkan` and an X server, or `xvfb-run`):

```sh
CLANGXX=clang++-18 python3 scripts/native-sdl2-event-clock-test.py --require-display
```

The spike also carries a measured staging ceiling, a draw-capacity floor and two derived counts, all
gated in the `renderer-spike-linux` job and all part of a measurement sweep. Both binary gates need
`XDG_RUNTIME_DIR` set to a private directory and no `DISPLAY`, and their `--self-check` additionally
proves each gate *rejects* the defect it was written against (per-resource staging before the pool;
the fixed 64-draw descriptor cap that silently dropped the 65th draw before the growable allocator),
so a pass means the gate can still catch a regression:

```sh
mkdir -p /tmp/xdgrt && chmod 700 /tmp/xdgrt
XDG_RUNTIME_DIR=/tmp/xdgrt DISPLAY= python3 scripts/ci/check-staging-cost.py \
  --binary build/spike/zh-staging-workload --self-check
XDG_RUNTIME_DIR=/tmp/xdgrt DISPLAY= python3 scripts/ci/check-draw-capacity.py \
  --binary build/spike/zh-draw-capacity --self-check
XDG_RUNTIME_DIR=/tmp/xdgrt DISPLAY= python3 scripts/ci/check-untyped-vertex-buffer.py \
  --binary build/spike/zh-untyped-vb
XDG_RUNTIME_DIR=/tmp/xdgrt DISPLAY= python3 scripts/ci/check-resource-lifetime.py \
  --binary build/spike/zh-resource-lifetime
python3 spikes/renderer/tools/d3d8-lock-scan.py --check
python3 spikes/renderer/tools/surface-lock-audit.py --check
```

`check-draw-capacity.py` is the per-frame draw resource limit: every draw gets its own descriptor
set and uniform slice, and a pass reads `4096 draws per frame ... 0 dropped and 0 aliased` with the
validation layer loaded and silent. Its floor lives in `docs/porting/ci-baselines/draw-capacity.json`;
regenerate it with `--update`, never by hand (`docs/porting/draws-per-frame.md`).

`check-untyped-vertex-buffer.py` is the FVF-0 / vertex-declaration path: one untyped vertex buffer
drawn through 4 fixed-function FVFs and 3 `D3DVSD_*` declarations, every tile classified from the
readback, the layout-less draw refused and counted. It runs its own two negative controls
(`ZH_RENDER_NO_UNTYPED_VB=1`, `ZH_RENDER_NO_VERTEX_DECLARATION=1`) and requires both to fail
(`docs/porting/untyped-vertex-buffers.md`).

`check-bc-textures.py --binary build/spike/zh-bc-textures` is the block-compressed texture path:
DXT1/DXT3/DXT5 created as real BC1/BC2/BC3 images with five mip levels, written through the lock at
block pitch (`ceil(w/4) * 8 or 16` bytes per row of blocks, on every level), a block-aligned sub-rect
rewritten, a half-block sub-rect refused, one level read back byte-exact, nine draws classified from
the readback. Its negative control is `ZH_RENDER_NO_BLOCK_COMPRESSED=1`, under which the device must
report no BC format, creation must be refused, and the workload must fail for that reason
(`docs/porting/block-compressed-textures.md`).

`check-resource-lifetime.py --binary build/spike/zh-resource-lifetime` is the D3D8 lifetime
contract: 300 frames of 8 text-like textures each (image surface, lockable texture,
`Get_Surface_Level`, `Copy_Rects`, draw, texel readback, release), with `live_textures` /
`live_surfaces` required back at their bound, created == destroyed, `retired_pending == 0`, and
the `Get_Surface_Level` cost not growing. Its negative control is `ZH_RENDER_NO_RESOURCE_DESTROY=1`
(no backend destroy at refcount zero, i.e. the leak), which must fail on live-count growth
(`docs/porting/renderer-resource-lifetime.md`).

A validation message is a failure even when the pixels are right. The failure class to expect:
a texture's image and a `GetSurfaceLevel` surface viewing it are two names for one image, so any
path that transitions the image directly (`Update_Texture`, the CopyRects upload) must record the
new layout on both — otherwise a read either side of it barriers from a layout the image left, and
only the layer notices. Probe it as `read -> Update_Texture -> read`; each half alone is silent.

If the validation layer is not loaded, the run silently proceeds unvalidated and proves nothing —
check that it was.

## Keep the D3D8 surface contained

```sh
python3 scripts/ci/check-d3d8-surface.py
python3 scripts/ci/check-backend-coverage.py
```

Run **both**. The human-readable enumerations behind them are
`python3 spikes/renderer/tools/d3d8-surface-scan.py` (every direct site, by file) and
`python3 spikes/renderer/tools/backend-coverage-scan.py` (sites per `RenderBackendClass` method);
CI prints both into the step summary, so when a gate fails those are the listings to read.

One new D3D8 call site is recorded in three separate checked-in files, and each one
fails on its own push if you only run the first gate: the direct-call allowlist
(`spikes/renderer/tools/d3d8-direct-allowlist.json`), the classification map
(`backend-coverage-map.json`, which requires every reached method to have a category) and the
coverage baseline (`backend-coverage-baseline.json`, which counts sites per method). Adding
`d3dx8texcreate.cpp` in #86 cost three CI round trips exactly this way.

The direct-call budget is enforced in both directions: a new unbudgeted direct
`D3DDevice->Method(...)` fails the gate, and so does a stale allowlist entry. D3D8 calls belong only
in the `DX8CALL*` macros, inside `WW3D2/d3d8renderbackend.cpp` (the D3D8 side of the
`RenderBackendClass` seam), and in `WW3D2/d3dx8texcreate.cpp`, which is d3dx8.lib's own creation
entry points off Windows and is budgeted with that reason.

## macOS / MoltenVK

The `renderer-spike-macos` CI job runs on `macos-15` — `macos-14` aborts inside
`MVKPhysicalDevice::initMetalFeatures` against the runner's paravirtualised Metal device. Locally:
build with `-DSPIKE_USE_SDL2=OFF`, then

```sh
eval "$(python3 scripts/ci/vulkan_manifests.py --require-layer --print-env)"
```

which writes copies of Homebrew's validation-layer and MoltenVK manifests with **absolute**
`library_path` values under `build/vulkan-manifests/` and prints the `VK_LAYER_PATH` and
`VK_ICD_FILENAMES` that select them. `--require-layer` fails loudly when the layer is not installed.

`DYLD_LIBRARY_PATH` is not the recipe and must not be used as one: SIP strips `DYLD_*` from the
environment when it execs `/bin/bash` or `/usr/bin/python3`, so every `scripts/ci/*.py` gate that
launches a spike binary lost the layer, and Homebrew's manifest naming its dylib relatively then
either failed with `VK_ERROR_LAYER_NOT_PRESENT` (-6) or, worse, ran unvalidated and reported
`validation messages: 0`. `VK_LAYER_PATH`/`VK_ICD_FILENAMES` survive the exec, and the Python gates
call `vulkan_manifests.child_environment()` themselves so a direct `python3 scripts/ci/...` run is
already correct. `validation messages: 0` is only evidence when the same run also printed
`validation layer: loaded` — the spikes print it, and the gates require it.

**The CI macOS runner has a paravirtualised GPU.** Its check asserts that `vkCreateInstance` succeeds
against a portability driver and that the readback is within a loose tolerance. It does **not** prove
rasterisation parity or performance on real Apple Silicon. Never present it as hardware verification.
