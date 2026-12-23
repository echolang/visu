# visu: modern GPU core (Vulkan + Metal)

## Context

visu's graphics core is a compile-time protocol (`GpuProtocol`, `src/graphics/state.eco`) that is a literal OpenGL 4.1 command list: bind-then-mutate resources, per-draw raster state, glClear masks, shader compile/link by id, renderbuffers, framebuffer 0 as the backbuffer. The Metal arm (`src/graphics/metal/`) survives only by emulating GL: a fake `uint32` handle table, fake VAOs, deferred clears turned into load actions, a PSO baked at draw time, asserts on blend / colour mask / MRT / mipmaps, one command buffer per frame with no frames-in-flight protection.

The `echolang/libvulkan` binding is already a dependency but unused. The goal is to remodel the device layer around the explicit-API model (device, command recording, immutable pipelines, explicit render passes with load/store ops, frames in flight, slot-based binding) so Vulkan and Metal are first-class and the render graph can grow barriers, MRT, compute and readback.

### Decisions (user-confirmed)

- **OpenGL is dropped.** `src/graphics/opengl/`, the `libopengl` dependency, GL-only tests and `gl::ReadPixels` readback go away.
- **Compile-time backend selection stays.** Same type names behind `#[if]`. Metal arm = `#[if: os == darwin && !VISU_BACKEND_VULKAN]`, Vulkan arm = `#[else]`. `VISU_BACKEND_METAL` is retired. Both arms declare `: DeviceProtocol` / `: RenderEncoderProtocol` so a missing method fails at the class.
- **Resource API may break freely; the graph shape stays.** `Pipeline` / `Frame` / `Pool` / `Pass` / `Context`, `ShaderCollection` / `ShaderRef`, `QuadRenderer.pass()`, `ClearPass`, Quickstart `Options` closures keep their shape.
- **Vulkan first**, Metal follows on the same contract in the same plan.
- **libvulkan changes are done by the user in parallel** and assumed available: loader alias fallback (promoted commands resolve under KHR names on 1.2 drivers), extension name constants for `VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_KHR_timeline_semaphore`, `VK_KHR_copy_commands2`, `VK_EXT_extended_dynamic_state`, union arms restored (`ClearValue(depth:, stencil:)`), optional `vk::resolved(name)`.

### Environment facts (verified)

- glslangValidator / glslc / spirv-cross in /usr/local/bin; php available.
- MoltenVK: only `/usr/local/lib/libMoltenVK.dylib` (1.2.5, Oct 2023, reports 1.2.261) advertising `VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_KHR_copy_commands2`, `VK_KHR_timeline_semaphore`, `VK_KHR_portability_subset`. `VULKAN_SDK` points at a missing directory; no validation layer installed. The Vulkan arm targets **1.2 + those extensions** and uses 1.3 core when present.
- Git: working tree clean except the five untracked docs (`AGENTS.md`, `CODESTYLE.md`, `README.md`, `TODO.md`, `PLAN_MODERNIZE.md`); the earlier batch is commit `62a875d`.
- **libglfw's Vulkan surface API is uncommitted** in `/Users/mariodoring/Developer/echolibs/libglfw` (`src/support.eco`: `initVulkanLoader`, `getInstanceProcAddress`, `getPhysicalDevicePresentationSupport`, `createWindowSurface`, `getCocoaWindow`; plus `src/glfw.eco`, `gen/emit.eco`, `tests/header.eco`). The vendored 0.1.0 has none of it. This gates Vulkan bring-up.
- libmetal HEAD has one unreleased commit after v0.1.1 (typed `ptr<mtl_*>` handles, internal only).

### Execution checklist

Work order. One phase green before the next. Graph dark until draws work. Metal dark until Vulkan is the contract. Prefer `echoc build` over `echoc run`.

- [x] **0 Housekeeping.** Commit docs, `gpu-core` branch, vendor sibling-lib symlinks, record `echoc test` baselines.

Baseline (`gpu-core` after docs commit, GL default, vendored libs, 2026-09-06): **300 tests passed** (`echoc test`, glfw group included — this machine has a display). Pixel ranges that become Vulkan expectations:

| Check | Bottom-left / sample | Notes |
|---|---|---|
| UV-quad + blue tint (`b ≈ 0.5`) | r&lt;16, g&lt;16, 100&lt;b&lt;160 | gpupass, quad, quadrenderer, program, uniformbuffer, vertex |
| Fullscreen blit of 0.5 red | 100&lt;r&lt;160, g&lt;16 | fullscreen |
| Solid red draw | r&gt;240, g&lt;16 | vertex range / instance |
| UV top-right | r&gt;240, g&gt;240, 100&lt;b&lt;160 | quad corners |
- [x] **1a Shader tool.** `tools/shaders.php`: SPIR-V, drop GLSL 330, reflection, `#pragma visu variant`, `--bake`, `--check`.
- [x] **1b Artifacts.** Move includes to `resources/shader/include/visu`, regenerate `.spv`/`.metal`/`shaders.manifest`. Generated `.glsl` kept until Phase 2 so the GL glfw tests still load; the tool no longer emits them. GL build 299 tests passed (dropped `loader_baked_visu_includes`).
- [x] **2a Types + manifest.** Drop OpenGL, darken graph/Metal, `src/graphics/device/` shared types. **Gate:** libglfw surface API + libvulkan KHR alias fallback on the symlink path.
- [x] **2b Vulkan device.** Instance/device/swapchain/frame ring/memory ring. No Buffer/Texture/PSO yet.
- [x] **2c OS + clear.** `Window`/`surface`/`init`/`hints`; `examples/clear` = `beginFrame` → clear → `end` → `swap`. Live resize / minimise / close. This MoltenVK does not support `VK_KHR_synchronization2`; barriers/submit use core 1.0. `Device.shutdown()` before `glfwTerminate`.
- [x] **3a XPC spike.** `tests/graphics/pipeline_create.eco`, opt-in `--define VISU_XPC_SPIKE`. **Verdict (macOS / MoltenVK 1.2.5):** `echoc test` fork dies at `vkCreateGraphicsPipelines` with `XPC_ERROR_CONNECTION_INVALID` / `VK_ERROR_INITIALIZATION_FAILED` (shader library compile). Pixel checks cannot live in `echoc test` on this Mac — Phase 5 runs them in-process via `examples/gpucheck`. Linux can keep them as `#[group: "glfw"]` tests. Shader modules themselves create fine; only pipeline compile hits XPC. In-process (`echoc build` / examples) is fine: libvulkan `triangle --frames 2` exit 0.
- [x] **3b Draw stack.** Host ring + dedicated buffers, set-0 dynamic UBOs, PSO cache from `GpuPass`+formats, encoder bind/draw, `Buffer`/`Texture`/`Sampler`/`ShaderProgram.link`, `GpuPass`/`Mesh`. Texture upload / `bindTexture` / mipmaps still later (3c does not need them). Dedicated alloc per buffer rather than a packed arena.
- [x] **3c Shader example.** `examples/shader` graph-free (`beginRender` + `GpuPass.draw`). UV gradient tinted blue. `echoc build -m examples --target shader --define VISU_FINITE` exit 0.
- [x] **4 Graph.** Restore globs; `Context.beginRender`, `requestClear`, barriers; pipeline + shader examples on `QuadRenderer.pass()`. `echoc test` 243 passed (scheduler 10 + frame/clear/context). `echoc build -m examples --target pipeline|shader --define VISU_FINITE` then run exit 0. Notes: `shaderSuffix()` stays `'spv'` until Phase 6 (Vulkan-only compile); assigning `PixelFormat` into `PixelFormat?` crashes LLVM so `TargetFormats.depth` is left unset; `bindTexture` + dummy 1×1 + set-1 pool is in.
- [x] **5 Tests.** Quickstart `beginFrame`, `Device.readback`, `gpucontext` + `checks/` + `gpucheck`. `echoc test` 260 passed (pixel `test` blocks `#[if: os != darwin]` — fork/XPC). `echoc build -m examples --target gpucheck --debug` then run: all 9 checks ok. `echoc build -m examples --target quickstart --define VISU_FINITE`. Note: `enc->upload` copies `T` to a local before `&` — `&$params` on a generic `const T&` is the wrong address.
- [x] **6 Metal.** New arm on `DeviceProtocol`. Darwin default; `--define VISU_BACKEND_VULKAN` forces MoltenVK. `metal_old` deleted. libmetal 0.1.1 + `Texture.getBytes` (local, sibling and vendor). Blend / write mask / `generateMipmaps` still stubbed until libmetal 0.2. `echoc test` 257 passed (Metal; 3 shader-compile tests skipped, XPC). `echoc test --define VISU_BACKEND_VULKAN` 260 passed. `gpucheck` ok on both arms. Examples `clear|pipeline|shader|quickstart --define VISU_FINITE` exit 0 on Metal. Notes: `ShaderModuleHandle.$fn` (`function` is reserved); initializer `guard else { }` must not use a trailing `};`.
- [x] **7 Cleanup.** Grep leftovers (comments only; `GpuPass` stays). Rewrote README/AGENTS/CODESTYLE/TODO (local, untracked). Dropped `libopengl` from both locks by hand. Sibling range bumps (`libglfw ^0.1.1`, `libmetal ^0.2`, `libvulkan ^0.2`) wait on those tags; `epm update` is skipped while `vendor/echolang/libglfw` is a sibling symlink. visu itself is `0.2.0`.

Do not: keep OpenGL compiling after 2a; rewrite Metal before 6; mix graph bugs with pipeline bugs (shader stays graph-free in 3).

---

## Part A: Design of the device layer

Namespace stays `visu::graphics` (file path is layout, per CODESTYLE).

### A1. Guiding choices

| Topic | Choice | Why |
|---|---|---|
| Backend split | `Device` and `RenderEncoder` are per-backend classes (same names behind `#[if]`). Resource classes `Buffer`, `Texture`, `Sampler`, `ShaderModule`, `ShaderProgram` are **shared** and hold a per-backend `*Handle` struct | Lifetime logic written once; no uint32 handle tables; "missing method fails at the class" preserved |
| Pipeline objects | PSO **cached by key on first `setPipeline`** inside an open encoder; key = `GpuPass.key()` + encoder `TargetFormats` | `QuadRenderer.pass()` only knows a `TargetRef`; formats are known at execute, not at `ready()`. This is what the Metal arm already does |
| Dynamic vs baked state | Dynamic on both: viewport, scissor, cull, front face, depth test/write/compare. Baked: shaders, vertex layout, blend, colour write mask, topology, attachment formats, sample count | Intersection of Vulkan dynamic state (core + `VK_EXT_extended_dynamic_state`) with Metal encoder state |
| Uniforms | Everything through a **per-frame host-visible ring** with dynamic offsets. `UniformBuffer` becomes a per-frame `push` into the ring | No in-place writes while a frame is in flight |
| Textures | Vulkan set 1 combined image samplers from a per-frame descriptor pool, one set per distinct binding tuple; Metal direct `setFragmentTexture` | Push descriptors are an extension, avoided |
| Pacing | `FRAMES_IN_FLIGHT = 2`; fence per slot (Vulkan); `waitUntilCompleted` on the slot's previous command buffer (Metal, no shim change) | One constant to bump to 3 |
| Present | `Device.beginFrame()` before building the `Pipeline`, `Device.endFrame()` called by `Window.swap()` | Backbuffer texture must exist when `Pipeline` imports it |
| Barriers | `Texture.state : ResourceState` tracked on the shared class; `Pipeline.execute` transitions declared reads to `.shaderRead` before each pass; `beginRender` transitions attachments; Metal `transition` is a no-op | The graph already knows reads/writes through `IoSink` |
| Deferred destruction | `destroy*` appends to the current slot's retire list, flushed after that slot's fence in `beginFrame` | `Pool.collect()` and `ShaderRef.forget()` may destroy objects an in-flight command buffer still reads |
| Shaders | Offline only. Vulkan `name.vert.spv`; Metal `name.vert.metal`. Permutations compiled offline into `name+variant.*`. Runtime text preprocessing deleted | SPIR-V cannot be text-preprocessed; no runtime glslang |
| Clip conventions | Vulkan negative-height viewport so NDC +Y is up and CCW is front; depth 0..1 on both; texture origin top-left on both | One shader source, no flips |

### A2. Shared types (`src/graphics/device/`)

Constants (`limits.eco`): `FRAMES_IN_FLIGHT = 2`, `UNIFORM_SLOTS = 4` (set 0), `TEXTURE_SLOTS = 8` (set 1), `MAX_COLOR_TARGETS = 4`, `VERTEX_BINDING = 0`, `INSTANCE_BINDING = 1`, `METAL_UNIFORM_BASE = 2` (must equal `MTL_UNIFORM_BASE` in tools/shaders.php).

```echo
public enum PixelFormat { case rgba8; case bgra8; case rgba8Srgb; case rgba16f; case rgba32f; case r8; case r16f; case r32f; case rg16f; case depth32f; case depth32fStencil8; }
public enum IndexType { case uint16; case uint32; }
public enum Topology { case points; case lines; case lineStrip; case triangles; case triangleStrip; }   // replaces DrawMode; lineLoop/triangleFan dropped (no Metal equivalent)
public enum SampleCount { case one; case four; }
public enum ResourceState { case undefined; case colorTarget; case depthTarget; case shaderRead; case transferSrc; case transferDst; case present; }
public enum BufferUsage { case vertex; case index; case uniform; case storage; }
public struct BufferDesc { public BufferUsage $usage; public uint64 $bytes; public string $label = ''; }      // always device-local
public const uint32 TEXTURE_SAMPLED = 1;  TEXTURE_RENDER_TARGET = 2;  TEXTURE_TRANSFER_SRC = 4;  TEXTURE_TRANSFER_DST = 8;
public struct TextureDesc { PixelFormat $format = .rgba8; int32 $width; int32 $height; int32 $mips = 1; uint32 $usage = TEXTURE_SAMPLED | TEXTURE_TRANSFER_DST; SampleCount $samples = .one; string $label = ''; const function isDepth() : bool; }
public struct SamplerDesc { Filter $min = .linear; Filter $mag = .linear; Wrap $wrapS = .clampToEdge; Wrap $wrapT = .clampToEdge; const function key() : string; }
public enum LoadOp { case load; case clear; case dontCare; }
public enum StoreOp { case store; case dontCare; }
public struct ColorTarget { Texture $texture; LoadOp $load = .load; StoreOp $store = .store; Vec4 $clear; }
public struct DepthTarget { Texture $texture; LoadOp $load = .load; StoreOp $store = .store; float32 $clearDepth = 1.0f; }
public struct RenderPassDesc { array<ColorTarget> $colors; DepthTarget? $depth = null; string $label = ''; }
public struct TargetFormats { PixelFormat[MAX_COLOR_TARGETS] $colors; uint32 $colorCount; PixelFormat? $depth; SampleCount $samples; const function fingerprint() : string; }
public struct DeviceOptions { bool $validation = false; bool $vsync = true; string $appName = 'visu'; }
public struct DeviceLimits { uint64 $uniformAlign; uint64 $maxUniformRange; bool $vertexTextures; }
public enum DeviceError { case noDevice; case unsupportedVersion(uint32 $found); case vulkan(string $what, int32 $code); case metal(string $what, string $message); case surfaceLost; case outOfMemory(uint64 $bytes); case unsupportedFormat(PixelFormat $format); case shader(string $name, string $log); case pipeline(string $key, string $log); const function message() : string; }
public enum FrameStatus { case ready; case skipped; }   // skipped = zero-size surface (minimised)
```

`Raster` keeps its name and gains `depthCompare : Compare`, `front : FrontFace`, and `BlendMode { none, alpha, premultiplied, additive }`. Blend and `colorWrite` are PSO state; the rest is dynamic.

`ScratchSlice` (`scratch.eco`): `{ ptr<uint8> $ptr; uint64 $offset; uint64 $bytes; uint32 $frameSlot; }`.

Per-backend handle structs (`vulkan/handles.eco` | `metal/handles.eco`), same names, different bodies: `Surface`, `BufferHandle`, `TextureHandle`, `SamplerHandle`, `ShaderModuleHandle`, `PipelineHandle`. Vulkan bodies hold `vk::*` handles plus arena/offset; Metal bodies hold the `mtl::*` RC class.

`Device()` must stay constructible headless (tests in `tests/ecs/system.eco`, `tests/os/input.eco`, `tests/graphics/pipeline/pipeline.eco` build one with no window), as must `Pool(Device)` and `ShaderCollection(Device, dir)`.

### A3. `Device` (per backend, `public class Device : DeviceProtocol`)

Class-handle invariant kept: the app constructs one, resources / `Pool` / `ShaderCollection` / `Context` store it, bind / draw / destroy take no `Device&`. Construct-then-`initialize` like `Window`.

```echo
public interface DeviceProtocol
{
    // lifetime
    function initialize(const DeviceOptions& $options) : status<DeviceError>;
    function attach(Surface $surface, int32 $width, int32 $height) : status<DeviceError>;   // swapchain | CAMetalLayer
    function resize(int32 $width, int32 $height) : void;      // marks pending; applied in beginFrame
    function lose() : void;                                   // waitIdle, drop swapchain/surface; device stays so destroy() still works
    const function lost() : bool;
    function waitIdle() : void;
    const function limits() : DeviceLimits;

    // frame ring
    function beginFrame(int32 $width, int32 $height) : result<FrameStatus, DeviceError>;
    function endFrame() : status<DeviceError>;                // asserts no open encoder; backbuffer → present; submit; present
    const function frameSlot() : uint32;
    const function frameIndex() : uint64;
    function backbuffer() : Texture;                          // valid between begin/end
    const function backbufferFormat() : PixelFormat;
    function setVsync(bool $on) : void;

    // recording
    function beginRender(const RenderPassDesc& $desc) : RenderEncoder;   // asserts none open; emits attachment barriers
    function transition(Texture $texture, ResourceState $to) : void;      // outside a render pass; Metal no-op
    function scratch(uint64 $bytes, uint64 $align) : ScratchSlice;        // this frame's ring
    function readback(Texture $texture) : result<array<uint8>, DeviceError>;   // waitIdle + copy to staging; tests and screenshots

    // handle level: called by the shared resource classes only
    function createBuffer(const BufferDesc& $desc) : result<BufferHandle, DeviceError>;
    function destroyBuffer(BufferHandle $handle) : void;                  // deferred to the slot's fence
    function uploadBuffer(BufferHandle $handle, uint64 $offset, ptr<const uint8> $src, uint64 $bytes) : void;
    function createTexture(const TextureDesc& $desc) : result<TextureHandle, DeviceError>;
    function destroyTexture(TextureHandle $handle) : void;
    function uploadTexture(Texture $texture, int32 $mip, ptr<const uint8> $src, uint64 $bytes, int32 $bytesPerRow) : void;
    function generateMipmaps(Texture $texture) : void;
    function sampler(const SamplerDesc& $desc) : Sampler;                 // cached by key, device lifetime
    function createShaderModule(ShaderKind $kind, const string& $bytes, string $name) : result<ShaderModuleHandle, DeviceError>;
    function destroyShaderModule(ShaderModuleHandle $handle) : void;
    function destroyPipeline(PipelineHandle $handle) : void;
}
```

Per-backend internals (not on the protocol): Vulkan holds instance, physical device, `vk::Device`, one graphics+present queue, `VulkanSwapchain`, `FrameSlot[FRAMES_IN_FLIGHT]`, `VulkanMemory`, `Descriptors`, PSO cache, optional debug messenger. Metal holds `mtl::Device`, `mtl::CommandQueue`, `mtl::Layer`, `FrameSlot[N]`, PSO + depth-stencil caches. Each arm also exports `internal function vulkanLoaderProc() : ptr<uint8>` (Vulkan: `vk::loadDefault()` + `vk::getInstanceProcAddrPtr()`; Metal: null) so `visu::os::init` never names `vk::`.

`FrameSlot`: Vulkan = command pool + primary command buffer, fence (created signalled), acquire semaphore, host-visible ring (4 MB initial), set-0 descriptor set, set-1 descriptor pool + tuple cache, retire list. Metal = previous `mtl::CommandBuffer` for the wait, ring (`mtl::Buffer` shared), retire list. Render-finished semaphores are **per swapchain image**.

### A4. `RenderEncoder` (per backend, `public class RenderEncoder : RenderEncoderProtocol`)

```echo
public interface RenderEncoderProtocol
{
    const function formats() : TargetFormats;
    const function width() : int32;   const function height() : int32;
    function setPipeline(const GpuPass& $pass) : void;                       // PSO cache (pass.key + formats) + dynamic state
    function setViewport(int32 $x, int32 $y, int32 $w, int32 $h) : void;    // default full target
    function setScissor(int32 $x, int32 $y, int32 $w, int32 $h) : void;
    function setVertexBuffer(uint32 $binding, Buffer $buffer, uint64 $offset = 0) : void;
    function setIndexBuffer(Buffer $buffer, IndexType $type, uint64 $offset = 0) : void;
    function bindUniform(uint32 $slot, ScratchSlice $slice) : void;
    function upload<T>(const T& $params, slot: uint32 $slot = 0) : void;    // scratch + memcpy + bindUniform
    function bindTexture(uint32 $slot, Texture $texture, Sampler $sampler) : void;   // asserts state == shaderRead
    function draw(int32 $first, int32 $count, int32 $instances = 1) : void;
    function drawIndexed(int32 $firstIndex, int32 $count, int32 $instances = 1, int32 $vertexOffset = 0) : void;
    function end() : void;                                                   // destructor asserts end() ran
}
```

### A5. Shared resource classes (`src/graphics/device/*.eco`)

All classes, store `Device`, `public const *Handle $handle`, `private bool $dead`, destructor calls `destroy()`, `destroy()` defers through the device.

- `Buffer : GpuObject` — `Buffer(Device, BufferDesc)`, `Buffer(Device, BufferUsage, const array<float32>&)`, `Buffer(Device, BufferUsage, ptr<const uint8>, uint64)`; `upload(src, bytes, offset = 0)` staged.
- `Texture : GpuObject` — `Texture(Device, string $name, TextureDesc)`; internal `imported:` constructor for swapchain images; `public ResourceState $state`; `upload(...)`, `generateMipmaps()`.
- `Sampler` — minted only by `Device.sampler()`, not a `GpuObject`.
- `ShaderModule : GpuObject` — SPIR-V bytes (Vulkan) or MSL source (Metal).
- `ShaderProgram : GpuObject` — name kept (AGENTS name map). `static link(Device, string $name, const string& $vertexBytes, const string& $fragmentBytes) : result<ShaderProgram, ShaderError>`; `public const uint32 $id` (process-unique, part of the PSO key); no `bindSlot` / `set` / `sampler` / `location`.
- `UniformBuffer` — no longer a `GpuObject`: `push<T>(const T&)` into this frame's ring, `bind(RenderEncoder)` asserts pushed this frame. Slot 1+ shared data (camera, lights).

`GpuPass` stays the app-facing draw bundle and is the pipeline description:

```echo
public struct GpuPass
{
    public ShaderProgram $program;  public VertexLayout $layout;  public Raster $raster;  public Topology $topology;  public uint32 $slot;
    private string $key;   // "{program.id}|{layout.fingerprint}|{blend}|{colorWrite}|{topology}", computed in init
    public constructor(ShaderProgram $program, VertexLayout $layout, Raster $raster, topology: Topology $topology = .triangles, slot: uint32 $slot = 0);
    public const function key() : string;
    public function bind(RenderEncoder $enc) : void;
    public function draw<T>(RenderEncoder $enc, Mesh $mesh, const T& $params) : void;   // bind, enc->upload(params, slot), mesh->draw(enc)
}
```

`block: string` is gone: slot is the only identity on both backends.

### A6. Binding model

GLSL authoring convention (validated by the tool via `spirv-cross --reflect`):

| Resource | GLSL | Rule |
|---|---|---|
| Uniform slot N | `layout(std140, set = 0, binding = N) uniform Block {}` | N < `UNIFORM_SLOTS`; slot 0 per-draw, 1+ shared. Unchanged |
| Texture slot M | `layout(set = 1, binding = M) uniform sampler2D name;` | M < `TEXTURE_SLOTS`; combined image sampler only |
| Vertex input | `layout(location = L) in` | vertex stream binding 0, instance stream binding 1 (`VertexAttr.divisor`) |
| Storage buffers | `set = 2` | reserved for later |
| Push constants | not used | spirv-cross cannot pin the MSL buffer index; slot 0 via the ring costs one dynamic offset |

Vulkan: one `VkPipelineLayout` for the framework, created at `initialize`. Set layout 0 = `UNIFORM_SLOTS` × `UNIFORM_BUFFER_DYNAMIC`; set layout 1 = `TEXTURE_SLOTS` × `COMBINED_IMAGE_SAMPLER`. Set 0 per frame slot written once against the ring (range = min(64 KB, max range); ring keeps 64 KB tail slack), rebound with `dynamicOffsets[UNIFORM_SLOTS]` when dirty at draw. Set 1 allocated per distinct texture tuple from the slot's pool (reset each frame), unused slots point at a 1×1 white dummy plus default sampler.

Metal: uniform slot N = `setVertexBuffer` + `setFragmentBuffer(ring, offset, index: 2 + N)`; texture slot M = `setFragmentTexture(index: M)` + `setFragmentSamplerState`; vertex/instance streams at buffer 0/1 with `perVertex` / `perInstance` step (reuse `metalVertexDescriptor` from today's `metal/pso.eco`, fed by `VertexLayout` directly).

### A7. Synchronisation

Frame sequence in every consumer (`App.render`, examples):

```
device->beginFrame(fbW, fbH)       // .skipped → poll and return
Frame; Pipeline(pool, frame, window->renderTarget())   // RenderTarget.colors[0] = device->backbuffer()
add passes; pipeline->execute(tick, compensation)
window->swap()                     // = device->endFrame()
window->poll()
```

Vulkan `beginFrame`: wait slot fence → flush slot's retire list → reset command pool, descriptor pool, ring → recreate swapchain if resize pending / out of date (zero extent → `.skipped`) → acquire (out-of-date → recreate and retry once) → reset fence → begin command buffer → record pending setup uploads → backbuffer state `.undefined`. `endFrame`: barrier backbuffer to present (covers "nothing drew") → end → `QueueSubmit2` (wait acquire at colour-output, signal per-image render-done, fence) → present (`outOfDate` / `suboptimal` → mark pending) → `frameIndex++`.

Metal `beginFrame`: `waitUntilCompleted` on the slot's previous command buffer → flush retire list → ring reset → `setDrawableSize` if changed → `nextDrawable` (null → `.skipped`) → new command buffer. `endFrame`: `present(drawable)`, `commit`, keep the buffer in the slot for the next wait.

Barriers from the graph: `Texture.state` is the single source of truth. Transitions happen only in `Pipeline.execute` (declared reads → `.shaderRead` before the pass, using `expandIo` from `schedule.eco`), `Device.beginRender` (attachments → colour/depth target; `oldLayout = UNDEFINED` when load is not `.load`), `endFrame` (backbuffer → present) and `uploadTexture` (transferDst then shaderRead, before any pass). `RenderEncoder.bindTexture` asserts `.shaderRead`, so a forgotten `$io->reads` fails loudly. Table `ResourceState` → (layout, stage2, access2) lives in `vulkan/barrier.eco`. Adjacent passes on the same target each open their own render pass (load = `.load`); merging is a later optimisation with no API change.

Clears: `ClearPass.execute` calls `$ctx->pipeline->requestClear($target, $options)`. `Context.beginRender(TargetRef)` consumes a pending request into the `RenderPassDesc` load ops. At the end of `execute`, unconsumed requests get an empty render pass so a clear-only frame still clears. This is the Metal arm's `pendingColorClear` promoted to the graph.

Resize: GLFW framebuffer-size callback (installed unconditionally, not only when a handler is set) → `Window` → `device->resize(w, h)` sets pending; recreation happens in `beginFrame`, never inside the callback (macOS live-resize runs a nested run loop). `Window.renderTarget()` reads the real extent after `beginFrame`.

### A8. Vulkan memory (`vulkan/memory.eco`, not VMA)

| Shape | Used for | Policy |
|---|---|---|
| Arena per memory type (device-local) | `Buffer` | 16 MB first block, then 64 MB blocks; first-fit sorted free list with merge on free; each `Buffer` is its own `VkBuffer` bound at an offset; never shrinks |
| Dedicated | every `Texture` | one `VkDeviceMemory` per image; render targets are few and recreated on resize anyway |
| Ring per frame slot (host-visible, coherent, prefer device-local on unified memory) | uniforms, staging | persistently mapped bump allocator reset in `beginFrame`; overflow → allocate ×2 ring, old one to the retire list, rewrite set 0 |

Uploads record `CmdCopyBuffer2` / `CmdCopyBufferToImage2` into the frame command buffer before any render pass; before frame 0 (`ready()` builds meshes) they go into a setup command buffer that the first `beginFrame` submits and waits on. Oversized uploads use a one-off staging buffer on the retire list.

### A9. Metal mapping and libmetal shim work

| Abstraction | Metal | Shim |
|---|---|---|
| `initialize` / `attach` | `Device::systemDefault`, `newCommandQueue`, `mtl::Layer(attachView:)`, `setDrawableSize` | exists |
| frame ring | `waitUntilCompleted`, `nextDrawable`, `commandBuffer`, `present`, `commit` | exists; a completion semaphore (`mtl::FrameSemaphore`) optional |
| `beginRender` | `renderCommandEncoder(RenderPassDescriptor)` with load/store/clear | exists; stencil attachment optional |
| `setPipeline` | PSO cache → `newRenderPipelineState`; depth-stencil cache; `setCullMode`, `setFrontFacing` | **required: blend state + colour write mask in `mtl_render_pipeline`** |
| viewport / scissor / vertex / index / uniforms / fragment textures / draws | existing encoder calls | exists |
| `Texture.upload` | blit `copyFromBuffer(toTexture:)` | **required** (`replace` cannot write private storage) |
| `generateMipmaps` | blit `generateMipmaps` | **required** |
| `readback` | blit `copyFromTexture(toBuffer:)` into a shared buffer + `contents()` | **required for backend-neutral pixel tests** |
| vertex attribute cap | `MTL_MAX_VERTEX_ATTR` 8 → 16 | **required before instanced `Mat4`** |
| vertex-stage textures, stencil, MSAA resolve, `firstInstance` / `baseVertex`, labels, feature queries | | optional, after bring-up |

### A10. Shader delivery

`tools/shaders.php` keeps its inputs (`name.vert` / `name.frag`, Vulkan GLSL 450) and emits:

- Vulkan: `name.vert.spv`, `name.frag.spv` committed next to the source (`--target-env vulkan1.2`; run `spirv-val` when present).
- Metal: `name.vert.metal`, `name.frag.metal` as today (entry points `vs` / `fs`, buffers shifted +2).
- `.glsl` outputs, `fixGlsl` and `--flatten-ubo` are dropped.
- Validation: `spirv-cross --reflect` per SPIR-V; fail if a UBO is not `set 0, binding < UNIFORM_SLOTS`, a sampler is not `set 1, binding < TEXTURE_SLOTS`, or a block is not std140.
- Permutations: declared in the GLSL source next to the `#ifdef` that uses them, `#pragma visu variant lit LIGHTING=1 SHADOWS=1`; the tool unions pragmas across a program's stages, compiles `name+variant.{vert,frag}.{spv,metal}` with `-D` flags, and writes `<tree>/shaders.manifest` (one line per variant: `quad+lit LIGHTING=1`). `+` keeps `scan` a pure filename walk and is shell-safe.
- Includes: the 12 baked strings in `src/graphics/shader/include/**` move to `resources/shader/include/visu/**.glsl` in the visu repo; the tool passes `-I` for the source dir and that dir; consumers in other projects pass `--include <visu>/resources/shader/include`.
- Built-in blit shader for `FullscreenTextureRenderer`: source pair under `src/graphics/renderer/blit/` baked by a `--bake` mode into `blitshader.eco` (SPIR-V as an escaped byte string / MSL text per arm) so the library needs no files on disk.
- `--check` also fails when a `+variant` output has no manifest line (stale) or a pragma has no output.
- The tool stays PHP for this rework; porting to Echo is a follow-up (TODO line).

Runtime: `shaderSuffix()` becomes `internal`, returns `'spv'` / `'metal'`. `ShaderCollection.scan` stems `name+variant.stage.suffix` and registers variant refs automatically, reading `shaders.manifest` if present. `definePermutation(shader, variant, defines)` keeps its signature but only resolves the scanned variant (`ShaderError::missingPermutation`) and, when a manifest exists, checks `defines` against it (`ShaderError::staleVariant(shader, variant)`); it creates nothing. `ShaderCollection.define()` (global defines) is removed. `ShaderLoader` shrinks to a file reader plus manifest parser; the `process` / `injectDefines` / `expandIncludes` text pipeline and `ShaderError::{missingVersion, missingInclude, unterminatedInclude, includeCycle}` are deleted with their tests. SPIR-V `pCode` must be 4-byte aligned: copy into `mem::alloc<uint32>` when `data()` is not.

### A11. What frontend types become

| Today | New |
|---|---|
| `Gpu`, `GpuProtocol` | `Device` + `DeviceProtocol` / `RenderEncoderProtocol`; `Context.$gpu` → `$device`, `Pool.$gpu` → `$device`, `App.$gpu` → `$device` |
| `Raster` | kept, + `depthCompare`, `front`, richer `BlendMode` |
| `VertexLayout` / `VertexAttr` / `VertexBuilder` | **kept as is**; fingerprint feeds the PSO key |
| `TextureOptions` | kept as the graph option struct; gains `desc(w, h) : TextureDesc` and `sampler() : SamplerDesc`; `mipmaps` → `mips` |
| `Texture` | new class in `device/texture.eco`; `bind(unit)` gone |
| `Framebuffer`, `Attachment`, `ColorAttachment`, `ColorSpan`, `FramebufferStatus`, `TextureTarget`, renderbuffers, `COLOR_BUFFER_BIT` family, `TEXTURE0` | **deleted**; `PoolError::incomplete` → `PoolError::device(DeviceError)` |
| `RenderTarget` | `{ width, height, contentScaleX/Y, array<Texture> colors, Texture? depth }` + `formats() : TargetFormats`, `pass(load:) : RenderPassDesc`; still constructible without a device (scheduler tests); `preparePass` / `bindForRead` / `resize` deleted |
| `Backbuffer` fact | unchanged |
| `GpuBuffer` | `Buffer` |
| `UniformBuffer` | per-frame ring push (A5) |
| `GpuPass` | A5: `bind(enc)`, `draw<T>(enc, mesh, params)`; `block` removed, `topology` added |
| `Mesh` | `{ Device; Buffer vertices; Buffer? instances; Buffer? indices; IndexType; counts; Topology }`, `draw(RenderEncoder)`; VAO gone; stride asserts move to `GpuPass.draw`; `.quad()` / `.cube()` keep working |
| `ShaderStage` | `ShaderModule`; `ShaderKind` keeps geometry / tess cases only for the file stemmer |
| `ShaderProgram` | A5 |
| `ClearPass` | `requestClear` (A7); `ClearPassOptions` unchanged |
| `Pool.activate(TargetRef)` | deleted; `Context.beginRender(TargetRef) : result<RenderEncoder, PipelineError>` replaces it (`getTarget` + pending clear + `device->beginRender`) |
| `Pool.createTarget` | allocates `Texture`s from `TextureOptions.desc()` with usage `RENDER_TARGET | SAMPLED`; `TargetRef.rboDepthStencil` / `rboColor` → `depthStencil: bool` adding a `depth32fStencil8` texture; `targetFingerprint` keeps its shape |
| `QuadPass<T>.execute` | `beginRender` → cached quad mesh → `GpuPass.draw($enc, ...)` → `$enc->end()`; `QuadRenderer.pass()` unchanged |
| `FullscreenQuadPass` | `enc->bindTexture(0, tex, device->sampler(SamplerDesc()))`; backend `#[if]` gone |
| `Window` | `initialize(Device)`: `device->initialize`, surface creation in `src/os/surface.eco`, `device->attach`; `swap()` → `endFrame()`; `setSwapInterval` → `setVsync` (Vulkan: fifo / mailbox-or-immediate by surface support; Metal: `visuSetDisplaySync`); framebuffer-size callback → `device->resize`; `destroy()` → `device->lose()` **before** `glfwDestroyWindow`; `activate()` deleted; `renderTarget()` refreshes `colors[0]` |
| `visu::os::init()` | calls `visu::graphics::vulkanLoaderProc()`; if non-null, `glfw::initVulkanLoader` **before** `glfw::init()`; new `OsError::noVulkanLoader` |
| `WindowHints.defaults()` | unconditional `NO_API`; GL-only hint fields dropped; `GlProfile` removed |
| Quickstart `App.render` | `beginFrame` first (return on `.skipped`), then Frame / Pipeline / execute, then `window->swap()` |

New `QuadPass.execute` for reference:

```echo
public function execute(Context $ctx) : status<PipelineError>
{
    RenderEncoder $enc = guard $ctx->beginRender($this->target) else ($e) {
        return .error($e);
    }
    Device $device = $ctx->device;
    Mesh $mesh = $ctx->pool->cache<Mesh>('quad', function() : Mesh {
        return .quad($device);
    });
    GpuPass $pass = GpuPass($this->shader->program(), $this->layout, $this->raster, slot: $this->slot);
    $pass->draw($enc, $mesh, $this->params);
    $enc->end();
    return .ok;
}
```

### A12. File layout

New:

```
src/graphics/device/   protocol.eco limits.eco format.eco state.eco desc.eco error.eco from.eco scratch.eco buffer.eco texture.eco sampler.eco shadermodule.eco
src/graphics/vulkan/   handles.eco device.eco instance.eco swapchain.eco frame.eco memory.eco descriptors.eco pipelines.eco encoder.eco barrier.eco map.eco debug.eco loader.eco(vulkanLoaderProc)
src/graphics/metal/    handles.eco device.eco layer.eco frame.eco pipelines.eco encoder.eco map.eco loader.eco(vulkanLoaderProc → null) memory.m
src/os/surface.eco     internal createSurface(Window&, Device): the one #[if] site naming glfw and a backend together
resources/shader/include/visu/**.glsl           build-time includes (from the 12 baked strings)
src/graphics/renderer/blit/blit.{vert,frag} + generated blitshader.eco
tests/graphics/gpucontext.eco                   fixture replacing glcontext.eco
tests/gpu/checks/*.eco + examples/gpucheck/     pixel checks shared by test blocks and an in-process runner
```

Deleted: `src/graphics/state.eco`, `buffer.eco`, `framebuffer.eco`, `attachment.eco`, `src/graphics/opengl/**`, old `src/graphics/metal/{state,store,records,pass,pso,constants,map}.eco` (mined, see Phase 6), `src/graphics/shader/{stage.eco,include.eco,include/**}`, `tests/graphics/{attachment,framebuffer,glcontext,raster,quad,vertex,gpupass,fullscreen,quadrenderer,texture}.eco`, `tests/graphics/shader/program.eco`, every generated `*.glsl`, `libopengl` from both manifests.

Rewritten in place: `graphics/{gpupass,mesh,target,raster,texture(options only),uniformbuffer}.eco`, `shader/{program,loader,collection,error,kind}.eco`, `renderer/{fullscreen,fullscreenpass,quadpass}.eco`, `pipeline/{pipeline,pool,context,ref}.eco`, `pipeline/pass/clear.eco`, `os/{window,init,hints,events}.eco`, `quickstart/{app,quickstart}.eco`, `tools/shaders.php`, `module.eco`, `examples/module.eco`, examples.

Kept untouched: `graphics/layout.eco`, `viewport.eco`, `pipeline/{frame,io,pass,schedule}.eco`, `pipeline/pass/{backbuffer,callback}.eco`, `renderer/quad.eco`, `shader/ref.eco`, everything outside graphics / os / quickstart.

Outside the two backend folders the backend condition appears in exactly four places: `module.eco`, `src/os/surface.eco`, `tests/graphics/gpucontext.eco` (suffix helper) and `device/format.eco` (`shaderSuffix`).

### A13. Echo pitfalls designed around

- Protocols are compile-time checklists only, never stored as interface values. Interface requirements cannot take `public`.
- `GpuPass` holds a `VertexLayout` array, so pass it as `const GpuPass&` and compute its key once in `init`. `TargetFormats` uses an inline fixed array.
- vk pointer fields via `:$`; pointees are locals that outlive the call; arrays of vk structs are fully filled before `&$arr[0]` is taken; fixed arrays for fixed-size lists (`uint32[UNIFORM_SLOTS]`, `vk::PipelineShaderStageCreateInfo[2]`, `ptr<const uint8>[32]`). Add a small `filled<T>(n)` helper instead of copying libvulkan's five `arr::room` push loops.
- `guard` / `== null` on every nullable; never `if ($x)` on `T?` or `ptr<T>`.
- Every `Device` field initialised in the constructor (`::none()` handles or `T?` null); `initialize` fills them.
- Resources hold `Device` strongly; the device holds only handles in retire lists, never resource classes, so no cycles.
- Prefer `echoc build` for iteration; `run` recompiles the 11k-line libvulkan every time.
- Metal shader compile is an XPC service and does not survive `echoc test`'s fork; MoltenVK compiles MSL at `vkCreateGraphicsPipelines` through the same service, so the same may hold for Vulkan on macOS (Phase 3 spike decides).

---

## Part B: Phased migration

Each phase ends compilable and runnable. Phases 2 to 5 compile exactly one arm (Vulkan); the Metal arm returns in Phase 6 when it implements the full protocol.

### Phase 0: Housekeeping (hours)

- Commit the four docs on `master` ("docs: pre-rework snapshot"), then `git checkout -b gpu-core`.
- Wire sibling libs for development without committing manifest changes: replace `vendor/echolang/{libvulkan,libmetal,libglfw}` and `examples/vendor/echolang/{...}` with symlinks to `/Users/mariodoring/Developer/echolibs/{libvulkan,libmetal,libglfw}` (both `vendor/` dirs are gitignored). Fallback if the compiler cache dislikes symlinks: a local, uncommitted `#[depends: "../libvulkan"]` swap.
- Record baselines: `echoc test` count; `echoc test --filter group:glfw` on the GL build, noting expected pixel values per test (they become the Vulkan expectations).
- Verify: `git status` clean on `gpu-core`; `echoc test` green.

### Phase 1: Shader tool emits SPIR-V, variants, reflection (1 to 2 days, no Echo device code yet)

- Modify `tools/shaders.php` per A10 (`.spv` output, drop GLSL 330 branch, reflection validation, `#pragma visu variant`, `shaders.manifest`, include dirs, `--check` staleness, `--bake`).
- Create `resources/shader/include/visu/**.glsl` from the 12 baked strings; delete `src/graphics/shader/include/**` and `include.eco`; drop their globs from `module.eco`; drop `enableVisuIncludes` from `ShaderLoader` / `ShaderCollection` / `src/quickstart/quickstart.eco`.
- Add `#pragma visu variant a TEST=1` / `b TEST=2` to `tests/resources/shaders/triangle.*` (used by `collection_get_and_permutations`).
- Regenerate and commit `.spv` / `.metal` / `shaders.manifest` for `examples/shader/shaders`, `examples/quickstart/resources/shader`, `tests/resources/shaders`; delete the generated `.glsl` files; update the two `shaderDirectory()` sniffers in examples to look for `quad.vert.spv`.
- Verify: `php tools/shaders.php && php tools/shaders.php --check`; `spirv-val` on every `.spv`; the GL build still runs (nothing consumes `.spv` yet).

### Phase 2: Shared device types + Vulkan bring-up; `examples/clear` on Vulkan (1 to 2 weeks)

Prerequisite: libglfw Vulkan surface API and the libvulkan alias fallback available through the symlinked vendors.

- `module.eco`: new manifest (Part B, section "Manifest" below) with the Metal block temporarily `#[if: false]` and a `// TODO(gpu-core phase 6)` comment; drop `libopengl`; `git rm -r src/graphics/opengl`; `git mv src/graphics/metal src/graphics/metal_old` (unglobbed, mined in Phase 6). Temporarily remove the `pipeline/`, `pipeline/pass/`, `renderer/`, `shader/`, `quickstart/` globs and the matching test files from the manifest so the build stays green while the graph is dark; they return in Phase 4.
- Create `src/graphics/device/*` (A2, A5 types, protocols, `GpuObject` moved from `state.eco`).
- Create `src/graphics/vulkan/{loader,instance,device,swapchain,frame,memory(ring + dedicated only),barrier,map,error,debug}.eco`. Port from libvulkan `examples/setup.eco`: `createInstance` (GLFW extensions + portability enumeration when listed), `pickDevice` (graphics + present family), `createDevice` (+ `portability_subset`, `dynamic_rendering`, `synchronization2`, `copy_commands2` when the device is below 1.3, feature structs in `pNext`), `bootSwapchain` (prefer `B8G8R8A8_UNORM`, extent clamp, `minImageCount + 1`), `instanceHas` / `deviceHas`. Replace `createPass` / `createSync` / `acquire` / `submit` with the frame ring of A7. Validation layer behind `--define VISU_VK_VALIDATE`, never on by default.
- `src/os/{init,hints,window,events,surface}.eco` per A11.
- Delete `src/graphics/{state,framebuffer,buffer,uniformbuffer,gpupass,mesh,texture,attachment}.eco` and `shader/{stage,program}.eco` (recreated in Phase 3).
- Rewrite `examples/clear/clear.eco`: `Window` + `Device`, loop = `beginFrame` → `beginRender` on the backbuffer with `LoadOp::clear` and no draws → `end` → `swap` → `poll`. Keep `visu::finiteDone`.
- Verify:

```
echoc run -m examples --target clear --define VISU_FINITE
echoc build -m examples --target clear && ./examples/ecobuild/clear
echoc test --filter group:glfw --filter file:tests/os/window.eco
echoc test
```

  Manually: live resize, minimise (zero extent skips the frame), close without validation errors.

### Phase 3: Buffers, textures, pipelines, shaders; `examples/shader` on Vulkan (1 to 2 weeks)

- **Spike first**: a `#[group: "glfw"]` test that creates a graphics pipeline under `echoc test` on macOS (MoltenVK compiles MSL through the XPC shader service at pipeline creation). If it dies, pixel checks run through the in-process `examples/gpucheck` target (Phase 5) and Linux runs them as tests.
- Create `vulkan/{memory(arena),descriptors,pipelines,encoder}.eco`; `device/{buffer,texture,sampler,shadermodule}.eco`; `graphics/{mesh,gpupass,raster,uniformbuffer}.eco`; `shader/{program,loader,collection,error,kind}.eco` per A5 / A10. Pipeline creation follows libvulkan `examples/triangle.eco` with `PipelineRenderingCreateInfo` in `pNext`, dynamic viewport / scissor / cull / front face / depth state; vertex input from `VertexLayout` the way `metal_old/pso.eco::metalVertexDescriptor` walks attrs; PSO cache keyed like `metalPsoKey`. SPIR-V load follows `triangle.eco::loadSpv`.
- Rewrite `examples/shader/shader.eco` graph-free (manual `beginRender` + `GpuPass.draw`) so pipeline bugs are isolated from graph bugs; it moves back onto `QuadRenderer.pass` in Phase 4.
- Verify: `echoc run -m examples --target shader --define VISU_FINITE` shows the UV gradient tinted blue; the spike test's verdict recorded in the plan.

### Phase 4: Render graph re-plumbed (1 week)

- Restore the graph globs in `module.eco`.
- `graphics/target.eco`, `pipeline/{ref,pool,pipeline,context}.eco`, `pipeline/pass/clear.eco`, `renderer/{quadpass,fullscreenpass,fullscreen}.eco` per A7 / A11: `Context.beginRender`, `requestClear`, read transitions before each pass (reuse `expandIo` from `schedule.eco`), unconsumed-clear flush, `Pool.createTarget` on `Texture`, blit shader from `blitshader.eco`. `schedule.eco`, `io.eco`, `frame.eco`, `pass.eco`, `backbuffer.eco`, `callback.eco` untouched.
- Rewrite `examples/pipeline/pipeline.eco` (names only) and move `examples/shader` back onto `QuadRenderer.pass`.
- Verify: `echoc run -m examples --target pipeline|shader --define VISU_FINITE`; `echoc test --filter file:tests/graphics/pipeline/pipeline.eco` (10 scheduler tests pass with only `Gpu` → `Device` and the `Framebuffer()` removal); `echoc test`.

### Phase 5: Quickstart, tests, readback (1 week)

- `src/quickstart/app.eco`: `beginFrame` first, `$device`, `depthStencil = true`; `quickstart.eco` loses `enableVisuIncludes`.
- `Device.readback` on Vulkan (transition to transferSrc, `CmdCopyImageToBuffer`, submit, fence, map, restore). Pixel tests render into a 64×64 pool target, never the backbuffer.
- New fixture `tests/graphics/gpucontext.eco`: `GpuContext { Window, Device; end() }`, `gpuHidden(title, w = 64, h = 64)`, `readRgba(Device, Texture)`, `offscreen64(Pipeline, name)`. Pixel checks are plain functions in `tests/gpu/checks/*.eco` (`checkQuadDraw(GpuContext)`, `checkUniformSlots`, `checkInstanceOffsets`, `checkCubeDraw`, `checkBlit`, `checkTextureSampling`, `checkForgetReload`, `checkLaterPassWins`, `checkRenderTargetResize`) called from both `test` blocks and `examples/gpucheck/gpucheck.eco` (exits non-zero on first failed assert).
- Test table:

| File | Action |
|---|---|
| `pipeline/pipeline.eco`, `pipeline/frame.eco`, `layout.eco`, `viewport.eco`, `pipeline/clear.eco` | keep verbatim (names) |
| `pipeline/context.eco` | keep; `rbo*` asserts → `depthStencil` |
| `shader/loader.eco` | delete (text pipeline gone) |
| `shader/collection.eco` | 7 GPU-free tests keep (fixture writes `.spv` / `.metal` stems via the gpucontext suffix helper); `collection_get_and_permutations` rewritten against precompiled `triangle+a` / `+b` |
| `shader/program.eco` | delete; new `shader/module.eco` (module creation ok, bad SPIR-V → `.compile`) |
| `uniformbuffer.eco` | keep `uniform_payload_sizes`; GPU cases → `checks/uniform.eco` |
| `gpupass.eco`, `quad.eco`, `quadrenderer.eco`, `fullscreen.eco`, `vertex.eco`, `texture.eco`, `framebuffer.eco`, `raster.eco`, `attachment.eco`, `glcontext.eco` | delete; semantics live in `checks/` |
| `pipeline/pool.eco` | rewrite in place, same seven scenarios minus `FramebufferStatus`, stays `#[group: "glfw"]` |
| `os/hints.eco` | collapse to one NO_API test |
| `os/window.eco`, `os/input.eco`, `quickstart/quickstart.eco`, `ecs/system.eco` | keep; `Gpu` → `Device`; drop the `VISU_BACKEND_METAL` gate on the quickstart test |

- Verify: `echoc test`; `echoc test --filter group:glfw` (or `echoc run -m examples --target gpucheck` if the spike said fork is a no-go); `echoc run -m examples --target quickstart --define VISU_FINITE`.

### Phase 6: Metal arm on the new contract (1 to 2 weeks; needs libmetal 0.2.0)

- Re-enable the Metal condition in `module.eco`. Write `src/graphics/metal/{handles,loader,device,layer,frame,pipelines,encoder,map}.eco` against the shared types, mining `metal_old/`: `state.eco::load` (device + queue), `pass.eco::connect/resize/present` (layer, drawable size, command buffer), `pso.eco::make/metalPsoKey/metalVertexDescriptor`, depth-state cache, `map.eco` enum tables (extended with load/store ops and blend factors), `constants.eco` buffer indices (must equal `tools/shaders.php::MTL_UNIFORM_BASE`). Display sync now lives in `src/os/display.m`. Add blend / write mask, buffer→texture blit, `generateMipmaps`, `readback` once libmetal ships them. Delete `metal_old/`.
- Verify: every example with `--define VISU_FINITE` on Metal (default) and with `--define VISU_BACKEND_VULKAN`; `echoc test` on both; `echoc run -m examples --target gpucheck` on Metal (fork limitation stands for Metal shader compile).

### Phase 7: Cleanup and docs (1 to 2 days)

- `grep -rn "Gpu\b\|gl::\|GpuProtocol\|COLOR_BUFFER_BIT\|TEXTURE0\|FramebufferStatus\|VISU_BACKEND_METAL" src tests examples --include=*.eco` returns nothing.
- Bump ranges in `module.eco` / `examples/module.eco` to the released siblings, `epm update && epm update -m examples`, commit both `epm.lock.json`, remove symlinks, `epm verify` in both.
- Docs (README: intro, window example, commands, "Gpu" → "Device", render pipeline, shaders; AGENTS: backend paragraph, name map rows, commands, invariants for `Gpu` / `Pool` / `GpuPass` / slots / `Window.destroy` / backend switch / glfw group + gpucheck, layout line; CODESTYLE: reference files, `ClearPass` skeleton, verb table rows `beginFrame` / `endFrame` / `readback` / `upload`; TODO: line 5 Metal-limitations sentence, "Already here", Visual tests half-ticked).
- Verify: `php tools/shaders.php --check`; `echoc test`; all examples both arms.

### Manifest (final form)

```
#[module: "visu"]
#[version: "0.2.0"]
#[requires: "echolang/libglfw" { version: "^0.1.1", source: git "https://github.com/echolang/libglfw" }]
#[requires: "echolang/libmetal" { version: "^0.2", source: git "https://github.com/echolang/libmetal" }]
#[requires: "echolang/libvulkan" { version: "^0.2", source: git "https://github.com/echolang/libvulkan" }]

#[sources: [ "src/finite.eco", "src/math/*.eco", "src/geo/*.eco", "src/geo/primitive/*.eco", "src/os/*.eco", "src/app/*.eco",
    "src/runtime/*.eco", "src/quickstart/*.eco", "src/ecs/*.eco", "src/signal/*.eco",
    "src/graphics/*.eco", "src/graphics/device/*.eco", "src/graphics/renderer/*.eco",
    "src/graphics/pipeline/*.eco", "src/graphics/pipeline/pass/*.eco", "src/graphics/shader/*.eco" ]]

// Metal is the default on Darwin; --define VISU_BACKEND_VULKAN forces MoltenVK there. Elsewhere Vulkan.
#[if: os == darwin && !VISU_BACKEND_VULKAN]
#[sources: "src/graphics/metal/*.eco"]
#[cc: sources "src/graphics/metal/memory.m"]
#[cc: flag "-fobjc-arc"]
#[link: framework "QuartzCore"]
#[else]
#[sources: "src/graphics/vulkan/*.eco"]
#[end]

#[target: test] {
    #[sources: ["tests/**/*.eco"]]
}
```

libmetal stays required on Linux (its manifest compiles `unsupported.eco` there). libvulkan links nothing (dlopen). `examples/module.eco`: drop `libopengl`, add `libvulkan`, add `#[target: exe { name: "gpucheck", entry: "gpucheck/gpucheck.eco" }]` with sources `gpucheck/*.eco` plus the checks directory (verify `..` in `#[sources:]` is accepted; otherwise keep the checks under `examples/gpucheck/checks/` and point the visu test scope at them).

### Sibling library work (user-owned repos)

| Repo | Item | Needed by | Acceptance |
|---|---|---|---|
| libglfw 0.1.1 | commit the local diff (`initVulkanLoader`, `getInstanceProcAddress`, `getPhysicalDevicePresentationSupport`, `createWindowSurface`, `getCocoaWindow`, opaque externs), tag | Phase 2 | its tests green; libvulkan `examples/clear.eco` runs against the vendored copy |
| libvulkan 0.2 | alias fallback in `loadInstance` / `loadDevice` (core name, else KHR alias, same slot); promoted extension name constants; union arms (`ClearValue(depth:, stencil:)`, `mem::size == 16`); optional `vk::resolved(name)`; regenerate, tag | Phase 2 (fallback), Phase 4 (depth clear) | on MoltenVK 1.2.5 `vk::CmdBeginRendering` is callable after `loadDevice` with `VK_KHR_dynamic_rendering` enabled |
| libmetal 0.2.0 | per-attachment blend + write mask in `RenderPipelineDescriptor` / `mtl_render_pipeline`; `BlitCommandEncoder.copyFromBuffer(toTexture:)`, `copyFromTexture(toBuffer:)`, `generateMipmaps`; `MTL_MAX_VERTEX_ATTR = 16`; optional stencil, `setVertexTexture` / `setVertexSamplerState`, `mtl::FrameSemaphore` completion signal | Phase 6 | `examples/triangle.eco` with an alpha-blended draw; a test that blits a cleared texture into a shared buffer and reads bytes; existing tests green |

Machine: `brew install molten-vk` (1.3 driver) and fix or unset `VULKAN_SDK` after Phase 2 works on the 1.2 path, so failures stay attributable.

### Risks

- **MoltenVK 1.2 + alias fallback** is the floor; if the libvulkan fallback slips, Phase 2 blocks on this Mac (Linux is unaffected).
- **XPC shader compile under `echoc test`'s fork** likely affects MoltenVK too; the Phase 3 spike decides between `test` blocks and the `gpucheck` runner for pixel checks. Shared check functions make the switch free.
- **Echo compiler fragility**: libvulkan's 11k-line binding and its hand-built `GraphicsPipelineCreateInfo` already compile, so the pattern is proven; keep device structs small, avoid generics over `vk::` structs, watch `if ($x)` on nullables.
- **Two arms diverging**: only one arm compiles during Phases 2 to 5; the protocol is the compile-time checklist when Metal returns.
- **Deferred destruction**: retire lists exist from Phase 2, before any resource does.
- **Live resize on macOS**: recreation only in `beginFrame`; zero extent skips the frame.
- **Generated-file drift**: `php tools/shaders.php --check` in the pre-commit list; staleness checks for variants.

### Verification summary (end state)

```
php tools/shaders.php --check
echoc test                                                   # GPU-free, Metal default
echoc test --define VISU_BACKEND_VULKAN                      # GPU-free, Vulkan
echoc test --filter group:glfw [--define VISU_BACKEND_VULKAN]
echoc run -m examples --target gpucheck [--define VISU_BACKEND_VULKAN]
echoc run -m examples --target clear|pipeline|shader|quickstart --define VISU_FINITE [--define VISU_BACKEND_VULKAN]
epm verify && epm verify -m examples
```
