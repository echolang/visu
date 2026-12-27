# visu

VISU for Echo. A window, and a compile-time GPU device so Vulkan and Metal share one call site.

Metal is the default on Darwin. `--define VISU_BACKEND_VULKAN` forces MoltenVK there; everywhere else Vulkan is the only arm. Same type name `Device` behind `#[if:]`. There is no runtime switch.

```bash
epm install
echoc test
echoc test --filter group:glfw    # needs a display
```

## Opening a window

```echo
use visu::os::{Window, init, terminate};
use visu::graphics::{Device, FrameStatus, RenderPassDesc, ColorTarget};
use visu::math::Vec4;

guard init() else ($e) {
    die($e->message());
}

Window $window = Window('visu', 1280, 720);
Device $device = Device();
guard $window->initialize($device) else ($e) {
    terminate();
    die($e->message());
}

while (!$window->shouldClose()) {
    int32 $w = $window->framebufferWidth();
    int32 $h = $window->framebufferHeight();
    FrameStatus $status = guard $device->beginFrame($w, $h) else ($e) {
        die($e->message());
    }

    if ($status == FrameStatus::ready) {
        ColorTarget $color = ColorTarget($device->backbuffer());
        $color->load = .clear;
        $color->store = .store;
        $color->clear = Vec4(0.25f, 0.25f, 0.25f, 1.0f);
        RenderPassDesc $desc = RenderPassDesc();
        $desc->colors[] = $color;
        $enc = $device->beginRender($desc);
        $enc->end();
        $window->swap();
    }

    $window->poll();
}

$window->destroy();
$device->shutdown();
terminate();
```

`Device` is a class. The app constructs one; GPU objects, `ShaderCollection`, `Pool`, and `RenderContext` store the handle. `Window.initialize` inits the device, creates the surface, and attaches. `Window.swap` is `Device.endFrame()`. `Window.destroy` calls `Device.lose()` before the GLFW window goes away. Always `Device.shutdown()` before `terminate()` — `glfwTerminate` while a Vulkan instance is still alive SIGSEGVs.

A complete program lives in `examples/<name>/` (one module, a directory per example so each can own shaders and other files):

```bash
epm install              # the library
epm install -m examples
echoc run -m examples --target clear
echoc run -m examples --target pipeline
echoc run -m examples --target shader
echoc run -m examples --target flyui
echoc run -m examples --target quickstart
echoc run -m examples --target fullapp
echoc run -m examples --target pbr
echoc run -m examples --target audio
echoc run -m examples --target audio --define VISU_FINITE
echoc run -m examples --target gpucheck
echoc run -m examples --target clear --define VISU_FINITE   # 120 swaps, then exit
echoc run -m examples --target clear --define VISU_BACKEND_VULKAN --define VISU_FINITE
echoc test --define VISU_BACKEND_VULKAN
echoc run -m examples --target cli -- paths
echoc run -m examples --target cli -- log --message hi
echoc run -m examples --target cli -- cook
echoc run -m examples --target cli -- pack
php tools/shaders.php              # Vulkan GLSL → .spv + .metal
php tools/shaders.php --bake       # also rewrite the baked shader .eco files
php tools/shaders.php --check      # fail if generated shaders are stale
```

Do not run `epm install` / `epm update` while `vendor/echolang/*` are sibling-repo symlinks — epm follows the symlink and can empty the target.

## Cooked assets

PNG, wav and glTF under `assets/cook/` cook to vtex / vsnd / vmodel. One `rock.vmat` JSON per material folder; sibling `albedo.png` / `normal.png` bind by name unless the file names them. Cook knobs (`format`, `mips`, `srgb`) live on that object too. Host `load<Texture>` / `load<Vmat>` / `load<AudioClip>` / `load<Model>`. A `.glb` cooks to one
model per object in it (`props/crate/crate`), with `_L1_name` .. `_L5_name` nodes as LOD levels and
their switch distances on the folder sheet; `ModelBank` + `visu::system::ModelSystem` draw them.
`model bounds` and `model octree` on the console (or the `model.bounds` / `model.octree` flags)
overlay the instance boxes, coloured by LOD level, and the octree cells they are culled by. `Material::load($assets, 'texture/rock')` fills named map slots (`AssetRef`) from that sheet. Shaders stay `ShaderCollection`.

### Skinned models

A mesh node with a glTF `skin` cooks as a skinned part: VMDL v2 with 56-byte vertices (the rigid 48 plus four joint bytes and four unorm weight bytes, `JOINTS_0` / `WEIGHTS_0` only) and a `Skeleton` section (joints parent first, rest TRS, inverse binds, `rootOffset` for an Armature above the root joints; at most `SKIN_MAX_JOINTS` = 128). `spawnAssembly` gives that part a `SkinnedModel` whose `animator` is the root's `AnimationPlayer`. Bind `SkinSystem($bank)` after `AnimationSystem`: it poses every skin in render at the interpolated playhead, blending a live `fadeTo` crossfade. `ModelSystem` packs the posed palettes into one uniform at slot 2 (`SKIN_PALETTE_ROWS` = 3072 rows, 1024 joints a frame; past that a skin is skipped and logged) and draws through `model+skinned` / `shadow+skinned`. A `.vmod` `"animations": ["Idle", "Walk"]` list keeps only those clips; tracks held at rest are dropped and held poses collapse to one key.

```echo
$systems->bind(AnimationSystem());
$systems->bind(SkinSystem($bank));
$systems->bind(ModelSystem($bank, $renderer, $world));
Entity $hero = spawnAssembly($entities, $assembly, Transform());
$entities->get<AnimationPlayer>($hero)->fadeTo('Walk', 0.2f);
```

Texture cook knobs in a `.vtex` (folder sheet keyed by png stem, or a `<stem>.vtex` sidecar):
`srgb` (default true), `mips` (default true), `format` (`compressed` unless it says `rgba8`, which pixel art, sheets of letters and maps the CPU reads need; `normal` keeps x and y of a normal map with nothing in its other channels, `mask` one channel, which a linear map of greys gets by itself), and for cutouts:

- `mip: "coverage"` with the material's `alphaCutoff` as `cutoff` keeps as much of a leaf mask over the cutoff at every level as at full size. `mip: "max"` never lets a thin mask fade but closes its holes with distance. The default box filter averages sRGB textures in linear light.
- `premultiplied: true` divides rgb by alpha before anything else, for art rendered on black.
- `bleed: "self"` or `bleed: "<sibling png stem>"` marks covered texels (own alpha, or the sibling's red channel, at or above half) and refills every other texel's rgb with the nearest covered colour. Without it a leaf card on a black background mips to black and foliage goes dark at distance.

```json
{
    "grass_albedo": { "premultiplied": true, "bleed": "self" },
    "grass_alpha": { "srgb": false, "mip": "max" }
}
```

```bash
echoc run -m examples --target cli -- cook
echoc run -m examples --target cli -- pack
```

## Services

Process-lifetime wiring is a type-keyed container, not ClanCats `.ctn` files. `create<T>(...)` constructs T, stores it, and returns the handle; `set` takes an already-built instance; `once` is a lazy singleton that no-ops if the slot is taken; `get<T>` resolves. Payloads are classes. `Device` is the GPU, not a service.

```echo
use std::env;
use visu::app::{Services, Paths, Logger, FileConduit, bootstrap, info, currentLogger};

Services $s = bootstrap(Paths(root: env::cwd()), function(Services $s) : void {
    // app definitions
});
info('booted');

FileConduit $file = guard FileConduit::append('var/log/app.log') else ($e) {
    die($e->message());
}
currentLogger()->attach($file);
```

`bootstrap` runs the app function first, then framework `defaults()` (`Logger` with a `StdoutConduit` if nobody set one, then `installLogger`). Occupying the slot yourself means you own the instance; defaults still installs whatever is in Services. After that, any file can `info` / `warn` / `error` without holding `Services` (`currentLogger()` is the instance). `info` is a no-op until a process logger is installed, so library code can log without dying in tests. Definitions live in Echo so the compiler checks that a `Logger` factory returns a `Logger`. `examples/cli` is the small framework CLI on top of this.

## Game loop

`GameLoop` is a fixed timestep: 0..n `update()` ticks, then one `render(compensation)`. Compensation is lag / timestep — 0 just after a tick, approaching 1 before the next. Hitting `maxUpdatesPerFrame` clamps leftover lag to one timestep so compensation stays in `[0, 1]`. The clock for `start()` begins at `start()`, not construct. The app implements `GameLoopDelegate`. Host-backed apps also implement `Application` and call `visu::app::run`. Tests drive lag with `advance(nowNs)` so they do not sleep.

`EventLoop` is the deferred-callback heap (`schedule` delay is milliseconds). `registerMain` / `unregisterMain` / `currentLoop` / `defer` are free functions — Echo reserves `main`. Quickstart's `App` owns a loop and ticks it from `update()`; `defer()` still goes through the registered main.

## Quickstart

A prototyping harness, not a large-app skeleton. Window + loop + pipeline. Hold a renderer; Quickstart scans `resources/shader` before `ready`; `ready` looks up shaders and loads GPU objects; `render` adds the pass the renderer mints to this frame’s pipeline. `App.render` calls `beginFrame` first and returns on `.skipped`.

```echo
QuadRenderer $quad = QuadRenderer();

Quickstart $qs = Quickstart(function(Options $opt) : void {
    $opt->windowTitle = 'visu';
    $opt->ready = function(App $app) : void {
        $quadShader = guard $app->shaders->shader('quad') else ($e) {
            die($e->message());
        }
        ShaderProgram $prog = guard $quadShader->load() else ($e) {
            die($e->message());
        }
        $quad->setShader($quadShader);
    };
    $opt->render = function(App $app, RenderContext $ctx, TargetRef $target) : void {
        $quad->pass($ctx->pipeline, $target, TintParams(Vec4(0.2f, 0.55f, 0.9f, 1.0f)));
    };
});
$qs->run();
```

`$opt->render` adds graph passes that write an offscreen `quickstartTarget`. `$opt->draw` runs with that target already bound (FlyUI will live here). A fullscreen blit copies the scene colour onto the backbuffer. Bound ECS systems add graph passes from `render`. See `examples/quickstart`.

## Scenes

A `Scene` is a loadable menu or level. Construct is cheap (no GPU, no listeners). `load` / `unload` take the cost. `Director` holds the live scene and a pending replacement; `switch` (or dispatch `SwitchSignal`) queues, and the app `apply`s after present — `waitIdle` first if the outgoing scene owns GPU objects. Each scene owns its own `Entities` and calls systems in the order it wants. `examples/fullapp` is the class-based template (not Quickstart): a FlyUI menu and a small 3D play scene.

## Device

`Device` is the GPU. Metal lives in `src/graphics/metal/` (Darwin default); Vulkan in `src/graphics/vulkan/` (`--define VISU_BACKEND_VULKAN` on Darwin, always elsewhere). Same type name behind `#[if:]`. Both backends implement `DeviceProtocol` / `RenderEncoderProtocol` so a missing method fails at the class. There is no runtime switch.

Frame sequence: `beginFrame` → build `Pipeline` → `execute` → `Window.swap` (`endFrame`) → `poll`. Minimised / zero-size surfaces return `FrameStatus::skipped`.

Platform floor: Metal 3 (Apple silicon) or Vulkan 1.2 with descriptor indexing. `DeviceLimits.bindless` says the device can hold a `TextureTable`: up to 4096 textures and 16 samplers a shader indexes at run time (GLSL set 3, `visu/bindless.glsl`; a Metal 3 argument buffer at `[[buffer(18)]]` with its residency declared per encoder, a Vulkan update-after-bind set). Storage buffers bind at set 2, bindings 0 to 11 (`STORAGE_SLOTS`; Metal `[[buffer(6 + b)]]`). Encoders also take `drawIndexedIndirect`, and `GpuScan` is the deterministic prefix sum every GPU compaction goes through.

## Render pipeline

A `Pipeline` is a per-frame pass list. `Pool` owns GPU objects across frames. `Frame` is a type-keyed blackboard (`set`/`get<T>`). `reads` / `writes` form a resource graph; `execute` runs in scheduled order (stable topological sort) and transitions declared reads before each pass.

`RenderContext` is the object a draw holds: device, pipeline, frame, pool, and **compensation** (lag between ticks, 0 just after an update, approaching 1 before the next). Passes interpolate with `$ctx->lerp($prev, $curr)` so motion stays smooth at a variable frame rate. `RenderContext.beginRender(TargetRef)` opens a `RenderEncoder` (pending `requestClear` becomes load ops).

```echo
use visu::math::Vec4;
use visu::graphics::{Pool, Frame, Pipeline, BackbufferData, ClearPass, ClearPassOptions};

Pool $pool = Pool($device);
int32 $tick = 0;

while (!$window->shouldClose()) {
    int32 $w = $window->framebufferWidth();
    int32 $h = $window->framebufferHeight();
    FrameStatus $status = guard $device->beginFrame($w, $h) else ($e) {
        die($e->message());
    }

    if ($status == FrameStatus::ready) {
        Frame $frame = Frame();
        Pipeline $pipeline = Pipeline($pool, $frame, $window->renderTarget());
        BackbufferData $back = $frame->get<BackbufferData>();
        $pipeline->add(ClearPass($back->target, ClearPassOptions(color: Vec4(0.25f, 0.25f, 0.25f, 1.0f))));
        guard $pipeline->execute($tick) else ($e) {
            die($e->message());
        }
        $window->swap();
    }

    $window->poll();
    $tick = $tick + 1;
}

$pool->destroy();
```

`Pool` and GPU objects store `Device`. Long-lived helpers live on the pool: `$pool->cache<Mesh>('quad', function() : Mesh { return .quad($pool->device); })`. App code holds a `QuadRenderer` (or `GpuPass` / `Mesh`). `$quad->pass($pipeline, $target, $params)` mints a `QuadPass<T>` and adds it; the pass draws through `GpuPass`. `Pass` is the render-graph node. `GpuPass` is a struct, not a `GpuObject` — do not `cache` it.

## Profiling

Every pass runs inside a `visu::profile` scope named after it, and any code can open more:

```echo
visu::profile::begin('cull');
// ... the hot loop ...
visu::profile::end();
```

Scopes nest into a per-frame tree (`update`, `build`, `render`, `present` at the top; passes under `render`; your scopes under the pass that ran them). Equal-named siblings fold into one node with a call count, so a per-face or per-mip loop is one row. Names must be literals: an interpolated name allocates per call and never folds. A pass that leaves a scope open trips an `assert` at the pass boundary.

GPU time is sampled per encoder (`MTLCounterSampleBuffer` on Metal, timestamp query pools on Vulkan) and lands two frames later; a scope's GPU time is the vertex plus fragment duration of the encoders opened while it was innermost. A scope that never opened an encoder shows a dash, not zero. The `render` row carries the whole-submit time. Metal pre-render compute (tessellation factor kernels) is not in those timestamps.

Read it three ways:

- **F1** shows the compact line: `RT` is the CPU time of the render call (encoding), `GPU` the whole-submit GPU time of the last completed profile frame; the GPU number is the one that bounds a GPU-heavy frame.
- **F2** expands the overlay; the `graph` tab is the tree (guide lines in the panel, `|-` / `` `- `` connectors on the console) with CPU (green) and GPU (blue) bars, rolling per-frame averages over 120 frames (a frame a scope did not run in counts as 0); rows stay while the scope was seen inside that window and siblings sort by average. GPU averages are per frame as well, so a probe bake that costs 27 ms once reads as 27 / 120 ms with the spike kept in `max` (`profile` prints it). `-` / `=` change the shown depth (`metrics depth <n>` does the same); the wheel scrolls a body taller than the window.
- **`profile`** on the debug console prints the tree with avg / max per row; `profile depth <n>`, `profile dump [path]`, `profile reset`, `profile gpu`.
- **Screenshots by hand** `--flag shots=<context>`: P writes the shown frame to `var/shots/<context>/001.png` and on, with camera and `Host.shots.facts` in `shots.jsonl`, then asks for a comment (Enter saves it as `remark`, Escape skips). On exit the terminal says how many were taken and the full path of their folder. Console: `shot [remark]`, `shot into <context>`, `shot off`.
- **dcapture** `{"frame": 40, "profile": true}` writes `var/dcapture/profile.f40.json` once the frame's GPU spans arrived and lists it under `profiles` in `manifest.json`. Each node is `{name, path, depth, calls, cpu: {last, avg, max}, gpu: {last, avg, max, known}, draws, triangles, children}`.

`--define VISU_RELEASE` compiles every measuring body to nothing: no tree, no timestamps, no sample buffers. Call sites stay as they are; the graph tab reads `profiling compiled out (VISU_RELEASE)`.

## Debug console

The key left of 1 (or Ctrl+B) opens it. What one can look at or change while the program runs is
declared once, in a `VerbSource`:

```echo
public class FogConsole : VerbSource
{
    // ...
    public function declare(VerbSet $set) : void
    {
        DeferredRenderer $r = $this->renderer;
        Verb $v = $set->verb('fog', 'Height fog, the haze near the ground', .look);
        $v->enabled(() => $r->fog->enabled, function(bool $on) : void {
            $r->fog->enabled = $on;
        });
        $v->number('density', 'Thickness per metre', Span(0.0f, 0.02f, curve: 3.0f), () => $r->fog->density, function(float32 $x) : void {
            $r->fog->density = $x;
        })->atLeast(0.0f);
        $v->action('preset', 'Load a stock fog', [Arg::choice('name', ['clear', 'heavy'])], function(Args $a, DebugConsole $c) : void {
            // $a->text('name') is one of the two
        });
    }
}
```

Bind it with `Systems.bindConsole` (gone with the scene) or `$console->declare` (for the process).
The rest follows from the declaration:

- **Typing.** Suggestions for every word, live names included (`Arg::live`). Up and Down pick, Tab
  takes. A wrong word is answered with what would have been right.
- **Reading.** A bare verb prints its values as a table, `*` marks what changed. `help` lists the
  verbs by group, `help <verb>` one of them, `help <word>` searches. The wheel and Page Up scroll,
  Ctrl+F filters, Ctrl+C copies the last answer, Ctrl+V pastes (Cmd on a Mac).
- **Tuning.** `tweak <verb> [value]`, or Shift+Enter on a typed verb, pins a panel with sliders that
  stays when the console closes. `reset <verb> [value]` takes changes back, `changed` prints them
  as lines to paste.
- **Elsewhere.** dcapture's `console` steps and the debug server run the same lines. `writeError`
  makes a dcapture run record the line as failed. `--flag devui.scene=true` draws console and
  panels into `scene`, headless too, so a dump shows them.

`$set->extend('fog')` adds to a verb somebody else declares, in either order; `$set->moved(old, to:
new)` tells whoever types a name that went where it is now.

## ECS

Entities are 64-bit ids (`Entity`: a 32-bit index and a 32-bit version; `fold()` gives a 32-bit hash). Components are structs packed in a `View<T>` (an EnTT sparse set whose index side is paged in blocks of 4096, so a view only pays for the pages its entities fall in). `view<T>()` is both the query and the packed list:

```echo
use visu::ecs::{Entities, Entity};

struct Position
{
    public float32 $x;
    public float32 $y;
}

Entities $world = Entities();
Entity $e = $world->create();
$world->attach($e, Position(1.0f, 2.0f));

foreach ($world->view<Position>() as $ent => &$pos) {
    $pos->x = $pos->x + 1.0f;
}

$world->destroy($e);    // stale $e is no longer valid()
```

`get<T>` returns `T&` (mutate in place). `find<T>` returns `ptr<T>` (`$p:$ == null` when absent). Pools are created on first use. `each<A, B>(fn)` joins two (or three) views, iterating the smaller. Destroy recycles the index and bumps the generation. Bound systems add graph passes from `render(Entities, RenderContext)`. `reserveFor<T>(n)` and `createMany(n, into)` size a bulk spawn up front.

Anything that writes a `Transform` every update (a body, a car, an animation track) does it through `Entities.move($e)`, which keeps the previous pose once per update and logs the entity; readers (`moveReader`, `moves`) drain the log, so `ModelSystem` rewrites only what moved and an idle world costs nothing. A teleport or an edit is `changed<Transform>` instead. `PickSystem` is the pick index: every `Pickable` (a world box, layers, a tag) as a leaf of a dynamic AABB tree, kept by its own hooks, queried with `ray`, `overlap`, `any` and `nearest` in O(log n + hits); bound, it is the world's singleton.

## Shaders

Author one Vulkan GLSL program (`quad.vert` / `quad.frag`, `#version 450`). `php tools/shaders.php` compiles it to SPIR-V and MSL: `quad.vert.spv` and `quad.vert.metal` (entry points `vs` / `fs`). A compute-only stem is `name.comp` with entry `cs`. Uniform slot `N` is `layout(std140, set = 0, binding = N)`; Metal shifts that to `[[buffer(2 + N)]]`. Texture slot `M` is `layout(set = 1, binding = M) uniform sampler2D`. Storage buffers are `layout(std430, set = 2, binding = B)` with `B < STORAGE_SLOTS` (8); Metal shifts those to `[[buffer(6 + B)]]` in every stage, clear of the vertex streams at 0/1 and uniforms at `2+N`. A compute stem's `local_size` is its workgroup: the host reads it from the committed `.comp.spv` at load (`ComputeProgram.group`). Generated files are committed so a run does not need glslang. `--check` diffs them.

`scan` picks `.{vert,frag,geo,tessc,tesse,comp}.{shaderSuffix()}` (`spv` / `metal`) and names the program from the relative path. `name+variant` files become permutation refs; `definePermutation` only resolves a scanned variant. A stem that has only `.comp` is a `ComputeProgram` (`ShaderCollection.compute` / `ShaderRef.loadCompute`); `load()` of the collection skips it. `ShaderLoader` is a file reader plus `shaders.manifest` parser — no runtime text preprocessing. `ShaderRef` is the slot QuadRenderer holds. `forget` drops the compiled program, not the ref, so a later `$ref->load()` refreshes without rebuilding passes. Typed payloads go through `RenderEncoder.upload<T>` at a slot (or `UniformBuffer.push` / `bind` for shared data). Slot 0 is per-draw; slot 1+ are shared.

General compute is a pass that opens `RenderContext.beginCompute()` (`Device.beginCompute`), then `setKernel`, `upload` / `bindUniform`, `bindTexture`, `bindStorage` and `dispatch(threads)` (threads, not groups; the kernel bounds-checks the tail), and `endCompute`. It records on the scene command buffer between render passes, so a later draw that reads the buffer (`RenderEncoder.bindStorage`) sees the writes: Metal tracks the hazard, Vulkan emits a compute-to-vertex/fragment barrier at `endCompute` and a write-after-read barrier at `beginCompute`. Buffers are not frame-graph resources yet: add the compute pass ahead of the pass that reads it. Its GPU time is an encoder span like any render pass.

Metal tessellation factors come from a compute kernel recorded into a **pre-render command buffer** (`RenderEncoder.tessellateWith`). That buffer is committed before the frame's render command buffer, so factor writes are visible to the draw even when the request comes from inside an already-open render encoder (shadow cascades, probe faces). Vulkan ignores `tessellateWith`: the tessellation control shader writes the levels. Metal `GpuPass.spacing` must match the `tesse` layout qualifier (`equal_spacing` with `.integer`). Pre-render compute GPU time is not in the per-encoder timestamps.

## Camera

`Camera` is a struct component carrying projection only — mode, near
and far, field of view. The pose lives on the entity's `Transform`, so
the render interpolation is the one `Transform` already does.
Projections come out in 0..1 depth, which is what both backends run.

```echo
use visu::components::{ActiveCamera, FlyingCamera};
use visu::graphics::Camera;
use visu::system::{CameraSystem, FlyingCameraSystem};

$app->systems->bind(CameraSystem());
$app->systems->bind(FlyingCameraSystem($app->input, $app->dispatcher));
Entity $cam = Camera::spawn($app->entities, Vec3(0.0f, 2.0f, 8.0f));
$app->entities->attach($cam, FlyingCamera());
$app->entities->attach($cam, ActiveCamera());
```

Bind `CameraSystem` before anything that reads the camera: `render()`
publishes `CameraData` from the `ActiveCamera` marker, and every later
pass pulls it with `$ctx->frame->get<CameraData>()`. `Camera::spawn`
makes the entity (`Camera` + `Transform`) and does not activate it.
Attach `ActiveCamera` (optional `$tick`) to mark which camera `CameraSystem` publishes. A second
component is the controller: `FlyingCamera` is WASD plus hold-left to
look, `OrbitCamera` sits on a sphere around a target, `RtsCamera` pans a
ground focus (WASD, Q/E yaw, left- or middle-drag orbit, scroll zoom) and can
follow a `Heightmap`; `RtsCamera.follow($entity)` glides the focus after an entity until a pan key
releases it. A camera with none of those is static or scripted —
move its `Transform` from your own system.

`CameraData.ray($ndc)` is the picking ray through a screen point;
`CameraData.project($world)` goes the other way, to x / y in 0..1 from the
top-left plus depth, null behind the eye. Hand that point to FlyUI's
`beginFloat($at, pivot:, id:)` / `endFloat()` to hang a card in the world: a
float leaves the flow, keeps inside the frame, and draws under the screen's
panels in call order (sort far to near). `beginCard(..., solid: false)` lets
the pointer through a card so it never blocks the click on what it labels.

## Films

Cutscenes and trailers are JSON films: shots with a camera way, a lens, and tracks that drive the hour, the wind or whatever the app declares.

```json
{ "title": "Balls",
  "tracks": { "wind.strength": [[0, 0.2], [6, 1]] },
  "shots": [
    { "name": "along", "seconds": 3, "in": { "fade": 0.6 },
      "move": { "rail": [[-12, 1.2, 9], [-4, 1.6, 7.5], [6, 3, 9]], "ride": "smooth" },
      "aim": { "at": [0, 0, 0] }, "lens": { "mm": 35 } }] }
```

`parseFilm` reads one, `Reel::seat` puts it into a place, `CinematicSystem.play` shows it and `Host.movie` writes it to an mp4 through `ffmpeg`. `examples/cinema` does all four; `AGENTS.md`, Cinema, has the rules.

## Deferred PBR

`DeferredRenderer` fills a packed four-attachment GBuffer, measures
ambient occlusion, shades once, and blits the result. It is not an ECS
system: you call it and add your geometry passes in the callback.

```echo
DeferredRenderer $renderer = DeferredRenderer($app->device);
guard $renderer->load() else ($e) { die($e->message()); }
$renderer->setEnvironment(hdri: Texture($app->device, 'sky', HdrPixels::load($path)));

$renderer->render($ctx, $target, function(RenderContext $inner, GBufferData $gbuffer) : void {
    // add passes that write $gbuffer->target
});
```

Shadow casters implement `ShadowCaster`: `prepareShadows` builds per-cascade
draw lists once, `cast` draws into the open depth encoder. Pass them as the
fourth argument of `render`. `ModelSystem` draws every model through the GPU
scene (`GpuScene`): one persistent row per instance, statics resting in spatial
chunks and movers in an active set, culled on the GPU (chunks, members,
meshlets) for the camera, the water mirror, the outline mask, the sun cascades
and the shadow atlas pages, and drawn with vertex pulling and the bindless
material table, one indirect draw per class. `--flag models.gpu=false` keeps
the CPU assemblers for the main views until they are retired. Point lights are
GPU table rows culled into clusters (`PointLightSystem`), and a frame without
them shades none. A `PointLight` with a `direction` is a spot (`innerAngle`,
`outerAngle`): it shades and asks for shadow pages only inside its cone, and
the light pass runs its `+spot` variant only while the table holds a lit spot. A
light rides the top of its Transform parents, so one on a node of a moving
assembly (a car's lamp) follows the move log at the frame's alpha and rests
once the anchor does. Radius or intensity zero writes a dark row: culled, no
shading, no pages.

`renderer->fog` (`HeightFog`) is exponential height fog. With `fromSky` it
takes the sky's colour at the horizon of each pixel from a small table
(`FogSkyLut`, refilled only when the sky moves), so distance fades into the
sky rather than a constant; off, `color` is the constant radiance.

Outlines work the same way. The renderer publishes `OutlineData` before
`fill`; a caster (`OutlineCaster`) adds itself with the world box of what it
highlights and later draws those instances into an rgba8 mask (coverage,
visible, style slot) with its own depth, so the glow shows dimmed behind
occluders. Only a frame with a caster adds the mask and composite passes, and
the composite shades just the highlighted screen rect. `ModelSystem` is a
caster: `highlight($entities, $root, $style)` / `unhighlight` / `clearHighlights`
(an assembly root expands to its model parts once). `outlineStyle($slot,
OutlineStyle($color, $width, $hidden))` sets one of `OUTLINE_STYLES` slots.

With an environment map it bakes an irradiance cube, a prefiltered
specular cube and the BRDF lookup once, then shades with image based
lighting and draws the skybox behind. Without one it falls back to the
sun alone. `examples/pbr` is the whole thing: 50 spheres sweeping
roughness and metallic.

The scene stays linear HDR (rgba16f) through light, sky and water.
`ToneMapPass` is the one display encode, into the output target the
outline and UI draw over. The defaults are ACES (Stephen Hill's fit) at
0 EV with no extra pass. The curve is a baked variant of `tonemap.frag`
per `ToneCurve` (`aces`, `neutral` for Khronos PBR Neutral, `reinhard`,
`filmic`), picked with `renderer->toneMap->curve`, `tonemap curve <word>`
or `--flag tonemap.curve=<word>`; `neutral` is the frame visu drew before
ACES. `renderer->exposure` (`Exposure.auto`) meters
the illuminance on the ground (sun, moon, night ambient on the CPU, the
irradiance probe on the GPU) and adapts through a 1 x 1 history with no
readback. `renderer->toneMap` (`ToneMap.local`) compresses luminance
against an edge-aware base: a 64 x 32 x 64 bilateral grid laid out as a
2D atlas, mixed with a wide Gaussian. `ToneMap.curve = .filmic` runs a
per-channel curve in a widened AP1 gamut with Bradford white balance
folded into its matrix. Colour values a shader reads as numbers (material
`fallback`, instance tints) are linear; convert a picked sRGB colour once
with `srgbToLinear` / `srgbToLinearRgb`. Console: `tonemap`, `exposure`
(`ToneMapConsole`, `ExposureConsole`).

Anti-aliasing is `renderer->antiAliasing` (`AntiAliasing`: an `AaMethod`
and an `AaQuality` tier), off by default, which adds nothing to the frame.
`fxaa` and `smaa` run on the display-encoded frame: the tone-map resolve
writes the pooled `aa.ldr` instead of the output, and FXAA (a 3.11-style
quality pass, presets 10 / 12 / 29 / 39 by tier) or SMAA 1x (luma edges,
blending weights from the reference area and search tables, which
`tools/smaa_tables.py` bakes into `smaatables.eco` and the renderer uploads
at load, then the neighbourhood blend; SMAA's presets by tier) writes the
output before the outline and the UI. `taa` runs on the linear HDR scene
before the tone map: the renderer shifts the camera's projection by a
Halton (2, 3) sub-pixel jitter (`CameraData.jitterBy`, which only
`uniforms()` applies, so culling, picks and `project` stay unjittered) and
`TaaPass` resolves the frame against its history (`taa.history`, two
rgba16f textures the renderer owns): it rebuilds each pixel's point from the
depth (the water pass keeps its depth while TAA runs), reprojects it with
last frame's unjittered projection-view (`CameraUniforms.previousProjectionView`),
adds the geometry's own motion from the G-buffer's `velocity` attachment
(rg16f, only while TAA runs), reads the history with a five-tap
Catmull-Rom, clips it to the current neighbourhood's variance box in YCoCg
and rejects it on a distance mismatch or a camera cut. The motion comes
from the GPU scene: a mover's pose block keeps last frame's matrix in a
fourth row (`scene_resolve`), a skin hands over its previous world and
palette (`GpuScene.write(previous:)`), and the camera draws through the
`model_pull+*_motion` programs, so the frame without TAA runs the programs
it always did. A G-buffer writer that moves on its own writes
`gbuffer_motion(position, previous)` after `gbuffer_write`; every other one
leaves zero motion. Switch it with `aa` (`AntiAliasConsole`: `aa
off|fxaa|smaa|taa`, `quality`, `subpixel`, `history`, `sharpen`, `jitter`,
`debug velocity|rejection`), `--flag aa=<method>` or
`RenderQuality.antiAliasing`.

## Draw calls

`DrawCallAssembler<P>` turns per-frame submissions into merged
instanced draws. `P` is your per-instance payload; the assembler
prepends the model matrix and hands you the vertex layout to match.

```echo
DrawCallAssembler<Material> $dca = DrawCallAssembler<Material>($device);
MeshHandle $sphere = $dca->register($mesh, $bounds);

$dca->clearInstances();
$dca->submit($sphere, $transform->local(), $material);
$dca->build($camera->frustum, $camera->position);
$dca->execute($enc, $pass);
```

`build` culls against the frustum, sorts by mesh then distance, and
merges runs of the same mesh into one draw. The instance stream goes
through the frame's ring, so nothing is uploaded twice.

## Textures and cubemaps

`Pixels::load` decodes a PNG, `HdrPixels::load` a radiance map, and
`Texture($device, $name, $pixels)` uploads either. A cubemap is a
`Texture` with `TextureKind::cube`: six square slices in the order
+X -X +Y -Y +Z -Z. A 2D array is `TextureKind::array2D` with
`TextureDesc.arrayLength` slices; `upload(face:)` writes one.

```echo
TextureDesc $desc = TextureDesc($format: .rgba16f, $width: 512, $height: 512);
$desc->kind = .cube;
$desc->mips = mipCount(512, 512);
$desc->usage = TEXTURE_SAMPLED | TEXTURE_RENDER_TARGET | TEXTURE_TRANSFER_SRC | TEXTURE_TRANSFER_DST;
Texture $cube = Texture($device, 'sky', $desc);

$cube->upload(face: 2, 0, $bytes, $size);          // write one face
ColorTarget $target = ColorTarget($cube, face: 2, 0);   // or render into it
$cube->generateMipmaps();
$cube->dump('var/face2.png', face: 2, 0);
```

Sampling takes a direction, so wrap modes never apply to a cube. A pass
that renders into faces owns the transition back to readable.
