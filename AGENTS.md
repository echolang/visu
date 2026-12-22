# visu

`visu` is a game engine for Echo: windowing, a compile-time GPU device so Vulkan and Metal share one call site, a render graph, deferred PBR, ECS, assets, and the Host loop. Metal is the default on Darwin. There is no runtime switch. `--define VISU_BACKEND_VULKAN` forces MoltenVK there; everywhere else Vulkan is the only arm. Same type name `Device` behind `#[if:]`. Window examples run until the window closes; `--define VISU_FINITE` stops them after 120 swaps (`visu::finiteDone`).

This repo is the successor to PHP VISU at `~/Developer/phpgl/visu`. That tree is the source of design intent. This tree is the Echo port (math, OS/window, GPU, render graph, shaders, ECS, signals, Host, Quickstart, scenes, geo, FlyUI, camera, draw-call assembly, deferred PBR, audio, assets, dcapture, profile). It is not a line-for-line port.

The product is a smooth, consistent framerate. Correctness that hitchs is not done.

## Frame time

Every system, pass, and shader that runs in the loop has to be cheap enough to hold a stable frame. When implementing or changing anything on tick, update, render, Host `build`, a pass, or a shader:

1. Cost it at real data size, not the unit-test case. A 4097 x 4097 heightmap, thousands of instances, five shadow cascades.
2. Wrap new hot work in `visu::profile::begin` / `end`. After the change, capture a profile (F2 graph, `profile` verb, dcapture `profile` step, `examples/gputimeline`). Read the numbers.
3. If the honest cut is slow and wants a different architecture, stop and warn before writing it. Do not make it work with a nested loop, a per-frame alloc, a full-world scan, or a GPU readback and call it later.

**Budget.** 16.6 ms wall to wall at 60 Hz. Host splits the frame: `profile::begin('build')` is CPU (cull, pack, graph setup, scene callback). `finishFrame` profiles `render` around `pipeline->execute`. A 16 ms `build` drops the frame even if the GPU is idle. Spikes matter as much as averages.

**Per-frame work is O(visible), not O(world).** Do not walk a heightmap, every instance, or every entity every frame unless that is already the architecture. `Heightmap.min()` / `max()` are cached (`lo` / `hi`, filled by `recount()` and kept in step by `set()`). Calling an uncached min/max every frame on Siena cost ~80 ms in `build`. Cache derived data. Invalidate on write.

**No heap in the displayed frame.** Echo arrays, maps, and strings are heap objects. Growing them reallocs and invalidates every borrow. Allocate storage at load, or once on first use that is not in the displayed frame. `reserve` / `arr::room` to capacity, then reuse: reset `count` and fill. Do not `array<T>()` a new buffer each frame. `fixed_array` when the length is a type fact. Transient GPU goes through `UniformBuffer` / `allocTransient`, not a new `Buffer` per draw. `Pool.cache` is for long-lived GPU helpers, not per-draw objects.

Load, cook, scene `load`, bake passes, and console verbs can allocate. The displayed frame cannot.

Smell:

- `array<T>()` / `map<K, V>()` / `arr::room` inside update, render, cull, pack, or `Pass.execute`
- string interpolation or `str::concat` in a hot loop (O(n^2) allocs; use `$buf->append`)
- `attach` / spawn while the frame is running
- a `*Data` payload that owns a fresh array every `Frame.set`
- GPU readback (`capture`, `dump`, `waitIdle`, `copyTexture`) on the play path

**Precalculate.** If a value does not change this frame, do not recompute it this frame. Bounds, heightmap min/max, octree occupancy, shader permutation picks, flag-derived raster state: compute on load or when the source dirties (`Flags.version`, a setter). An `if` that walks data to decide "still the same" is still the walk. Cache the answer.

Refuse per-frame:

- recounting a heightmap, rebuilding an octree, recooking a mesh
- hashing or sorting a whole instance list to see if anything moved
- `find` plus a linear scan when a handle was already known
- sampling every texel to answer min/max/contains
- rebuilding GPU resources because a bool flipped (keep the object, swap raster or params)

**Keep GPU work on the GPU.** Tessellation factors, instance planting, anything that is a frustum test over a grid: compute kernels and vertex shaders, not a CPU loop that uploads a new buffer. `RenderContext.beginCompute` runs a kernel on both backends; `RenderEncoder.tessellateWith` records Metal factor compute into the pre-render buffer; Vulkan leaves factors to the tessellation control shader. Do not read back to decide the next draw.

**Systems that do nothing this frame cost nothing.** `Schedule` is filled once at bind. `$schedule->update = false` / `$schedule->render = false` drop the system from that phase list. Tickers (`every(n, offset:)`) spread expensive simulation across passes. Bind order is execution order inside a phase.

**Warn.** If a request implies O(n^2), a full-map walk, a per-instance entity, a GPU readback, a fresh array per frame, or an expensive check that could be a dirty flag, say so in the plan: this will hitch, here is the architectural alternative (instancing, compute, spatial index, cache, LOD, amortize across tickers). Do not implement the slow cut silently.

**Measure.**

```echo
visu::profile::begin('cull');
// ...
visu::profile::end();
```

Profiling is a process singleton (`visu::profile::profiler()`). Names are literals so siblings fold. GPU time is per render-graph pass (`Device.gpuBegin` around `Pass.execute`): a nested CPU scope inside a pass has no GPU time (dash), never zero. HUD `GPU:` is the union of scene intervals, not the sum of pass times and not command-buffer occupancy. `VISU_RELEASE` strips measuring bodies, not call sites.

## Architecture

Prefer a clean, extensible architecture over just getting something working. A private copy of Raster, a second bind path, a duplicated type, a one-off shader permutation that cannot be named, or an API that only today's caller understands is the wrong cut even when it compiles.

The engine is the place that owns engine state. Games (Room & Vine included) should not fake a missing knob. In most cases a breaking change here is the honest cut: rename a slot, change a `*Data` payload, add a GBuffer attachment, widen `DeviceProtocol`. Do not preserve a bad API to spare the game a recompile.

The same rule applies downward. Changing visu's requires is completely feasible when that is the cleaner architecture: `libmetal`, `libvulkan`, `libglfw`, `libminiaudio`, `libjson`, and echoc itself. Those trees live as sibling checkouts under `~/Developer/echolibs/` (vendor entries are symlinks). A missing Metal encoder call, a Vulkan descriptor or barrier, a GLFW window fact, or a language feature the honest API needs is a change in that repo, not a private copy inside visu. Do not wrap around a dependency gap.

The next feature should plug in. One `System`, one component struct, one `ConsoleCommandHandler`, one `Pass`. `Frame.set<T>` is one producer per type. A new deferred filler is a callback that writes the GBuffer, not a copy of `DeferredRenderer`. A new console verb is a handler in `src/console/`, not a method on a system.

If echoc refuses something that should work, or the honest cut needs a language feature that is missing, stop and say so. Do not invent a workaround in this tree either.

## Physics

`visu::physics` (`src/physics/`) wraps libbullet (`#[depends: "../libbullet"]`, Bullet 3.25 vendored and compiled in) the way `visu::audio` wraps miniaudio: `bt::` appears only in `src/physics/` and `src/system/physics.eco`, so an app attaches visu components and never names the backend, and another backend replaces those files only.

- Components: `Collider` (static alone), `RigidBody` (`BodyKind` dynamic / kinematic, root entities only), `Sensor` (query-only volume). No backend handle in a component.
- `PhysicsWorld` (scene-scoped): bodies in rows sized at construction, an entity map per role, a `ShapeCache` (one backend shape per primitive and millimetre-quantised scale), and queries in visu types (`ray`, `sweep`, `slide`, `overlap(into:)`). A `heightfield(Heightmap)` borrows the map's samples in place (`HeightmapSamples` over libbullet's `HeightSamples`) with the range from the cached `min` / `max`. A `mesh(CollisionMesh)` is a static triangle mesh (libbullet `Shape::mesh`, a `btBvhTriangleMeshShape` over its own copy), placed by the whole `Transform`, scale included; neither is cached or can be a query probe, and neither can move.
- **Grip.** `Collider.grip` (1 by default) is the surface's tyre grip. The body's row keeps it and every `PhysicsHit` carries it, so a wheel ray hands it to the tyre solve in the same step (`VehicleWheelState.surface`); an app sets it on its ground, never per wheel.
- `PhysicsSystem`: hooks build, re-place (`changed<Transform>`, a new scale rebuilds) and drop bodies; attaches wait in a pending list built at `begin` or the next step. One `advance` per pass capped by `maxStepsPerUpdate`; kinematics read from `Transform` (O(kinematic)), awake dynamics written back from one `moving` batch (O(awake)), previous poses stored for interpolation. Update-all-aabbs is off; a moved static refreshes its own box.
- `PhysicsDebug` is a `SceneDrawer` (a `GeometryFiller`) over `DebugLines` (`physics.debug` flag, `physics debug` verb), built with the world, the `Entities` and the device and attached to the renderer like any drawer; `PhysicsConsole` owns the `physics` verb. Each `Vehicle` adds its suspension and tires (`drawVehicleDebug`, `vehicledebug.eco`: travel rail and bump stop, the spring as a coil coloured by compression, the wheel turned and spun and tinted by the grip it uses, contact and normal, load, `fx` / `fy`, the anti-roll bar, centre of mass, velocity, steering heading) on a second line set drawn with depth test off, since the springs sit inside the wheel wells. `PhysicsWorld.debugVehicles` switches it (`physics debug vehicles on|off`, `physics.debug.vehicles`).
- libbullet additions made for this cut: borrowed heightfield, `World.advance`, body slots with `World.moving`, `World.reserve`, `World.refresh`, a facing sweep (`sweep(..., facing:)`, what collide and slide needs), fill-into query variants, `Body.setDebugDraw`.
- **Steppers.** A `PhysicsStepper` added with `PhysicsSystem.addStepper` (an id back, `removeStepper(id)` in `unregister`) runs inside every step, after the kinematic read and before `advance`, so it obeys `paused`, `maxStepsPerUpdate` and either clock. Never push bodies from an `every(1)` ticker: on the update clock that runs once a pass and stacks impulses at 4x. A stepper reads bodies through `PhysicsWorld.body(Entity) : PhysicsBody?` (dynamic only, one map lookup, never kept past the step): centre-of-mass pose, `origin()`, velocity at a world point, local inverse inertia, and impulses that are quiet by default (`wake: true` to wake), so a body held by small pushes still sleeps. `ray(..., ignore: PhysicsBody?)` passes through one body.
- **Vehicles** (`Vehicle` component, `VehicleSpec` class shared per kind, `VehicleSystem : System, PhysicsStepper`, bind after `PhysicsSystem`). Bullet owns the chassis; `stepVehicle` casts a ray per wheel (`ignore:` the chassis), solves spring, bump stop, damper and anti-roll (a bar whose other wheel hangs free twists only as far as that wheel's spring lets it) into an up impulse at the contact, then per wheel (alternating order each step, Gauss-Seidel on fresh velocities): the tire frame on the contact normal, patch velocity relative to the ground under it and predicted through this step's gravity, slip ratio over `max(|Vx|, lowSpeed)` and slip angle `atan2(Vy, max(|Vx|, lowSpeed))` (a sideways creep at a standstill is a small angle, not a slide), load `rest^(1-r) inst^r`, drawn `TireCurve`s (monotone cubic, 12 points, combined-slip curves both ways). The longitudinal impulse is solved, not guessed: `j = reach * curve(slipAfter)` by bisection between none and what zeroes the slip (`solveSlip`), with the wheel and the chassis's useful mass (`m * load / sum`) sharing it. A brake that can hold the wheel still makes the chassis answer alone, through its effective mass at the patch along the tire's forward, never past stopping it; creeping slower than `lowSpeed` a held tire grips statically up to the curve's peak, so a parked car stops on a slope and sleeps. A brake that cannot hold it still works against the spin up (the wheel starts its unspent `hold` behind standing still and never ends turning backward), so the brakes bite all the way to a stop. `wheelOmegaClamp` keeps the wheel from crossing the road's spin; the lateral impulse is capped by `|Vy|` times the effective mass at the patch. The linear part goes through the centre of mass, the angular part with pitch and roll scaled (`pitchScale`, `rollScale`); collisions and springs are never scaled. A dynamic body under a wheel (a crate, another car) gets the spring and the tire back, whole and woken, and its effective mass joins every clamp; kinematic ground is still taken as still. Assists sit above: yaw toward `v tan(steer) / wheelbase` (capped at `|g| / v`), out of a drift past `driftLimit` (gated on the speed over the ground, so a sideways slide is caught; nose toward the velocity, tail in reverse), upright in the air only while driven (`Vehicle.driven`: a pitch and roll rate of `airRight` per radian of tilt, reached at most `airRightMax` rad/s² at a time, so it settles without swinging past), then drag. A wheel off the ground winds down by `wheelDrag`. Asleep, a vehicle costs nothing, driven or not: a driven one is never held awake (Bullet keeps a whole island awake round a body that cannot sleep, so a car resting against a pile would hold every box of it awake), it wakes on the step its controls throttle or steer (`controlsAsk`); `update` poses the wheel nodes (`Vehicle.wheelNode`) through the move log. Console: `vehicle`, `vehicle wheels [i]`, `vehicle tune <knob> <x>` (`VehicleConsole`).
- `ChaseCamera` / `ChaseCameraSystem`: a third-person boom behind a target, eased to its heading and part way to its velocity, lengthened with speed, right-drag look that eases back, eye clamped over `ground`. `snapFrom(camera)` swings in from another camera.
- `FirstPersonCamera` / `FirstPersonCameraSystem`: the eyes of a target. It owns `yaw` and `pitch` (whoever walks the target reads them) and eases its height over stairs and when `eyeHeight` changes. Bind it after what moves the target. `CameraSystem.blend(seconds)` eases the published pose and fov from the last frame's to a newly active camera's.
- libbullet additions for vehicles: `World.ray` / `sweep` with `ignore:`, quiet `Body.push` / `pushTorque`, `Body.inverseInertia`.
- Headless examples: `echoc run -m examples --target physics` (bodies on a heightfield, a kinematic paddle), `--target physics_scale` (a 4097 x 4097 field: about 30 ms to build, about 1 us a long ray).

## Local docs, never git

`AGENTS.md`, `CODESTYLE.md`, `PLAN_MODERNIZE.md`, `PLAN_PBR.md`, `README.md`, and `TODO.md` are working notes on disk only. Never `git add` them, never commit them, and never list them in `.gitignore`. Putting the names in `.gitignore` still writes them into history. Keep them untracked.

## Echo skill (mandatory)

Before writing, reviewing, or debugging any `.eco` file, load the **echolang** skill:

- Skill: `echolang`
- Path: `~/.claude/skills/echolang/SKILL.md`

Read the skill references the job needs (`language.md`, `best-practices.md`, `architecture.md`, `tooling.md`). Echo has a PHP-like surface; **PHP will not compile**. No `new`, no `main`, no exceptions, no ternary, no map literals. Visibility defaults to module: library surface must be `public`. Failures return `result<T, E>` with an enum as the error type.

## Compiler and language bugs

If echoc refuses something that should work, or the honest cut needs a language feature that is missing, stop and say so. Do not invent a workaround (`unsafe` recast, a second bind path, a duplicated type, a private copy of an API). We can and should fix the compiler and the language.

## Code style

How new `.eco` should look is in `CODESTYLE.md`. Rules come from this tree; when unsure, copy a reference file listed there.

## Predecessor

When a type, pass, or behaviour already exists in PHP VISU, read the PHP source first, then reshape it for Echo (structs vs classes, `Device` as a class handle instead of a global `GLState` object, `result` instead of throws, type-keyed `Frame` instead of `PipelineContainer`). PHP agent notes: `~/Developer/phpgl/visu/CLAUDE.md`.

Name map (not a completeness claim):

| PHP VISU | Echo visu |
|---|---|
| `GLState` | `Device` (class; the app constructs one, GPU objects store the handle) |
| `PipelineContainer` | `Frame` (type-keyed blackboard) |
| `PipelineResources` | `Pool` |
| `RenderContext` | `RenderContext` (`beginRender` opens a `RenderEncoder`) |
| `RenderPass` | `Pass` (interface; concrete passes are classes) |
| `GL\Math\*` | `visu::math` (`Vec2` / `Vec3` / `Vec4`, `Mat4`, `Quat`) |
| `VISU\Geo\Transform` | `visu::geo::Transform` (struct component; `Pose` snapshot for lerp; parent is `Entity::none()`) |
| `AABB` / `AABB2D` / `Plane` / `Frustum` / `Ray` | `visu::geo` structs. `Frustum(const Mat4&)` is Gribb/Hartmann |
| `Geo\Math` | free functions: `visu::math::sgn` / `mix(float32)`; `projectOnPlane` / `rotationBetween` / `facing` in `visu::geo` |
| `Geo\Primitive\VertexLayout` | `PrimitiveLayout` + `Attrib` (CPU write recipe). GPU `VertexLayout` is `visu::graphics` |
| `Cube` / `Sphere` / `Cone` / `Cylinder` / `Plane` (mesh) | free functions on `PrimitiveBuilder&` |
| `VISU\OS\Window` | `visu::os::Window` (compile-time arm: glfw or ios; `WindowProtocol` is the checklist; chrome / `keyState` stay on the GLFW class) |
| `Input` | `visu::os::input::InputHub` (`WindowEventHandler`; poll vs frame edges; `dispatch<T>` of the fact structs; `claim` mutex) |
| `VISU\OS\Key` | `visu::os::input::Key` (closed enum). GLFW ints are `map glfw : int32 for Key` in `src/os/glfw/key.eco` |
| `InputActionMap` | `visu::os::input::ActionMap` (`Binding` key/button/click, not a virt button int; matching handle returns `Flow::stop`) |
| `InputContextMap` | `visu::os::input::ContextMap` (named `ActionMap` sets; `switch` / `switch(next:)`) |
| `ShaderStage` | `ShaderModule` (`ShaderKind` enum; `GpuObject`) |
| `ShaderProgram` | `ShaderProgram` (`link`; `id` is the PSO key; `GpuObject`) |
| `ShaderFileLoader` | `ShaderLoader` (file reader + `shaders.manifest`; no text preprocess) |
| `ShaderCollection` | `ShaderCollection` (`scan` a directory or `register` files; `load` / `program` by name) |
| (none) | `ShaderRef` (the slot, base or variant; QuadRenderer takes this, not the collection) |
| (none) | `GpuPass` (helper: program + `VertexLayout` + `Raster`; `bind` / `draw<T>`; not the render-graph `Pipeline`) |
| `QuadVertexArray` / `BasicVertexArray` | `Mesh` (`.quad($device)`, `.cube($device)`; layout on `GpuPass`) |
| (none) | `QuadRenderer` (holds a `ShaderRef`; `pass` mints `QuadPass<T>`). `QuadPass<T>` draws through `GpuPass` |
| (none) | `UniformBuffer` (per-frame ring `push<T>` / `bind`; not a `GpuObject`) |
| `EntitiesInterface` + `EntityRegistry` | `Entities` |
| entity `int` | `Entity` (versioned `uint32`; `Entity::none()` is the invalid id: `null` is a keyword) |
| `array<int, object>` per class | `View<T>` (EnTT-style sparse set; structs packed inline) |
| `SystemInterface` | `System` (`render` takes `Entities` + `RenderContext`) |
| `SystemRegistryTrait` | `Systems` |
| `registerComponent(Foo::class)` | `register<Foo>()` (optional; pools are lazy) |
| `tryGet` | `find` (`ptr<T>`; `$p:$ == null`) |
| `view` / `viewWith` | `view<T>()` / `each<A, B>(...)` |
| `Dispatcher` + string keys | `Dispatcher` (type-keyed: `register<T>` / `dispatch<T>`) |
| `Signal` base + `stopPropagation` | `Flow` (`proceed` / `stop`) returned by handlers |
| `SignalQueue` / `SignalQueueLimited` | `Queue<T>` (`queue<T>()`, `queue<T>(limit:)`) |
| `*Signal` | `visu::signal::{KeySignal, CharSignal, CursorSignal, CursorEnterSignal, ClickSignal, ...}` (no `Window` on the fact) |
| ClanCats Container / `GameContainer` / `.ctn` | `Services` (type-keyed; definitions are Echo functions, not `.ctn`) |
| `VISU_PATH_*` | `Paths` |
| `VISU\OS\Logger` (static) | `Logger` (instance on `Services`; process logger via `installLogger` / `ensureLogger` / `currentLogger` / `info`) |
| `GameLoop` + `GameLoopDelegate` | `visu::runtime::{GameLoop, GameLoopDelegate}` (the driver hands the delegate to `pulse` / `start`; `advance` for tests) |
| `EventLoop::main` / `registerMain` / `defer` | free functions `currentLoop` / `registerMain` / `unregisterMain` / `defer` (`main` is reserved) |
| `Timer` / `TimerHeap` | `Timer` (heap is internal) |
| `GL\Audio\Engine` | `ma::Engine` (libminiaudio; not wrapped). The app constructs it: not a `Services` payload |
| `GL\Audio\Sound` | `ma::Sound` |
| `MusicPlayer` | `visu::audio::MusicPlayer` (`register` / `add` / `scan`, `play` / `switchTo`; asserts `hasMain`) |
| `MusicPlayerTrack` | `visu::audio::Track` (stream + loop + no spatialization) |
| `MusicPlayerException` | `visu::audio::PlayerError` |
| `glfwGetTime` | `visu::runtime::seconds()` (monotonic seconds since first call) |
| `DebugConsole` | `DebugConsole` (command side; claims `InputHub` on toggle; overlay waits on bitmap fonts) |
| `VISU\Instrument` | `visu::instrument` (`Instruments` registry, `Source` / `Sample`, VG `Overlay`) |
| (none) | `visu::profile` (`begin` / `end` scopes, `Profiler`, `FrameProfile`, `StatsBook`; graph tab, `profile` verb, dcapture `profile` step) |
| `Quickstart` / `QuickstartApp` | `visu::quickstart::{Quickstart, App, Options}` (closures, no subclassing) |
| `App\Scene\BaseScene` (starter, not VISU) | `visu::scene::Scene` (interface; construct is cheap, `load` / `unload`) |
| `$currentScene` / `$nextScene` on starter `Game` | `visu::scene::Director` (`switch` queues, `apply` after present + `waitIdle`) |
| `SwitchToSceneSignal` + `'scene.switch'` | `visu::scene::SwitchSignal` (fact; Director `listen`s) |
| `FlyUI` / `FUI*` | `visu::ui::{Ui, Theme, Layout, Choice}` packed node table; `$opt->ui` |
| `Camera` (+ its embedded `Transform`) | `visu::graphics::Camera` (struct component, projection only) plus the entity's `visu::geo::Transform` |
| `CameraProjectionMode` | `Projection` (`perspective` / `orthographicScreen` / `orthographicWorld` / `orthographicStaticWorld`) |
| `CameraData` | `CameraData` (`Frame` fact, `public const`; `uniforms()` is the slot-1 payload) |
| (none) | Frame blackboard facts are `*Data` classes (`CameraData`, `GBufferData`, `SceneTargetData`, `BackbufferData`). GPU layouts that are not Frame facts stay `*Uniforms` (`CameraUniforms`) |
| `VISUCameraSystem` | `visu::system::CameraSystem` publishes `CameraData` from `ActiveCamera`; `Camera::spawn` + `ActiveCamera::activate` (records the tick, detaches any other marker); `FlyingCamera` / `OrbitCamera` components driven by their own systems |
| `GL\Rendering\DrawCallAssembler` (php-glfw C) | `DrawCallAssembler<P>` (plain Echo; cull, sort, merge, transient instance stream; index ranges and a material key in the sort) |
| `LPObjLoader` (OBJ) / BetaBrain's assimp + `.bbm` | `ModelCooker` (glTF 2.0 + `.vmod` → per-part `VMDL` + `Assembly`), `decodeModel` / `spawnAssembly` |
| `LPModelCollection` / BetaBrain `ModelManager` | `ModelBank` (models + `MaterialGpu`, app-owned, outlives scenes) |
| `LPModel` / `LPMesh` / BetaBrain `ModelObject` | `Model` / `ModelLod` / `ModelPrimitive`; an assembly is parts + parented nodes |
| `LPStaticModel` / `LPDynamicModel` | `StaticModel` / `DynamicModel` (`visu::components`); `spawnAssembly` builds the tree |
| `LPRenderingSystem` / BetaBrain `RenderSectors` + `RenderDynamics` | `visu::system::ModelSystem` |
| `DrawCallAssembler::CULL_OCTREE` (native) / BetaBrain's 256-cell grid | `visu::geo::Octree` (loose, index-based) |
| `setLodTable` (never called from PHP) / `lod_distance_1..5` | `ModelLod.distance`, `lodBias`, `lodIndex()` |
| PHP `DebugDraw` / BetaBrain's immediate-mode lines | `DebugLines` (`visu::graphics`, transient ring, no owned buffer) + the `debug_lines` program; `ModelSystem`'s `model bounds` / `model octree` verbs draw through it |
| `Texture2D::fromDisk` | `Pixels::load` (PNG) / `HdrPixels::load` (.hdr) → `Texture($device, $name, $pixels)` |
| `Cubemap` | `Texture` with `TextureKind::cube` (`upload(face:)`, `capture(face:, mip:)`, `ColorTarget(tex, face:, mip:)`) |
| (none) | `TextureKind::array2D` is N 2D slices (`TextureDesc.arrayLength`, `upload(face:)` writes one, GLSL `sampler2DArray`) |
| `HDRIToCubemap` | `EnvironmentPass` (bakes on the first frame that has an HDRI) |
| `IBLPrecomputePass` / `IBLCache` | `IblPass` / the renderer's baked flag |
| `GBufferPass` | `GBufferPass` (6 colour attachments: position/normal/emissive rgba16f, albedo/material rgba8, id r8, plus depth) |
| `DeferredLightPass` | `LightPass` (variants `lightpass`, `+env_cubemap`, `+ibl`) |
| `SSAORenderer` | `SsaoPass` + `SsaoBlurPass`, `SsaoQuality` |
| `CubemapPass` / `CubemapRenderer` | `SkyboxPass` |
| `LPRenderingSystem` | `DeferredRenderer` (not an ECS system; the app calls `render`) |
| `DirectionalLightComponent` | `DirectionalLight` (struct on the renderer) |
| `ShaderCollection::getPermutation` defines | offline variants (`#pragma visu variant ibl USE_IBL=1`) |

## Commands

```bash
epm install
echoc test
echoc test --filter group:glfw    # needs a display; pixel checks skip on Darwin
epm install -m examples
echoc run -m examples --target clear
echoc run -m examples --target pipeline
echoc run -m examples --target shader
echoc run -m examples --target flyui
echoc run -m examples --target flyui --define VISU_FINITE
echoc run -m examples --target quickstart
echoc run -m examples --target fullapp
echoc run -m examples --target fullapp --define VISU_FINITE
echoc run -m examples --target pbr
echoc run -m examples --target pbr --define VISU_PBR_DUMP --define VISU_FINITE
echoc run -m examples --target audio
echoc run -m examples --target audio --define VISU_FINITE
echoc run -m examples --target gpucheck
echoc run -m examples --target gputimeline                 # GPU timestamp spans on the real device
echoc run -m examples --target fullapp --define VISU_RELEASE --define VISU_FINITE   # profiler compiled out
echoc run -m examples --target clear --define VISU_FINITE   # 120 swaps, then exit
echoc run -m examples --target clear --define VISU_BACKEND_VULKAN --define VISU_FINITE
echoc test --define VISU_BACKEND_VULKAN
echoc run -m examples --target cli -- paths
echoc run -m examples --target cli -- log --message hi
php tools/shaders.php              # resources/shaders + example/test trees → .spv + .metal
php tools/shaders.php --bake       # also rewrite the baked *shader.eco files (BAKES in the tool)
php tools/shaders.php --check      # includes the baked files
```

Commit `module.eco` and `epm.lock.json`. `vendor/` and `ecobuild/` are gitignored.

Do not run `epm install` / `epm update` while `vendor/echolang/*` are sibling-repo symlinks: epm follows the symlink and can empty the target (this already wiped `libglfw`). Edit the lock by hand and leave the symlink in place.

## Renderer architecture

- **The displayed frame allocates nothing in the graph.** Host owns one `Frame` and its pipelines (`scenePipe`, `presentPipe`) for the process and calls `Pipeline.reset()` each frame. Resource names are interned once (`GraphSchedule`: ids, flat edge columns, Kahn over persistent arrays with the add-order tie-break); `TargetRef` / `TextureRef` are cached by name. Passes are persistent objects the renderer builds once and re-adds after a `prepare`; `setup` only declares.
- **Scene drawers.** What draws into the deferred frame is a `SceneDrawer` attached once (`DeferredRenderer.attach`, in G-buffer order): `prepare(ctx, SceneViews)` returns the views it draws (`SCENE_VIEW_GBUFFER | CASCADES | MIRROR | OUTLINE | TRANSPARENT`), and the renderer recasts each drawer once into `GeometryFiller`, `ShadowCaster`, `ReflectionCaster`, `OutlineCaster` and `TransparentCaster` lists (`blend`, over the lit scene in `TransparentPass`). `render(ctx, target)` takes no closure. A Quickstart app binds `RendererSystem` last, so every camera has published before a drawer prepares.
- **Features of the renderer.** `Atmosphere` owns the sky-view tables (main and mirror) and the aerial table (`AtmosphereTable` with `skyViewTableDesc()` / `aerialTableDesc()`, refilled only when `skyViewKey` moves) and the dome lighting; `PostChain` owns god rays, exposure and the tone map chain; `SunShadows` the cascades. `DeferredRenderer` adds them in `addScene` / `addDepthViews` / `addLighting` / `addMirror`. The legacy fog and sky (`fog.model=legacy`, `FogSkyLut`) are gone.
- **Settings, not flags, in constructors.** Flags are read in one place (`visu::app::rendererSettings`, `sceneSettings`, `pointShadowSettings`, `src/app/graphicsflags.eco`); `DeferredRenderer(device, RendererSettings)`, `GpuScene(device, GpuSceneSettings)` and `ShadowAtlas(device, PointShadowSettings)` take the typed result, and `apply` / `configure` change it live. What a settings screen chooses goes through `DeferredRenderer.applyQuality(RenderQuality)` (SSAO, shadows, the god-ray tier, the two tone switches, the anti-aliasing method and tier), which rebuilds only what changed; shadows switch on with a copy of `shadowLayout`. The window a settings screen asks for goes through `Host.display(Display)`, which keeps the last one so a graphics-only apply never re-enters fullscreen.
- **Anti-aliasing is one stage, three methods.** `DeferredRenderer.antiAliasing` picks, `AntiAliasStage` runs it; `AntiAliasChain` (FXAA, SMAA's three `AaStagePass`es; `SmaaTables` live on `DeferredCache`) runs between the tone-map resolve and the outline, `TemporalAa` (jitter, history, `TaaPass`) between the lit scene and the tone map. Only `CameraData.uniforms()` applies the TAA jitter, so every main-view upload (G-buffer, light pass, terrain) carries it and nothing on the CPU sees it. Motion is opt-in per G-buffer writer (`gbuffer_motion`) and per GPU scene row (`SceneViews.motion`, `write(previous:)`); off, no target, jitter, attachment or program changes. A new temporal effect reads `CameraUniforms.previousProjectionView` and `GBufferData.velocity` rather than keeping its own matrices. A pass that accumulates over frames holds a `TemporalHistory` (two targets, the last camera, `kept` for cuts), not its own pair.
- **Ray tracing.** `DeferredRenderer.rays` (`RayTracing`) is always there: features `request` it, a flag or `ray on` `pin`s it, and it builds the top level only when something traces. A `RaySource` (`add` at register) writes rows in `writeRays` and ends with `RayWrite.advance`; `SceneRays` is the scene's own. An app's triangles go in once with `RayTracing.addMesh(name, positions, indices)`: the `RayMesh` stays valid while tracing goes off, on or to a new bank. Row layout and the indirect count are device facts (`DeviceLimits.rayRowLayout`, `rayIndirectCount`).
- **Model views.** `ModelSystem` keeps the ECS hooks, the rows and the moves; the CPU draw path (`CpuModelViews`: the `ModelLane`s, the static octree, interpolation) exists only with `models.gpu=false` or without bindless. In GPU mode the bank drops every model's classic mesh (`ModelBank.dropClassicMeshes`, `Model.mesh` null) and the arena is the only copy.
- **A finish is a model over another's vertices.** `ModelBank.finish(model, Finish)` returns a model id (`base@finish`) with its own meshlet records and runs (`MeshArena.refinish`, 64 bytes a meshlet) and the base's words, so a repaint is a new id on `StaticModel` / `DynamicModel` plus `Entities.changed`, never a second mesh, a per-instance override or a shader branch. Make at a load step what an edit may ask for. Slots go by the material id the `.vmod` binds.
- **Surface frames** (`SurfaceFrame` on `StaticModel`): where a model stands in the thing it is part of, plus a seed from a saved id. A `.vmat` opts in: `crop` cuts each copy from its own spot of the texture (never a cut-out or an atlas), `breakup` / `breakupMetres` lay a slow tone over the whole. Eight bytes in the scene row's spare words, evaluated in `model_pull` (`visu/surface.glsl`); a material without the keys draws as before. GPU scene only, skins and movers have none.
- **Things hang on an assembly through `mount`.** Sockets are its named nodes (a node without a part marks a place). `mount` / `unmount` own the parent link, the node name and the `Attachment`; `changedAssembly`, `despawnAssembly` and `ModelSystem` walk mounted assemblies too (`assemblyParts`). Never write `AssemblyInstance.nodes` or a mounted child's parent by hand. A `Pickable(local:)` follows its entity by itself.
- **Buildings keep the sky out through `Enclosures`** (`DeferredRenderer.enclosures`, `src/graphics/enclosure/`). The IBL probe is the light of an open field; an `Enclosure` holds, per probe of a grid in the building's own frame (36 x 16 x 36 m, a voxel under 0.2 m, a probe every four), the share of it that comes through the openings, bounces included. The app `add`s one, fills its boxes and `commit`s; it never sees a probe. The share is geometry only: the sun and the clock never dirty it. A solve is 8 sweeps of 64 rays a probe from the dark, `ENCLOSURE_BUDGET` probes a frame, so the same walls always give the same light; an edit during a solve starts it over and a stale result is never shown. `deferred.enclosure` writes SSAO and the two shares (diffuse, specular) into one target that the light pass reads in SSAO's slot (`frameOcclusion`), scaling only ambient light. Off, or with no building, no pass is added. `ENCLOSURE_SLOTS` (8) buildings; a further one, and what lies outside the volume, keeps the open field's light. Glass reads it, the water mirror does not. The lookup is `visu/enclosure_light.glsl`, its slots set by the includer. In `enclosure.frag` read a probe from the buffer twice rather than index an array of them: the array cost most of a millisecond. Checked by `checkEnclosure`.
- **Light bounces indoors through `EnclosureGlow`** (`Enclosures.bounce`, on by default; flag `light.bounce`, console `enclosure bounce on|off|<gain>`). Over the same voxels and probes: the key light and the 24 strongest lamps (no spots) that reach a building, off its walls in their own tone. The owner hands the tone over with the boxes (`EnclosureGrid.put(key, boxes, tone)`, `paint` for a repaint); `Model.tone` is a model's mean colour, from the last mip of its maps. A solve starts from the dark, 4 sweeps, 2048 probes a frame, then fades in over 12 frames; it runs only after the key light turned half a degree or changed 2 %, a lamp changed or a wall did, so a paused clock pays nothing. `EnclosurePass` adds the result to the G-buffer's emissive (`enclosure+glow`), so the light pass has no code for it. Limits: a probe every 0.75 m, one tone a piece, hills do not shade the sun it uses.
- **Rooms reflect through `RoomProbes`** (`Enclosures.rooms`, off by default; flag `reflect.rooms`, console `reflections rooms on|off`). `RoomPlan` puts an eye in each room of an `Enclosure` from its voxels, a slice a frame. `RoomCapturePass` draws six faces from it, one a frame, through a GPU scene view of its own (`SCENE_VIEW_ROOM`: resting rows only, no skins, no movers), and keeps **surfaces, not light**: colour, normal, distance, emission. `RoomLightPass` lights them from the bounced light, one picture a frame, whenever that was solved again, and blurs five roughness levels into one atlas (32 pictures of 128 x 128). Alpha is the share of open sky, so the hour's sky never relights a picture. Each enclosure probe names its picture, so a wall parts two rooms. Edits redraw by themselves; for anything else in a room that changed its look call `Enclosures.redraw(at)` or `Enclosure.redraw()`. A still house costs only the lookup in `pbr/enclosure.frag` (`glow_mirror`), full to roughness 0.55 and gone at 0.8.
- **What is on screen reflects through `ScreenReflections`** (`DeferredRenderer.screenReflections`, off by default; flag `reflect.screen`, console `reflections screen on|off`), over the room pictures and only while an `Enclosure` is in view. `deferred.ssr` marches at half size through this frame's depth and reads **last frame's** lit frame, kept by `deferred.ssr.light` before the tone map with its halvings. The trace must not name `ssr.light` in the graph, a later pass writes it. The step is dithered only while TAA blends it.
- **Cascade lookups step off the surface along its normal** (`shadow_gather`), a few texels of the cascade, plus 3 cm of depth. Never widen the depth part to cure speckle: past a roof's thickness the sun comes through it.
- **Bloom** (`DeferredRenderer.bloom`, `deferred.bloom`): halvings down and up in compute, mixed in by the tone map. A chain that samples what it just wrote takes one encoder a step: `transitionTexture` inside an open one is refused, and only a debug build says so.
- **Exposure meters the room** (`Exposure.room`, 0 by default; `exposure room <x>`): with auto exposure on and the eye inside an `Enclosure`, the EV opens by that share of the stops the room is darker than the ground outside. `Enclosures.metered` then replaces `response`.
- **A material's finish** (`visu/finish.glsl`, `Material.finish`) is how it answers light beyond roughness and metal: `.vmat` `specular` (0..1) releases the dielectric highlight cap for leather, satin and lacquer, `sheen` (0..1) adds the soft rim of cloth from the key light and ambient, never per lamp. Both live in the alpha of the G-buffer's material target, so a surface has one or the other (sheen wins); 1 is plain and what every writer that knows nothing of it leaves there. `detail` is a small tiling close-up map (rg normal, b cavity around 0.5) with `detailScale` (its tiles in one tile of the others) and `detailStrength`; it costs one sample where a material has it. GPU scene only. The material row is 128 bytes: every program that includes `visu/material_table.glsl` is rebaked when it changes.
- **What occlusion dims** is `DeferredRenderer.occludeDirect` (`light.occludedirect`, console `occlusion [all|ambient]`). Off, the default, AO maps and SSAO dim the ambient light only; on, direct light too.
- **How SSAO is found** is `DeferredRenderer.ssaoMethod` (`ssao.method`, console `ssao method hemisphere|horizon`). `hemisphere` is the sample kernel behind a box blur. `horizon`, the default (`ssao_horizon.frag`, GTAO), looks for the highest thing either side of a point in one to three slices, lifts creases of pale surfaces, blurs with a 4 x 4 period that stops at depth edges (`ssao_blur+edge`), and gives ambient reflections their own share from the view and the gloss (`u_shade.y`).
- **Glass reflects through `Glazing`** (`DeferredRenderer.glazing`). A pane is a material with an `opacity` under 1, drawn by `TransparentPass` with `model_pull+pane` (`visu/pane.glsl`): the prefiltered sky probe times the enclosure's specular share times the Fresnel of both faces, the sun and the moon through their cascades, a film of dirt lit by the diffuse share, and a slight wave by the surface seed. The output is premultiplied; alpha is what the scene behind loses. Blending classes draw far to near by flipping their depth bin (`GpuScene.blending`), so two panes in one bin keep list order. A `roughnessFactor` over `PANE_CLEAR` (0.2) reads the opaque scene from `BehindGlassPass` (half size, mips), made only while the bank holds such a material and never holding another pane. In that pass the scene draw binds storage slots 0 to 5 and 8 for itself: bind anything else at 6 or 7, or it is overwritten without an error. It reflects no room, lamp or neighbouring wall. Checked by `checkGlass`.
- **`visu::nav` is where a body can stand in a building** (`src/nav/`). `WalkGrid` is fed boxes under a key in the building's frame (`put(key, boxes, floor:)`, `drop`, `commit`) and keeps, per 0.2 m cell, up to four heights a `WalkBody` fits at: a stair is tops one step apart, a doorway what the walls leave open; no link is authored. `commit` works only the touched cells out again. `support` is the floor under a point, `ceiling` what is over it, `hit` the piece a ray meets, `WalkSearch.route` the way as corners, round passing blocks. It knows no terrain but the function `stand` gives it, no props and no houses. Never run a search per frame: `version` says when a way may be gone.
- **`StaticModel.shown` off keeps a model's shadow** and takes it out of the camera and the mirror: a cutaway. `SkinnedModel.shown` is the same for a skin, such as the body of a character the camera looks out of. `Enclosure.shade` lightens a building that is cut open, `RtsCamera.rise` lifts the camera to an upper floor.
- **Pixel checks without a game** live in `tests/gpu/checks/` and run through `gpucheck`; `cabinet.eco` is the one that drives bank, models, lights and picks together. Build meshes before `beginRender`: an upload inside an open encoder is refused.
- **The mesh arena waits out the frames in flight.** `MeshArena.remove` retires its ranges with the frame; `add` reclaims a range only once `FRAMES_IN_FLIGHT` frames have passed, so a frame on the GPU never reads a range another model was written into.
- **Transfers batch.** On Metal, buffer writes and copies inside a frame share one pending blit encoder, closed before the next render or compute encoder, the backbuffer or the end of the frame.
- **The warm list is the bake.** `tools/shaders.php` appends `pbrPrograms()` / `pbrKernels()` to the pbr tree; `DeferredGpu` warms from them, and `BakedShaders` logs any link after the warm, which is a hitch to fix.
- `CameraData.pointerRay(pointer)` is the one pointer ray (0..1 from the top-left, y flipped here). `DebugLines.append` replays a cached line set into the frame's lines.

## Invariants

- `Device` is a class. The app constructs one; GPU objects, `ShaderCollection`, `Pool`, and `RenderContext` store the handle. Bind / draw / destroy take no `Device&`. Do not put `Device` on `Services`.
- `ma::Engine` is the same kind of handle: the app constructs it. Do not put it on `Services`. `MusicPlayer` stores the engine and asserts `hasMain()` (Quickstart already `registerMain`s). Tests use `EngineConfig($noDevice: true)` and never open a speaker.
- `Services` is the process-lifetime type-keyed locator (`create` / `set` / `once` / `get<T>`). Payloads are classes. Duplicate `create`/`set` or a missing `get` is an `assert`. `create<T>(...)` constructs T (`T()` / `T($a)` / `T($a, $b)`), stores it, and returns the handle. `once` is fill-if-absent so the app can occupy a slot before `defaults()`. Definitions live in Echo functions, not `.ctn` files.
- Boot dump goes through `info()` (no-op until a logger is installed). `bootstrap` / `Device.initialize` call `announceVersion()` once (`visu {$VERSION}`). `Device.initialize` then logs `graphics: {$adapter->line()}`; `Window.initialize` logs title, size, and framebuffer. Windowed examples that skip bootstrap call `ensureLogger()` first. Do not install a logger in `os::init()`: the glfw group would reprint the banner. `Device.adapterInfo()` is filled at initialize; headless construct names the compiled arm only.
- ECS components are structs in `View<T>` (packed dense array + sparse index). `get` returns `T&`. A borrow into a view is invalidated if that view grows. Do not `attach` while holding one.
- `Frame.set<T>` is one producer per type per frame; a duplicate set or a missing `get<T>` is an `assert` (wiring bug). Payloads are `*Data` classes.
- `Dispatcher` is type-keyed and many-events: N handlers per type, missing listeners are a no-op. Lower `priority` runs first. Payloads are fact structs; handlers return `Flow`.
- `Pool` owns GPU objects across frames, keyed by name. Graph identity is the name. Stores `Device`. Long-lived helpers live on their owner, built once: the deferred passes take the shared quad, sky cube and water mesh and their `GpuPass`es from `DeferredGpu` (`quadPass(program, raster)`, `cubePass`), never a `pool->cache` closure in a frame. Targets are matched by a `TargetKey` struct, not a fingerprint string. `getTexture` never allocates. `GpuPass` is a struct, not a `GpuObject`: don't `cache` it. `UniformBuffer` is not a `GpuObject` either.
- `GpuPass` is a helper struct: program + `VertexLayout` + `Raster` + topology (`bind` / `draw<T>`), optional `slot`. Distinct from the render-graph `Pipeline`. `Mesh` is vertex / instance buffers (stride is bytes); layout lives on `GpuPass`. `QuadRenderer` holds a `ShaderRef` (`setShader` or the shader constructor). Compile with `$ref->load()`: the renderer has no `load` / `draw`. `$quad->pass($ctx->pipeline, $target, $params)` from `$opt->render` mints `QuadPass<T>` and adds it. The pass draws through `GpuPass` (mesh from `$pool->cache<Mesh>('quad', ...)`). Typed payloads go through `RenderEncoder.upload<T>($params, slot:)` or a per-frame `UniformBuffer` (`push` / `bind`). Slot is the draw identity. Draw has no uniform strings. Slot 0 is the per-draw payload; slot 1+ are shared (camera, lights). `Pass` is graph-only (`setup` / `execute(RenderContext)`); add it to a per-frame `Pipeline`, not to `App`.
- `Window.destroy` calls `Device.loseSurface()` (surface / swapchain) **before** `glfwDestroyWindow`. Always `Device.waitIdle()` before destroying pool / shaders / the window, then `Device.shutdown()` before `visu::os::terminate()`. Do not `beginFrame` after `shouldClose`. `surfaceLost` is a clean stop, not a die. Headless `Device()` must not call into vk; `shutdown` no-ops until an instance exists. `endFrame` drops the imported backbuffer `Texture` so it cannot keep `Device` alive: dump offscreen attachments (`Texture.dump`), not the backbuffer.
- `QuadPass<T>` is a graph node (`ShaderRef + target + snapshotted T`) and stores as `Pass`. Defaults are the fullscreen-quad shader (`pos3uv2`, `Raster.none()`, slot 0). It does not hold the renderer. Draw goes through `GpuPass`.
- No runtime backend switch. Same type name `Device` behind `#[if:]`. Both backends write `: DeviceProtocol` / `: RenderEncoderProtocol` so a missing method fails at the class: not a stored interface value. Metal default on Darwin; `--define VISU_BACKEND_VULKAN` forces MoltenVK. Shaders: author Vulkan GLSL (`quad.vert` / `quad.frag`); `php tools/shaders.php` writes `quad.vert.{shaderSuffix()}` (`spv` / `metal`). Metal entry points are `vs` / `fs`. `Window.swap` is `Device.endFrame()`.
- GLFW is an implementation detail of `visu::os`. Typical code never writes `glfw::`. Cursor methods stay on the GLFW class (not `WindowProtocol`). `InputHub` owns pointer state and calls arm helpers (`liveCursor` / `warpCursor`); iOS those are no-ops. Live `keyState` / `buttonState` stay on the GLFW class. `InputHub` is the pollable helper and the window's `WindowEventHandler`.
- `HostEvent` is the host-to-window fact on every OS. Callbacks `post`; `poll()` is willPoll, pump, flush, didPoll. GLFW's pump is `glfwPollEvents` (callbacks enqueue). iOS pumps a pre-window pending list then the window queue. `flush()` drains without will/did so pause/resume can run when the display link is about to stop. Size / framebuffer / moved apply on the window itself; everything else goes to `WindowEventHandler.handle`.
- `InputHub` records press/release edges per poll (`hasBeenPressed` / `hasBeenReleased`, cleared in `handleWillPoll`) and per displayed frame (`hasBeenPressedThisFrame` / `hasBeenReleasedThisFrame`, cleared in `endFrame`). The no-arg overloads are the primary pointer. `down` is event-tracked held state (press or repeat sets it; release clears it): not `glfwGetKey`. Pointer is its own record (`pointerDown` / `hasBeenPressed()`); `down(button:)` is physical mouse only. Fingers never synthesize a mouse-button fact. A pointer down+up that travels less than `clickSlop` `dispatch`es `ClickSignal`; a cancelled finger does not. `pointerDelta` is mouse or first-finger travel this poll; `mouseDelta` is cursor only. `InputHub.pinch()` is the two-finger span this poll. Dropped paths this poll are `files()` (one `HostEvent.file` per path) and one `DropSignal` each. `claim` / `release` return `result` (`InputError`); the mutex does not silence dispatch: pollers check `unclaimed()` / `holds`. `ContextMap` skips action `handle` when claimed (`track` still updates `down()`). Do not put `InputHub` on `Services` (window-scoped, like `Device`).
- `KeySignal` / `MouseButtonSignal` carry `input::KeyPhase` and `input::Key` / `input::MouseButton`, not GLFW ints. Desktop `Window.keyState` / `buttonState` return `KeyPhase`. GLFW codes are a named map in `src/os/glfw/key.eco` (`$key->glfw()` / `Key::from(glfw:)`); typical code never writes that.
- `visu::app::run(Application)` is the Host-backed process edge: OS init, host initialize, `registerMain`, `prepare`, pulse until stop, tear down. `visu::os::run($start, $tick, $stop)` is the OS pump underneath. Desktop: start, tick until `requestStop`, stop. iOS: `UIApplicationMain` + a display link (`start` after the key window exists). `GameLoop.start` remains for tests.
- `ActionMap.bind($action, Binding)` maps a key, mouse button, or virtual click to a named action (`bind('jump', .key(.space))`). A plain `.key` is deaf while Control, Alt or Super is held; `.anyMods(key)` answers under any, and an exact `.chord` still wins. `InputHub.capture(true)` hides the cursor and pins the pointer to the window's centre while `mouseDelta` keeps running; the UI then hovers nothing. A matching `handle` returns `Flow::stop`. `ContextMap` swaps whole maps (`activate` / `switch` / `switch(next:)` applied in `reset`). No `@Key::SPACE` string DSL.
- `Ui` is a class the app constructs (Quickstart owns one); not a `Services` payload. Widget calls append a packed `Node` table: a borrow into that array is invalid after append. `endFrame` lays out then emits SDF/glyph layers; `UiPass` syncs font atlases then flushes. Clicks use last-frame rects keyed by id. Hovering claims `InputHub` as `'flyui'`.
- Tests that need a real window / GPU context use `#[group: "glfw"]` and hidden windows. Headless `echoc test` skips them unless that group is filtered in. Metal / MoltenVK shader compile is XPC and does not survive `echoc test`'s fork: pixel checks live in `examples/gpucheck` (in-process). On Darwin the matching `test` blocks are `#[if: os != darwin]`. Metal also skips shader-module / collection load tests under the fork.
- **Dump a pipeline image to inspect it.** After `endFrame` / `Window.swap()` (`!inFrame`), `$tex->dump('var/scene.png')` or `$target->dump($path)` (color 0) readbacks, swizzles to rgba8 (`Pixels`, top-left), and writes a PNG. `$tex->capture()` stops at CPU pixels; `$tex->snapshot()` makes an owned rgba8 `Texture` (caller `destroy()`s); `$device->copyTexture($src, $dst)` is same-size same-format. All stall (`waitIdle`). Do **not** dump the window backbuffer: `endFrame` drops it, and Metal `framebufferOnly` cannot blit/sample the drawable. Dump the offscreen color the pass wrote (Quickstart: `quickstartTarget` / `quickstartColor`; pool name `'....attachment.color_...'`). In-graph copies stay `$blit->pass($pipeline, $dst, $srcColor)`. Depth / float formats are `DumpError::unsupported`. Parent `mkdir` is one level (`var/scene.png` is fine; `var/dump/x.png` needs `var/dump` already there).
- A `Texture` is 2D, a cube, or a 2D array (`TextureKind`). A cube is six square slices, `+X -X +Y -Y +Z -Z`: `upload(face:)` writes one, `ColorTarget(tex, face:, mip:)` renders into one, `capture(face:, mip:)` / `dump(path, face:)` read one back, and sampling takes a direction so wrap modes never apply. An `array2D` is `TextureDesc.arrayLength` slices; `upload(face:)` writes one and GLSL samples `sampler2DArray` with `vec3(uv, layer)`. `generateMipmaps` fills every slice and leaves the texture `shaderRead`; it is legal inside a frame and records into that frame's command buffer.
- **Bake passes own their transitions.** A pass that renders into faces or mips of an imported texture (`EnvironmentPass`, `IblPass`) declares `writes` on it, never `reads`, calls `device->beginRender` itself once per face, and ends with `transitionTexture(.shaderRead)` (or `generateMipmaps`, which lands there). Readers then see a no-op transition.
- **Nothing may be destroyed while a recorded frame still references it.** `destroyTexture` frees immediately on Vulkan; Metal survives on ARC. Hold the resource until `Device.frameIndex()` has advanced past `FRAMES_IN_FLIGHT` (see `DeferredRenderer.releaseEquirect`).
- **Sample with `textureLod` inside a cube bake.** Screen-space derivatives across a cube face are meaningless: at the equirect seam they explode: and MoltenVK returns garbage rather than clamping. The bakes state the level explicitly.
- **Do not `generateMipmaps` a cube or 2D array on MoltenVK.** Linear `vkCmdBlitImage` encodes a null Metal texture (`MVKCmdBlitImage::encode` segfault). `DeviceLimits.layeredMipgen` is false there: sky probe cube and terrain layer arrays are one mip. Empty array mips sampled as black lines on slope-band edges. 2D (non-array) mipgen stays.
- **Prefer `rgba16f` over `rgba32f` for anything sampled with a filter.** 32-bit float textures are not linearly filterable on every driver and read black there; `Texture(device, name, const HdrPixels&)` uploads half floats for that reason.
- A `RenderEncoder` binds up to `TEXTURE_SLOTS` textures at once; the slot is the shader's `set = 1, binding = N`. Rebinding the same texture and sampler at a slot is free.
- `str::from` overloads live in `from.eco` files because a namespace is a property of the file.
- **A call inside a string hole is plain text**, not a value: `"{f($x)}"` emits the source. Bind it to a local first. This silently broke the sampler cache key once.
- Inline comments start lowercase and skip the trailing period.
- Generic `const T& $params` then `&$params` is the wrong address: copy `T $local = $params` before taking the address (`upload` / `UniformBuffer.push`).
- `function` is an Echo keyword; `ShaderModuleHandle` field is `$fn`.
- Initializer `guard ... else { }` must not use a trailing `};` on the Metal path.
- **Profiling is a process singleton.** `visu::profile::profiler()` is fill-if-absent like `flags()`; Host attaches the device (`draws`, `gpuProfiler`) and GameLoop owns the frame (`beginFrame` / `endFrame`), a `begin` outside a frame opens one lazily. Scopes are interned by path and reused across frames. `Pipeline.execute` wraps every pass in a CPU scope plus a debug label and `close(mark)` asserts when a pass left a scope open, so a pass with sub-scopes must `end()` on every early return. Names are literals so siblings fold.
- **GPU time is per encoder.** `Device.gpuProfiler` (`GpuProfiler`) is the mailbox: each encoder is tagged with `profiler().currentNode()` at open and the backend `publish`es a `GpuPublish` (per-encoder `GpuSpan`s plus `busyNs`) once the slot's work completed. Spans arrive `FRAMES_IN_FLIGHT` frames late; `Profiler.mergeGpu` drains via `take()`. Metal samples the four stage boundaries and reports how much this encoder extends the busy union of earlier ones (those stages overlap neighbours on Apple GPUs); Vulkan writes TOP / BOTTOM_OF_PIPE timestamps around each rendering. A scope that never opened an encoder has no GPU time (dash), never zero. HUD `GPU:` / the `render` row is `busyNs`, the **union of those stage intervals**, not first-tick to last-tick occupancy and not `GPUStartTime`/`GPUEndTime` (both include drawable wait and sawtooth against vsync). Host records the offscreen scene, then `Device.backbuffer()` commits that command buffer and acquires the drawable; blit/overlay run on a second submit that waits on the swapchain. Scene busy does not include present idle. Metal `$nsPerTick` stays 1.0 on Apple silicon (both clocks are nanoseconds); do not recalibrate against a vsync-idle window. Tessellation-factor compute is a pre-render command buffer; its kernel time is published on the `tessellateWith` scope only when it is at least 1 ms and is added to scene busy. dcapture `"gpuLog": true` writes `gpu.jsonl` (one JSON line of GPU ms per completed frame). `profile gpu detailed` is Metal-only (encoder sample barriers).
- Shaders: author Vulkan GLSL; `php tools/shaders.php` writes `.{vert,frag,geo,tessc,tesse,comp}.{shaderSuffix()}`. Metal entries are `vs` / `fs` / `cs`. Storage buffers are `set = 2`, `binding < STORAGE_SLOTS`; Metal shifts them to `[[buffer(METAL_STORAGE_BASE + B)]]` (6 + B) in every stage and uniforms to `2+N`. General compute is `beginCompute` / `ComputeEncoder` on the scene command buffer (ordered by pass add order; buffers are not frame-graph resources); the workgroup comes from the kernel's SPIR-V `local_size`. `RenderEncoder.tessellateWith(ComputeProgram, patchCount)` records a Metal compute kernel into that pre-render buffer; Vulkan is a no-op (the tessellation control shader owns the factors). `GpuPass.spacing` is the Metal partition mode and must agree with the `tesse` qualifier.
- **Skinning is vertex-shader skinning off one frame palette.** Uniform slot 2 in the model and shadow programs is the joint palette (`SKIN_PALETTE_SLOT`, 3 rows per joint, `SKIN_PALETTE_ROWS` = 3072, the same count as `include/visu/skin.glsl`). `ModelSystem.fill` packs every posed `SkinnedModel` within cull distance into one CPU array (capacity reserved at construct); the first pass that draws a skin copies it into the ring once per frame. `SkinSystem` poses in render at `time - (1 - compensation) * dt` so the pose trails the interpolated `Transform`. `SkinPose` arrays and clip bindings are made when the component arrives (`register` walk plus `onAttach`), never in the displayed frame. Vertex byte formats are `VertexFormat::uint8x4` / `unorm8x4` on `VertexAttr`. The scale path past 1024 joints a frame is storage-buffer palettes, not a bigger uniform.
- **`VISU_RELEASE` strips measuring bodies, not call sites.** The define appears in `src/profile/profiler.eco`, `src/graphics/metal/timestamps.eco`, `src/graphics/vulkan/timestamps.eco` and the tests that need the profiler; nowhere else. A gated function keeps its signature and does nothing.

## Layout

`src/math`, `src/geo` (plus `primitive/`), `src/os` (plus `glfw/` or `ios/` via `#[if:]`, `protocol/`), `src/app`, `src/runtime`, `src/audio` (`visu::audio`), `src/asset` (`visu::asset`), `src/quickstart`, `src/ecs`, `src/components` (`visu::components`), `src/system` (framework ECS systems, namespace `visu::system`), `src/console` (`visu::console`), `src/dcapture` (`visu::dcapture`), `src/instrument` (`visu::instrument`), `src/profile` (`visu::profile`), `src/nav` (`visu::nav`, walking in buildings), `src/signal`, `src/ui`, `src/vg`, `src/graphics` (plus `device/`, `device/protocol/`, `vulkan/` or `metal/` via `#[if:]`, `pipeline/`, `pipeline/pass/`, `shader/`, `renderer/`, `camera/`, `dca/`, `deferred/`, `image/`). Tests mirror that under `tests/` (`tests/gpu/checks/` is shared with `examples/gpucheck`). Examples are one nested module (`examples/module.eco`); each program lives in `examples/<name>/` so it can own shaders and other files. Library GLSL lives under `resources/shaders/` (`blit/`, `vg/`, `ui/`, `pbr/`, plus `include/visu`); `php tools/shaders.php --bake` walks the `BAKES` table and writes one `.eco` per tree next to the Echo that loads it, each exposing `<prefix>Bytes($program, ShaderKind) : string?`. `BakedShaders` links those on first use. `tools/shaders.php` also compiles example/test trees to the `.spv` / `.metal` files `scan` loads. Outside the two backend folders the backend condition appears in exactly four places: `module.eco`, `src/os/surface.eco`, `tests/graphics/gpucontext.eco` (suffix helper) and `device/format.eco` (`shaderSuffix`).
