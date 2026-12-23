# Echo compiler bugs hit in visu

This is the list of echoc holes that actually shaped visu. Not taste, not "we could have factored it nicer." If a type looks weird (`SsaoQuality` as a class, untyped `AssetRef`), the first question is: did echoc refuse the honest cut?

Policy: if echoc refuses something that should work, stop and say so. Do not invent a workaround (`unsafe` recast, a second bind path, a duplicated type, a private copy of an API, a parallel handler list).

Only open bugs live here. Once echoc fixes one, delete its entry and drop the workaround it names.

`echoc test` from the visu repo root. Filter with `file:NAME.eco`. The filter only picks which tests run; the whole module still compiles.

---

## Closures capture by value

Not an ICE. A language rule that still forces the local copies in `DeferredRenderer.draw` and every `CallbackPass`.

A closure cannot borrow `$this`, a parameter, or a field across the call. It copies what it names.

```echo
VertexLayout $joined = $layout;
DrawCallAssembler<P> $assembler = $dca;
DeferredRenderer $renderer = $this;
$ctx->pipeline->add(CallbackPass(
    'deferred.geometry',
    execute: function(RenderContext $pass) : status<PipelineError> {
        $assembler->build(...);
        $renderer->geometryPass($joined);
        return .ok;
    }
));
```

`$this->gpu` inside the closure is not "the renderer later." It is the handle at capture time (fine for classes, which are refcounted). For structs, generics, and mutating fields, copy into a local first.

---

## Known steer-arounds that are still language

These are not ICEs. visu already writes them this way.

### `guard else` cannot rebind an existing variable

New name or `??`. Trailing `};` after a `guard else` brace is `UnexpectedToken`. Initializer `guard else` braces must not end with `};`.

### Other steer-arounds that show up in this tree

- String slices passed to C / io need `clone()` for NUL termination.
- `mem::copy` dest must be `ptr<uint8>`, not const. Prefer `bit_cast` for int32 / float32 punning.
- `env::tmp()` is `string::view` with no `clone()`; `append` does not take view.
- `assert()` messages must be string literals.
- Test result failures use `$r->failed()` and `failure()`, not `isError()` or `error()`.
- `json::Value` consumer methods must be `public` so other modules can call `asStr` / `get` / `isObject` / `clone`.
- `$r = &f();`, `==` between two nullable C function pointers.

No class inheritance. Quickstart is closures on `Options` because there is no `App` subclass. That one is a language choice, not a bug.

Interfaces have no default methods. Recast exists.

---

## Not an echoc hole

These look similar and are visu (or Metal) design. Do not wait on the compiler for them.

| Shape | Why it is not echoc |
|---|---|
| `DeferredGpu?` + `assert` before `load()` | Construction order. `load(Device) : result<DeferredRenderer, E>` compiles today. |
| `HostError::none` | Could be `HostError?` or `status<HostError>` today. |
| `AssetRef.get<T>()` without a kind check | `handle<T>` already checks. `slot()` skipping it is an API choice. |
| `die` on first-use PSO | `metalPipelineFromPass` already returns `result`. |
| Kitchen knowing `.vmat` | Module boundary. |
| Metal bind-all-five GBuffer | Backend hazard, not a compiler crash. |
| Empty `System` methods on console verbs | Forced by the old recast hole. Recast exists; delete the fake systems. Do not add `bindHandler`. |

`unsafe assume<T>` on Frame / Services / ECS / Dispatcher is the type-keyed blackboard. That is the architecture, not a workaround. Do not use it as cover for untyped `AssetRef`.

---

## Guard-bound local in a generic class method reached from a closure: ICE

`InternalCompilerException: Variable 'program' has no allocation in scope in function 'pick'`. Shape: a method of `class Lane<P>` binds two locals with `Prog $x = guard $this->nullableField else { return null; }`, reassigns a third from them and returns `Pass?`; `run()` captures `Lane<P> $lane = $this` in a closure that calls `$lane->pick(...)`. The same class without `<P>` compiles; renaming the local does not help. Repro kept in the roads session scratchpad as `ice_guard_generic.eco`. Hit on `ModelLane.biasedPass` (2026-09-26); it now takes the lane's plain and parallax passes as parameters and has no guard. Open.

## Returning a local reference to container storage is refused

`Transform& $t = $this->get<Transform>($e); ... return $t;` in a method returning `Transform&` is refused: "cannot return the address of local '$t' - its storage ends with the call". `$t` is a reference into the view's payload, not local storage. Returning the call itself (`return $this->get<Transform>($e);`) compiles. Hit in `Entities.move` (2026-10-01, echoc 0.7.0). Open; the local reference should carry the lifetime of what it borrows.

## Returning a C pointer field read through a guarded class handle is refused

`internal function skipOf(Body? $ignore) : ptr<eco_bt_body> { Body $body = guard $ignore else { return null; } return $body->raw; }` (libbullet `src/world.eco`) is refused: "cannot return the address of local '$body' - its storage ends with the call". `$body` is a reference-counted class handle and `raw` a `ptr` value stored in the object, so nothing local is returned. The same family as the local-reference case above. Inlined at both call sites as `ptr<eco_bt_body> $skip = $ignore?->raw ?? null;` in `World.ray` / `World.sweep` (2026-10-01, echoc build-test). Open; fix in echoc, then the helper can come back.
