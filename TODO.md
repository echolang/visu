# TODO

Gap list vs PHP VISU (`~/Developer/phpgl/visu`). Echo will not copy every PHP type 1:1 — reshape for structs vs classes, `Device` as a class handle, `result`, type-keyed `Frame`. This is what is still missing as *systems*, not a file dump.

Skip: empty PHP stubs (`Terrain/`, the unused AABB-tree system), PHPStan. PHP's `LPMaterial` is
not copied: it bakes colour into the vertex buffer, while visu models carry textured `Material`s. Metal is the Darwin default (`#[if: os == darwin && !VISU_BACKEND_VULKAN]`); `--define VISU_BACKEND_VULKAN` forces MoltenVK. Blend / write-mask wait on libmetal blend plumbing. Cubemaps, per-face render, `generateMipmaps` and multi-slot texture binding are in on both arms (libmetal gained `replace(slice:)`, `getBytes(slice:)`, `ColorAttachment.level/slice`, `BlitCommandEncoder.generateMipmaps` — sibling repo, uncommitted). Pixel readback exists (`Device.readbackTexture`); PNG dump exists (`Texture.dump` / `RenderTarget.dump`), float formats clamp to 0..1. Screenshot-vs-baseline comparator still does not.

## Already here

Math (`Vec2` / `Vec3` / `Vec4`, `Mat4`, `Quat`, `clipZeroOne`). Window, hints, keys, mouse, cursor, event adapter. `Input` (pollable edges, typed `dispatch`, click, claim mutex), `ActionMap` / `ContextMap`. `Device` + `RenderEncoder` (Vulkan / Metal, compile-time `#[if:]`), `Buffer` / `Texture` / `Sampler` / `ShaderModule` / `ShaderProgram`, viewport, render target. Render graph: `Pipeline`, `Frame`, `Pool`, `RenderContext`, `Pass` — Clear, Callback, Backbuffer. Shaders: offline SPIR-V / MSL (`tools/shaders.php`), loader / collection (scanned permutations) and the visu GLSL *includes* (PBR, gbuffer layout, cubemap vert, fullscreen quad). Vertex data: `Buffer`, `Mesh`, `VertexLayout`, `GpuPass`. App bootstrap: type-keyed `Services`, `Paths`, `Logger`, `bootstrap()` / `defaults()`; definitions are Echo functions (`examples/cli`). Signals: type-keyed `Dispatcher`, `Queue<T>`, input / console / entity-selected payloads. Runtime: `GameLoop` (fixed timestep, `advance` for tests), `GameLoopDelegate`, `EventLoop` / `Timer` (`registerMain` / `unregisterMain` / `currentLoop` / `defer` — Echo has no `main`), command-side `DebugConsole`. Quickstart harness: window + loop + pipeline behind closures (`examples/quickstart`). Scene director (`visu::scene::Scene` / `Director` / `SwitchSignal`, `examples/fullapp`). FlyUI (`visu::ui`, packed nodes + SDF batch). Transforms & geo: `Transform` / `Pose`, `AABB` / `AABB2D`, `Plane`, `Frustum`, `Ray`, `PrimitiveBuilder`. Cameras (`Camera` / `CameraData` / `visu::system::CameraSystem`), draw-call assembly (`DrawCallAssembler<P>`), deferred PBR (`DeferredRenderer` and its passes, `examples/pbr`), image decode (`Pixels::load` / `HdrPixels::load`), cube textures and mipmaps on both arms. Pixel checks: `Device.readbackTexture` + `examples/gpucheck` (20 checks). Audio: `visu::audio::MusicPlayer` on `ma::Engine` (`examples/audio`).

## Missing

- [x] **Input**

  `InputHub` is the window's `WindowEventHandler`: records poll vs frame edges (`hasBeenPressed` / `hasBeenPressedThisFrame`), `dispatch`es the fact structs, and turns a pointer down+up that did not travel far into `ClickSignal`. `claim` / `release` are the mutex string so FlyUI, the debug console, and the camera do not steal each other's mouse (`DebugConsole` claims on toggle). `ActionMap` binds `Binding` (key / button / click) to named actions; `ContextMap` swaps whole maps (`switch` / `switch(next:)`). Quickstart `App` owns both, `reset`s the map then `poll`s, `endFrame`s after swap. Skipped PHP-only: `importArrayMap` string DSL, axis bindings, `isKeyRepeated` via `glfwGetKey`.

- [x] **Cameras**

  `Camera` is a struct component holding projection only: mode (perspective, orthographic screen / world / static-world), near/far, fov, `legacyFov` (PHP handed 45 to a radians-taking perspective, so its default view is ~58.3 degrees — keep it for parity, set false for real degrees), staticWorldHeight, zoom, y-flip. The pose is the entity's `Transform`, so `storePrevious()` / `mix(alpha)` give the render interpolation for free. `projection()` always wraps `clipZeroOne` because `perspective` / `ortho` build GL's -1..1 range while both backends run 0..1. `CameraData` is the `Frame` fact: matrices, both inverses, `Frustum(zeroOne:)`, position, resolution, content scale, `viewport` + `hasViewport` (a nullable struct still miscompiles), `ray()`, and `uniforms()` for slot 1.

  `Camera::spawn` creates the entity (`Camera` + `Transform`) and does not activate it. `ActiveCamera::activate` detaches any other marker and attaches this one (`$tick` is the game-loop tick it became active). `CameraSystem` publishes `firstWith<ActiveCamera>()`. Controllers are extra components in `visu::components`: `FlyingCamera` is WASD plus hold-pointer to look, `OrbitCamera` sits on a sphere around a target. `FlyingCameraSystem` / `OrbitCameraSystem` join on the marker, poll `InputHub`, and do not take a `CameraSystem` handle. An entity with only `Camera` + `Transform` is static or scripted. `CameraSystem.update` snapshots every camera; `render` reads the target from the `SceneTargetData` fact, falling back to the backbuffer.

- [x] **Transforms & geo**

  `Transform` is a struct component: position + quat + scale, parent `Entity` (`none()` if unparented), a `Pose?` previous-frame snapshot for mix/slerp. No dirty matrix — `local()` rebuilds `translate * Mat4(quat) * scale`. `worldPosition` is the world matrix translation (parent rotation/scale apply). Spatial queries: `AABB` / `AABB2D`, `Plane`, `Frustum` (`Frustum($viewProjection)` is Gribb/Hartmann), `Ray`. Leftover PHP `Geo\Math`: `sgn` / `mix(float32)` on `visu::math`; `projectOnPlane` / `rotationBetween` / `facing` in `visu::geo`. Mesh primitives: `PrimitiveLayout` + `Attrib` (not the GPU `VertexLayout`) and `PrimitiveBuilder` writing cube / sphere / cone / cylinder / plane into `array<float32>`.

- [ ] **ECS**

  Integer entities. Component types must be registered before attach. Iterate with `view` / `viewWith`, plus singletons and attach/detach listeners. Systems implement `register` / `unregister` / `update` / `render(Entities, RenderContext)`. Framework components that ride along: directional light, dynamic text label, animation, gizmo, low-poly static/dynamic models.

  Static and dynamic model components landed with the model system above. Dev tools live here too. `DevEntityPicker` renders entity IDs into a pick buffer and turns a click into `EntitySelectedSignal` — slow, editor-only, no raycast required. `GizmoEditorSystem` draws translate axes on the selected entity and moves it.

- [x] **Signals**

  Type-keyed `Dispatcher` (`register<T>` / `dispatch<T>`, no string keys). Handlers return `Flow` (`proceed` / `stop`) instead of a `Signal` base class. `Queue<T>` is the deferred drain cameras use for cursor/scroll (`limit:` drops new signals once full). Payloads are fact structs: input (`KeySignal`, `CharSignal`, `MouseButtonSignal`, `ClickSignal`, `CursorSignal`, `ScrollSignal`, `DropSignal`), `ConsoleCommandSignal`, `EntitySelectedSignal`. Skipped PHP-only pieces: `.ctn` auto-discovery, `AnySignal`, `BootstrapSignal` (ClanCats container), `ExceptionSignal` (no exceptions). `Input` is the window → dispatcher wiring.

- [x] **Game loop & runtime**

  `GameLoop` is a fixed timestep: 0..n `update()` ticks then one `render(compensation)`, with a spiral-of-death cap (leftover lag clamped to one timestep) and frame-time samples. The app is the `GameLoopDelegate`. Time is `std::time::instant` (not a `Clock` port). Tests drive lag with `advance(nowNs)`. `start()` snaps the clock so construct-to-start is not a burst. Beside the loop: `EventLoop` + `Timer` for deferred callbacks (audio fade uses this). `registerMain` / `unregisterMain` / `currentLoop` / `hasMain` / `defer` are free functions — Echo reserves `main`. Quickstart `App` owns and ticks its EventLoop. `DebugConsole` types a line, history, Ctrl+C toggle, dispatches `ConsoleCommandSignal`, claims `Input` on enable. Overlay (`attachPass`, quad + bitmap debug text) waits on **Bitmap fonts**.

- [x] **Vertex arrays / mesh / effects / passes**

  `Buffer` + `Mesh` (layout on `GpuPass`). `.quad($device)` / `.cube($device)`. `Raster` + `GpuPass` is the bind/upload/draw helper. `QuadRenderer` holds a `ShaderRef` (`setShader` / shader constructor) and `pass($pipeline, $target, $params)` mints `QuadPass<T>`. The pass draws through `GpuPass` (mesh from the pool). `Pass` is graph-only (`setup` / `execute(RenderContext)`). Quickstart: `$ref->load()` in `ready`, `$renderer->pass(…)` from `$opt->render`. Bound systems add passes from `render` on the same `RenderContext`. Typed payloads go through `RenderEncoder.upload<T>` at a slot, or a per-frame `UniformBuffer.push` / `bind`.

- [x] **Images, cubemaps, environment**

  `Pixels::load` decodes PNG and `HdrPixels::load` decodes radiance (both stb, `src/graphics/image/image.c`); `Texture($device, $name, $pixels)` uploads either, HDR as `rgba16f` because 32-bit float is not filterable everywhere. A cubemap is a `Texture` with `TextureKind::cube` rather than its own class — six slices, `upload(face:)`, `ColorTarget(tex, face:, mip:)`, `capture(face:, mip:)`. A 2D array is `TextureKind::array2D` with `TextureDesc.arrayLength` slices; `upload(face:)` writes one. `captureViews` / `captureProjection` live in `src/graphics/deferred/capture.eco`; the projection mirrors Y because a cube face is laid out top-down while NDC +Y is up. `EnvironmentPass` bakes an equirect HDRI into a cube on the first frame, `SkyboxPass` draws it with the GBuffer depth. The pool needs no cubemap resource: the renderer owns the textures and `importTexture`s them each frame.

- [x] **Deferred / PBR pipeline**

  `DeferredRenderer` is the orchestrator and is *not* an ECS system: the app calls `render($ctx, $output, $fill)` and adds its geometry passes in `$fill`. `GBufferPass` packs four attachments instead of PHP's seven (position `rgba32f` with coverage in alpha, normal `rgba16f`, albedo `rgba8` with metallic in alpha, emissive `rgba16f` with roughness in alpha) plus `depth32f`, which keeps it inside `MAX_COLOR_TARGETS`. `LightPass` picks `lightpass`, `+env_cubemap` or `+ibl` by what is baked and discards uncovered pixels so the skybox shows through. `IblPass` bakes irradiance (32), prefiltered specular (256, 6 mips) and the BRDF LUT (128) once. `SsaoPass` + `SsaoBlurPass` measure occlusion against the world-position attachment rather than the depth buffer, so the comparison is in view-space units and needs no depth sampler. GLSL lives in `resources/shaders/pbr/` and is baked into `src/graphics/deferred/pbrshader.eco`. Still open: debug view blits for each attachment, per-attachment blend.

- [x] **Models** (the low-poly scene, both halves)

  `DrawCallAssembler<P>` culls, sorts and merges into instanced draws; it now also takes index
  ranges and a material key, and `execute($enc, $bind)` calls back on every material change so one
  pass can draw many surfaces. On top of it: a `model` asset kind (glTF 2.0 in, `VMDL` out,
  `src/asset/{gltf,vmodel,modelcook}.eco`), `Model` / `ModelBank` / `MaterialGpu`
  (`src/graphics/model/`), `StaticModel` / `DynamicModel` components, and
  `visu::system::ModelSystem`, which places statics in a `visu::geo::Octree` once and re-reads
  dynamics every frame. LOD is distance based (`lodIndex`), authored as `_L1_name` .. `_L5_name`
  nodes the way BetaBrain did it, with the switch distances, bias and cull distance on the folder
  `.vmat`. The `model` program (`resources/shaders/pbr/model.{vert,frag}`) samples albedo, normal,
  roughness, metallic, AO and alpha into the GBuffer, with a cut-out discard for foliage.
  `examples/models` is the whole path on one cooked model. Dropped from the C original and still
  missing: the transparent pass, and a program id in the sort key.

  The overlay is `DebugLines` (`src/graphics/debug/`): CPU line segments handed to the encoder
  through the frame's transient ring, drawn with the `debug_lines` program into the GBuffer's
  emissive channel so a line depth-tests against the geometry it describes and comes back out of
  the light pass as its own colour. `ModelSystem` owns one: `model bounds` draws each submitted
  instance's world box coloured by the LOD it drew at, `model octree` draws the cells the statics
  sit in. Both also read `model.bounds` / `model.octree` as flags, so a dcapture step can turn them
  on. `Octree.nodes` is what feeds it, and `octreeDepthFor` sizes the tree from the world box rather
  than a fixed depth.

  Still open: GPU-culled clutter (BetaBrain's `ClutterRenderer`: hash-random yaw and scale per
  instance, camera-following patch tiling, heightmap-conforming Y), impostor cross-fade, and wind.

- [ ] **Debug drawing**

  `Debug3DRenderer` behind a `D3D` façade: immediate lines, AABBs, frustums, crosses, rebuilt every frame. `DebugOverlayTextRenderer` is the bitmap overlay used by the console and Quickstart metrics. Gizmo geometry/shaders belong with the ECS gizmo system. `DebugConsole.attachPass` (the tilde overlay) waits on this.

- [ ] **Bitmap fonts & world text**

  `BitmapFontAtlas` plus character metrics (PHP ships cozette). `TextLabelRenderer` batches `DynamicTextLabelComponent` + `Transform` into world-space quads. Also the debug overlay the console and Quickstart metrics draw with.

- [ ] **Heightmaps**

  CPU `Heightmap`: sample a grid, ray-march a `Ray`. `GPUHeightmapRenderer` rasterizes scene geometry into a height texture from above (pixels-per-unit controls world coverage).

- [x] **FlyUI**

  Immediate-mode GUI as `visu::ui::Ui`: packed node table (not a widget class tree), Figma-style fit/fill/fixed layout, last-frame id hits, layered SDF/glyph batch (`UiPass`). Widgets: button, button group, checkbox, select, card, section, label, text, space. Theme + Inter / Inconsolata under `resources/font/`. Quickstart `$opt->ui`. PHP's NanoVG object-per-widget path is not copied.

- [ ] **Skinning at crowd scale**

  Palettes ride one 48 KiB uniform (1024 joints a frame). A crowd wants storage-buffer palettes (set 2 on Vulkan, `bindStorage` on the encoder) and, past a few hundred skins, compute skinning into a vertex buffer plus GPU animation sampling. Also: cubic spline clips play linear, only `JOINTS_0` / `WEIGHTS_0` are read, and skinned bounds are the bind pose grown by a quarter.

- [ ] **Transition animation**

  Tick-based tweens on `Transform` (position, orientation, scale) with easing, delay, repeat, reverse, sequences, and parallel containers. `AnimationComponent` plus `VISUTransitionAnimationSystem` (optional delegates for “this tween finished”).

- [x] **Audio**

  `visu::audio::MusicPlayer` + `Track` on `ma::Engine` (libminiaudio, required, not wrapped). Named playlist (`register` / `add` / `scan`), instant `play`, `switchTo` cross-fade in seconds converted to PCM frames via `sampleRate`, then `defer` unloads the old track. Asserts `hasMain`. Engine is constructed by the app, not a `Services` payload; tests use `noDevice`. Defaults vs PHP: stream, loop until switch, no spatialization. Extensions wav/flac/mp3 (no ogg/aac/m4a yet). `examples/audio` plays bundled sine → click.

- [x] **Quickstart**

  Prototyping harness: window + loop + pipeline behind closures (`ready` / `initializeScene` / `update` / `render` / `draw`). Not for large apps. No subclassing (`appClass` is gone). Scene goes to an offscreen `quickstartTarget` (depth+color), `$opt->draw` runs with that target bound, then a fullscreen blit to the backbuffer. Bound ECS systems add graph passes from `render`. `--define VISU_FINITE` caps demos at 120 frames; `maxFrames` is still there for tests. `renderResolution` pins the offscreen pixel size.

  FlyUI: `$opt->ui` builds the tree during graph setup; `UiPass` draws on the scene target after `$opt->draw`.

  Debug overlay: `visu::instrument::Overlay` draws FPS / tick / VRAM on the backbuffer (F1). Console overlay still waits on **Bitmap fonts** or a later VG console.

- [x] **Scenes**

  PHP VISU left this to the starter (`BaseScene` + `$currentScene` / `$nextScene` + `SwitchToSceneSignal`). Echo ships `visu::scene::{Scene, Director, SwitchSignal}`. Construct is cheap; `load` / `unload` take GPU and listeners. `switch` queues; `apply` after present, with `waitIdle` if the outgoing scene owns GPU objects. Director never auto-ticks systems. `examples/fullapp` is the class-based template (menu + play), not Quickstart.

- [x] **Instruments** (expandable tabs)

  `visu::instrument::Instruments` is the pull registry (`sample` / `fps` / `vram` / `gauge` / tabs). Built-in `LoopSource` + `DeviceSource` + Host `DrawSource`. Overlay: F1 visibility, F2 expand, `[` `]` cycle tabs. Engine tabs `rendering` and `graph`; games declare more via `Source` or `add(id:)`. Compact HUD is loop/memory only; `gauge()` lands on `app`. The graph tab is the `visu::profile` scope tree (see Profiling).

- [x] **Profiling** (scope tree, per-encoder GPU)

  `visu::profile::begin` / `end` build a per-frame scope tree; the pipeline scopes every pass, passes and systems open sub-scopes. Metal `MTLCounterSampleBuffer` (four stage samples per encoder, vertex plus fragment duration) and Vulkan query pools tag encoders with the innermost scope through `Device.gpuTimeline`; spans merge two frames late. HUD `GPU:` is the union of those stage intervals (not first-to-last occupancy, not `GPUStartTime`/`GPUEndTime`). Host commits the scene command buffer before acquiring the drawable. The graph tab draws the tree (`-` / `=` depth), `profile` prints it, dcapture `"profile": true` writes `profile.f<N>.json`. `--define VISU_RELEASE` compiles it all out.

- [ ] **Chrome trace export**

  Record N frames of the same scope tree with absolute CPU / GPU timestamps into a Perfetto / `chrome://tracing` JSON (`profile trace <frames>`). Needs `sampleTimestamps` clock correlation on Metal and `vkGetCalibratedTimestampsEXT` in libvulkan.

- [x] **Visual tests** (half: capture yes, PNG fixtures no)

  `Device.readback` copies a color attachment to CPU (top-left; `readRgba` flips to bottom-left). `Texture.dump` / `RenderTarget.dump` write a PNG (`Pixels` is rgba8, top-left). `Texture.snapshot` / `Device.copy` export to an owned texture. Shared check functions in `tests/gpu/checks/` run from `examples/gpucheck` (in-process; `echoc test` fork cannot compile shaders on this Mac). Still missing: `ImageComparator` vs committed PNG fixtures. Quickstart `renderResolution` belongs here so captures are identical across DPI.

- [x] **App bootstrap**

  `Services` is type-keyed (`create` / `set` / `once` / `get<T>`), definitions are Echo functions, `bootstrap()` runs the app then `defaults()`. `Paths` replaces `VISU_PATH_*`. `Logger` is an instance. `examples/cli` is the small framework CLI (libcommand, no ClanCats). Skipped: `.ctn` / container cache / `cache:clear`, Maker, `signals:dump`, `hdri_to_cubemap`, path-guard `FileSystem` (Echo has no `realpath` / `mkdir`).
