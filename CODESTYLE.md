# Code style

New `.eco` should be indistinguishable from the files already here; every rule below comes from this tree, not from generic Echo or from PHP VISU. When unsure, copy a reference file listed at the end.

Namespaces are `visu::math`, `visu::geo`, `visu::os`, `visu::os::input`, `visu::app`, `visu::asset`, `visu::runtime`, `visu::quickstart`, `visu::graphics`, `visu::ecs`, `visu::components`, `visu::animation`, `visu::system`, `visu::scene`, `visu::signal`, `visu::instrument`, `visu::profile`, `visu::ui`, `visu::audio`, `visu::console`. `visu::math` and `visu::animation` are modules of their own, in `math/` and `animation/`. File path is layout, not a nested namespace: pipeline, shader, renderer, device, camera, dca, deferred, image, and primitive files still live in the parent namespace (`visu::graphics`, `visu::geo`). `src/components/`, `src/system/`, `src/scene/`, `src/asset/`, `src/os/input/`, and `src/console/` are the exceptions — the folder is the namespace.

## Formatting

- **4-space indent, never tabs.** Trailing commas in multiline argument / parameter lists, none on a single line. Spaces around binary operators. Always space binary `&` and `-` (`$h & $mask`, `1 - 2`): `$h &$mask` is a reference, `1-2` is two literals.
- **Split brace placement (the signature VISU trait):** type, function, constructor, and destructor opening brace on its **own next line**; control structures (`if` / `else` / `for` / `foreach` / `while`) and `match` arms keep it on the **same line** (`if ($x > 0) {`).
- **Return types are space-colon-space:** `() : void`, `() : result<bool, PipelineError>`. Always write the return type, `: void` included.
- One blank line between methods and between types in a file, never two. A blank line above every `/**` except a file header at line 1. No blank line between a docblock and the declaration it documents.
- **File header:** `/**` file comment (break on a complete thought, not mid-sentence), blank line, `namespace`, blank line, `use`s if any, blank line, type. No license header. Math files skip the file comment and start at `namespace visu::math;`. `from.eco` files are `namespace str;` because a namespace is a property of the file.
- Group `use`s by origin (`visu::math` / `visu::graphics` / stdlib); brace-group several names from one namespace: `use visu::math::{Vec2, Vec3, Vec4, Mat4};`. Tests declare no `namespace`.
- **`'` strings** unless interpolating `{$...}`.
- **Integers stay explicit** — the width is almost always intentional: `int32 $count = 3;`, not `$count = 3;`. Same for `uint32` / `float32` / `float64` / `usize` when the width is the point.
- **Omit the type on a declaration when the assignment infers it**, except integers and leading-dot destinations (`return .ok(true);`, `ShaderError $e = .missing($name);`).

## Comments & docblocks

- **Single-line `//` comments start lowercase** and skip the trailing period — hard rule (`// walk the free list`). Terse, describe the following line(s).
- **File-level `/** ... */` on every non-math public type file:** what the type is, plus the Device-handle catch if there is one.
- Public methods get a short block when the name is not the whole story. Method, property, and enum-case docblocks are the wrapped `/**` / `*` / `*/` form; never a one-line `/** … */` because that reads as an inline comment. Break on a complete thought, not mid-sentence. Blank line above the `/**`; none between the block and the declaration. Do not imitate `Viewport` / `RenderTarget`'s PHP-port "Returns the ..." restatement for new code. Trivial getters (`width()`, `linked()`) can stay bare.
- Properties get a block when identity or lifetime is easy to get wrong (`$id`, `$owned`, `$dead`, `$compensation`).
- No `@param` / `@return` — Echo types are the contract.

## Types

- **Struct by default.** A class only for shared mutation, identity, an interface value, or a `Frame` payload (`T : class`). `Device` is a **class** — one GPU, many handles; GPU objects store it.
- **Public typed properties are the default** when the type owns no invariant (`TextureOptions`, `ClearPassOptions`, `WindowHints`, `RenderContext`). Accessors only to guard an invariant or keep a cache in step (`Window` GLFW handle). Prefer `public const T $x` over a getter that only reads (`Texture::$desc`, `TextureDesc::$width`, `TextureRef::$imported`). `RenderTarget` size is public fields.
- **Queries are `public const function`; mutators are not.** The invariant is then visible in the signature.
- **Always write visibility** — `public`, `internal`, or `private` on every type, function, method, and property. Bare means module, which is the wrong default for a library. `public` is the exported surface; `internal` is same-module helpers (`schedule`, `targetFingerprint`); `private` is members only the type uses. A type stored in `map<K, V>` / `array<T>` must be named and is often `public` even when it is not a call-site type (`StoredTarget`). Interface **requirements** are the exception — they cannot take `public` (`Pass`, `System`, `DeviceProtocol`, `ConsoleCommandHandler`). Console verbs are their own types in `visu::console` implementing `ConsoleCommandHandler`. Scene-scoped handlers go through `Systems.bindConsole`; process-scoped ones (`flag`, `dump`, `metrics`) register on Host. A system is never a handler.
- Echo has no class inheritance and this tree uses no `final`. `WindowEventAdapter` is the empty-handler stand-in (`onEvent` / `onWillPoll` / `onDidPoll`), not a base class.
- **Enums are unbacked domain names in camelCase** (`Filter::linearMipmapLinear`, `CursorMode::disabled`, `ShaderKind::tessControl`, `LoadOp::dontCare`). `input::Key` / `input::MouseButton` take an auto-numbered `int32` backing so `value()` is a dense id for internal maps; that number is not GLFW. GLFW ints are a named map in `src/os/glfw/key.eco` (`$key->glfw()` / `Key::from(glfw:)`). SCREAMING_SNAKE remains for bitflag constants (`MOD_SHIFT`).
- **Error types are enums** that print through `str::from` in a `from.eco` file, and only through it: `"{$e}"`, no `message()` beside it. Existing `message()` methods stay until their type is reworked. Cases carry the payload the caller needs (`case missingImport(string $name);`, `case pool(PoolError $inner);`).
- **Several construction paths → labelled constructors.** `ClearPassOptions(color: $c)`, `Viewport(left:, right:, ...)`, `rotate(radians:, axis:)`. A static factory is leftover for a parameterless name (`TextureOptions::depth()`, `WindowHints::defaults()`, `Quat::identity()`). `TextureOptions()` is the color preset.
- Always initialize class variables. Destructors on owned GPU objects `assert` that `destroy` ran (`'Texture dropped without destroy'`).

## Naming

PascalCase types; lowerCamelCase functions, methods, properties, params; `snake_case` test names. **One word per function or method** when a single word carries the meaning (`bind`, `link`, `attach`, `destroy`, `setup`, `execute`, `clear`, `swap`, `poll`, `lerp`, `cache`, `collect`); multi-word (`allocateEmpty`, `createTargetLike`, `setCurrentTick`) only when one word would be wrong. **Exception:** `DeviceProtocol` / `RenderEncoderProtocol` name the object (`attachSurface`, `copyTexture`, `allocTransient`, `setGpuPass`, `endRender`) because those types mix surface, frame, resources, and encoding.

No `VISU*` / `FUI*` type prefixes — the namespace is the prefix (`Device`, `Pass`, `Frame`). Error enums are `*Error`. Signal facts are `*Signal` (`KeySignal`, `MouseButtonSignal`, `ScrollSignal`). Frame blackboard facts are `*Data` classes (`CameraData`, `GBufferData`, `SceneTargetData`, `BackbufferData`). Keyboard and mouse tokens are `input::Key` / `input::MouseButton`; the pollable hub is `input::InputHub`. Leading-dot fills the token at typed destinations.

**Verb vocabulary — keep consistent:**

| Verb | Means |
|---|---|
| `create*` | allocate a managed GPU object or graph handle |
| `import*` | wrap an already-owned object (window backbuffer, existing texture) |
| `get*` | strict: `Frame.get` / `Services.get` / `Entities.get` assert; `Pool.getTarget` / `ShaderCollection.shader` return `result` |
| `find*` | expected absence (`Frame.find<T>() : T?`, `Services.find<T>() : T?`, `Entities.find<T>() : ptr<T>`) |
| `view` / `each` | iterate a component pool (`view<T>()`) or join (`each<A, B>(fn)`) |
| `set*` | publish or mutate (eager `Services.set`) |
| `create` | construct T, store it, return the handle (`Services.create<T>(...)`) |
| `once` | lazy singleton, no-op if the slot is taken (`Services.once`) |
| `has*` / `is*` | bool |
| `register` | name a shader / file list, an ECS component type, or a signal handler |
| `scan` | register every shader under a directory (`ShaderCollection.scan`) |
| `add` | add a graph `Pass` to a per-frame `Pipeline` |
| `dispatch` | fire a typed signal (`Dispatcher.dispatch<T>`) |
| `claim` / `release` | input-context mutex (`Input.claim`) |
| `hasBeenPressed` / `down` | poll press edge vs held (`InputHub`, `ActionMap`); `hasBeenPressedThisFrame` is the displayed-frame edge |
| `attach` | attach a shader stage, or a component to an entity |
| `bind` | bind a program / buffer / texture on a `RenderEncoder` (not PHP `use`) |
| `push` | copy a typed payload into this frame's ring (`UniformBuffer.push`) |
| `load` | compile a named shader (`ShaderRef.load()` / `ShaderCollection.load(name)`); `program()` is the assert hot path |
| `shader` | late lookup of a `ShaderRef` by name (`ShaderCollection.shader(name)`) |
| `draw` | `Mesh.draw` / `GpuPass.draw` |
| `upload` | write bytes or a typed payload (`Buffer.upload`, `Texture.upload`, `RenderEncoder.upload<T>`) |
| `readbackTexture` | waitIdle + copy one mip of one slice to CPU (`Device.readbackTexture`) |
| `generateMipmaps` | fill mips 1+ from mip 0, every slice; leaves the texture readable |
| `register` (assembler) | name a mesh range once so `submit` can reference it (`DrawCallAssembler.register`) |
| `submit` | add one instance for this frame (`DrawCallAssembler.submit`) |
| `build` | cull, sort and merge submissions into draw commands |
| `copyTexture` | waitIdle + same-size same-format texture → texture (`Device.copyTexture`) |
| `capture` | readback + swizzle to rgba8 `Pixels` (`Texture.capture`) |
| `dump` | capture a GPU image and write a PNG (`Texture.dump` / `RenderTarget.dump`); `face:` picks a cube slice |
| `snapshot` | new owned rgba8 texture copy (`Texture.snapshot`); caller `destroy()`s |
| `beginFrame` / `endFrame` | acquire / submit + present (`Device`; `Window.swap` is `endFrame`) |
| `beginRender` / `endRender` | open / close a `RenderEncoder` |
| `setGpuPass` | bind program + layout + raster on a `RenderEncoder` (not the graph `Pipeline`) |
| `pass` | mint a graph `Pass` and add it (`QuadRenderer.pass($pipeline, $target, $params)`) |
| `destroy` | tear down an owned GPU name; destructor calls it |
| `attachSurface` | bind a window surface after initialize (`Device.attachSurface`) |
| `resizeSurface` | pending drawable size; applied on the next beginFrame |
| `loseSurface` | drop surface / swapchain; device stays so later `destroy()` still works (`Device.loseSurface`) |
| `surfaceLost` | loseSurface ran or the surface died (`Device.surfaceLost`) |
| `allocTransient` | host-visible slice of this frame's ring (`Device.allocTransient` → `TransientSlice`) |
| `createSampler` | get-or-create a cached sampler (`Device.createSampler`) |
| `transitionTexture` | put a texture into a `ResourceState` outside a pass |
| `shutdown` | waitIdle + tear the device down; always before `visu::os::terminate()` |
| `apply` | push config (window hints) |
| `initialize` | create the OS / GPU resource after construct |

## Data structures over maps — non-negotiable

Never model fixed-shape data as `map<string, ...>` when a typed struct or class can express it (no maps with well-known string keys for "the clear color", "the viewport", "the backbuffer"). A visu data struct = public typed properties, `const` when the value is lifetime-fixed; derived values behind `const function` helpers rather than recomputing. Canonical: `TextureOptions`, `ClearPassOptions`, `BackbufferData`, `TargetRef`.

**Legitimate maps:** genuinely dynamic / unbounded key sets — resource names, shader names, `type_id` on `Frame`, `Services`, and `Entities` (views / singletons), PSO / sampler caches on `Device` (`Pool` targets/textures, `ShaderCollection` programs).

`Frame` payloads are classes. Graph handles are distinct types (`TargetRef` vs `TextureRef`) so a texture cannot be passed where a target is required.

## Transport / context objects

Data flows as context/transport objects passed down, not long arg lists or ad-hoc maps — bundle what a stage needs into one object.

- **`RenderContext`** is the object a draw holds: device, pipeline, frame, pool, and compensation (lag between ticks, 0 just after an update, approaching 1 before the next). Interpolate with `$ctx->lerp($prev, $curr)`. `beginRender(TargetRef)` opens a `RenderEncoder`.
- **`Frame`** (`$ctx->frame`) is the **by-type blackboard**: `set<T>($value)`, `get<T>()`, `has<T>()`, `find<T>()`. The class is the key. `set` / `get` **assert** on duplicate or missing — that is a wiring bug. `find` is for genuinely optional data.
- **`Services`** is the process-lifetime sibling: `create<T>(...)` (constructs T, stores it, returns the handle), `set<T>($value)` (eager, already-built), `once<T>($factory)` (lazy, fill-if-absent), `get<T>()`. Definitions are Echo functions, not `.ctn`. `Device` is the GPU, not a service.
- **`Dispatcher`** is the other type-keyed shape: N handlers, many events per type per tick. `register<T>($fn, $priority)` / `dispatch<T>($signal)`. Missing listeners are a no-op. Handlers return `Flow` (`proceed` / `stop`); payloads are `*Signal` fact structs (`public const` fields), not a `Signal` base class. Lower priority runs first.
- **`Pool`** is the runtime GPU-resource counterpart, keyed by string resource **name** (real `Texture` / `RenderTarget`, tick-based GC). Graph identity is the name. Stores `Device`. Long-lived helpers live on the pool: `$pool->cache<Mesh>('quad', function() : Mesh { return .quad($pool->device); })`. Cache is keyed by `(name, type_id)`. `GpuPass` is a struct, not a `GpuObject` — do not `cache` it. `UniformBuffer` is not a `GpuObject` either.
- **`GpuPass`** is a helper struct (program + `VertexLayout` + `Raster` + topology; `bind` / `draw<T>`, optional `slot`). **`Pipeline`** is the render graph. **`Mesh`** is buffers (stride is bytes; one vertex VBO, one instance VBO). **`QuadRenderer`** holds a `ShaderRef` and mints `QuadPass<T>` (`setShader` / `pass($pipeline, $target, $params)`). **`QuadPass<T>`** is the graph node that draws through `GpuPass` (mesh from the pool). Typed shader payloads go through `RenderEncoder.upload<T>` at a slot, or a per-frame `UniformBuffer.push` / `bind`. Slot is the identity.

Adding a pass that produces data for later stages: define a class and `set()` it — never a parallel map or extra ctor args on `RenderContext`. Prefer one context object over six scalars, and a typed class over a map.

## API-design idioms

- **`result<T, E>` vs `assert` vs `T?`.** Recoverable / user-facing failure returns `result` with an enum (`ShaderError`, `WindowError`, `PoolError`, `PipelineError`, `DeviceError`). Programmer / wiring / lifetime bugs `assert` (duplicate `Frame.set` / `Services.set`, unlinked program, circular `Services.get`). `T?` only when there is one obvious absence (`find`, optional depth attachment). Library code does not `die`; examples and tests may `die($e->message())` at the process edge. One exception: `bootstrap()` is the process edge by its own header, and a `--dcapture` script that does not parse ends the process there with `env::exit(2)` after logging the reason.
- **`Device` is a class.** The app constructs one; GPU objects, `ShaderCollection`, `Pool`, and `RenderContext` store the handle. Bind / draw / destroy take no `Device&`. Do not put `Device` on `Services`. `Window.destroy` calls `Device.loseSurface()` before `glfwDestroyWindow`. Always `Device.shutdown()` before `visu::os::terminate()`. Both backends implement `DeviceProtocol` / `RenderEncoderProtocol` (compile-time checklist, not a stored interface value). Slot is the payload identity.
- **Owned GPU objects implement `GpuObject`.** `destroy()` uses the stored handle; the destructor calls it. Imported resources (backbuffer, `setTarget` / `setTexture`) are not destroyed by the pool. `UniformBuffer` is not a `GpuObject`.
- Fluent builders are not the house style. Option / config structs use field assignment or labelled constructors (`TextureOptions`, `WindowHints`) — they don't chain.
- Closures: `function<...>` stored on `CallbackPass` / `WindowEventAdapter`; labelled `setup:` / `execute:` at the call. Bind the function to a local before calling (Echo cannot always invoke a field directly).
- **Leading dot at typed destinations:** `return .error(.missing($name));`, `return .ok(true);`. Prefer `Type $x = .empty();` over `$x = Type::empty();`.
- Generic `const T& $params` then `&$params` is the wrong address — copy `T $local = $params` before taking the address.

## Extension-point skeleton

**Renderer** — hold a `QuadRenderer`. Compile the `ShaderRef` in `ready`, then `setShader`. Graph path: `$quad->pass($ctx->pipeline, $target, $params)` from `$opt->render`. The renderer holds the shader slot; the pass draws.

```echo
QuadRenderer $quad = QuadRenderer();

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
```

**Graph pass** — class implementing `Pass` for resource I/O and ordering (ClearPass, GBuffer). `setup()` declares reads/writes; `execute(RenderContext)` issues GPU work. Construct at the add site when it owns no GPU state (`ClearPass`); a renderer mints one when it does. Add to a per-frame `Pipeline` from `render`, not to `App`.

```echo
public class ClearPass : Pass
{
    public function setup(Pipeline $pipeline, Frame $frame, IoSink $io) : void
    {
        $io->writes($this->target);
    }

    public function execute(RenderContext $ctx) : status<PipelineError>
    {
        $ctx->pipeline->requestClear($this->target, $this->options);
        return .ok;
    }
}
```

## Math (`visu::math`)

This is the biggest PHP-GLFW delta — do not copy in-place mutation habits.

- `Vec2` / `Vec3` / `Vec4`, `Mat4`, `Quat` are **structs**. Assignment copies. Operators return new values:

```echo
$c = $a + $b;               // component-wise Vec ± Vec
$scaled = $dir * $distance; // Vec * float32 (Vec * Vec is hadamard)
$world = $projection * $view;
$clip = $mvp * $point;
```

- **Free functions return a new value.** Nothing mutates in place: `dot`, `cross`, `normalize`, `mix`, `length`, `translate`, `rotateY`, `perspective`, `lookAt`, `inverse`, `slerp`. `float32` everywhere. `valuePtr` for uploading uniforms.
- `#[inline]` on the small operators and helpers.

## Tests & examples

- Tests mirror `src/` under `tests/`. File-level comment, no namespace, `use` the public surface.
- Test names are `snake_case` sentences: `pipeline_setup_sees_earlier_mailbox`, `texture_allocate_empty_and_bind`.
- Short assert messages (`'title'`, `'mailbox'`). `die($e->message())` only in a `guard` else for an unexpected failure.
- Tests that need a real window / GPU context use `#[group: "glfw"]` and a hidden window (`$hints->visible = false`). Headless `echoc test` skips them unless that group is filtered in. Metal / MoltenVK shader compile is XPC and does not survive `echoc test`'s fork — pixel checks live in `examples/gpucheck`; on Darwin the matching `test` blocks are `#[if: os != darwin]`.
- Examples are one nested module (`examples/module.eco`). They may `die` at the process edge; library code may not. Each program lives in `examples/<name>/` so it owns its resources (shader files next to that example, not in a shared tree). Library GLSL is `resources/shaders/` (`blit/`, `vg/`, `ui/`, `include/visu`); baked `.eco` stays in `src/`.

## Reference files to imitate

`src/graphics/deferred/gbufferpass.eco` (a `Pass` that allocates targets in `setup` and publishes a fact) · `src/graphics/deferred/renderer.eco` (non-ECS orchestrator holding baked shaders) · `src/graphics/dca/assembler.eco` (`DrawCallAssembler<P>`) · `src/graphics/camera/camera.eco` (projection-only component, `Camera::spawn`) · `src/components/activecamera.eco` (marker) · `src/components/flyingcamera.eco` / `orbitcamera.eco` (controller data) · `src/system/camera.eco` (snapshots every camera, publishes `CameraData` from `ActiveCamera`) · `src/system/flyingcamera.eco` / `orbitcamera.eco` (join on the marker) · `src/graphics/pipeline/pass/clear.eco` (options struct + labelled ctor + `Pass`) · `src/graphics/pipeline/frame.eco` (blackboard) · `src/app/services.eco` (process-lifetime type-keyed locator) · `src/signal/dispatcher.eco` (type-keyed events) · `src/graphics/pipeline/pool.eco` (name-keyed GPU lifetime) · `src/graphics/pipeline/context.eco` (transport bundle) · `src/graphics/texture.eco` (options + `desc` / `sampler`) · `src/graphics/device/texture.eco` (`Texture` + `GpuObject`) · `src/graphics/device/program.eco` (`ShaderProgram.link`) · `src/graphics/shader/ref.eco` (`ShaderRef`) · `src/graphics/shader/collection.eco` (directory + compile) · `src/graphics/uniformbuffer.eco` (`UniformBuffer.push` / `bind`) · `src/graphics/mesh.eco` · `src/graphics/gpupass.eco` (`GpuPass`) · `src/graphics/renderer/quad.eco` (`QuadRenderer`) · `src/graphics/renderer/quadpass.eco` (`QuadPass<T>`) · `src/graphics/renderer/fullscreen.eco` (`FullscreenTextureRenderer`) · `examples/quickstart/quickstart.eco` (`render` calls `$quad->pass($ctx->pipeline, …)`) · `src/os/window.eco` (construct vs `initialize`, GLFW stays in the file) · `src/os/input.eco` (`WindowEventHandler`, edges, `dispatch`, claim) · `src/os/actionmap.eco` (`Binding` + `ActionMap`) · `src/os/contextmap.eco` (`ContextMap`) · `src/os/error.eco` + `src/os/from.eco` (error enum + `str::from`) · `src/math/vec3.eco` (operators + free functions) · `src/geo/transform.eco` (`Pose` + struct component) · `src/geo/aabb.eco` · `src/geo/primitive/builder.eco` (`PrimitiveLayout` vs GPU `VertexLayout`) · `src/ecs/view.eco` (sparse set) · `src/ecs/entities.eco` (registry) · `src/runtime/gameloop.eco` (fixed timestep) · `src/ui/ui.eco` (`Ui` packed immediate-mode) · `src/scene/director.eco` (`Scene` + deferred switch) · `src/audio/player.eco` (`MusicPlayer` + `Track` on `ma::Engine`) · `src/quickstart/app.eco` (process owns `Device`) · `tests/graphics/pipeline/pipeline.eco` (CallbackPass, frame mailbox, no GPU) · `tests/os/window.eco` (glfw group) · `tests/graphics/gpucontext.eco` (hidden window + Device).

Skip as a model for new prose: `src/graphics/viewport.eco` (PHP-port docblocks).
