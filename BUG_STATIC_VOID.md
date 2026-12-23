# Static `: void` methods never land on the type

**Fixed** in a later echoc. Visu now uses `ActiveCamera::activate`. Keep this file as the original report.

---

- **Product:** echoc
- **Version:** 0.3.16
- **Severity:** bug
- **Repro:** `echoc test var/echoc-4096/repro.eco` (from the visu repo root), or paste the snippet below into a file and `echoc test` it.

## Summary

A `static function` whose return type is `: void` is compiled away. The type exists; the method does not. Call sites report `UnknownFunction` and then `UnexpectedToken` on the rest of the call.

Instance methods with `: void` work. Static methods with a real return type work. Free functions with `: void` work.

## Snippet

```echo
public struct Marker
{
    public static function activate() : void
    {
    }
}

test calls_static_void
{
    Marker::activate();
}
```

## Expected

The test compiles and runs. `Marker::activate` is a no-op.

## Actual

```
[error] UnknownFunction  repro.eco:10:13

  The function 'activate' could not be found

   9 | {
  10 |     Marker::activate();
     :             ^^^^^^^^
  11 | }

[error] UnexpectedToken  repro.eco:10:23

  Unexpected token 'semicolon (;)' found

   9 | {
  10 |     Marker::activate();
     :                       ^ unexpected here
  11 | }

2 errors, nothing was compiled.
```

There is no other diagnostic. The `UnexpectedToken` is a cascade: after `activate` is rejected, `();` is leftover.

## Bounds

Same failure for:

- `public class` instead of `public struct`
- a non-empty body (`echo 1;`, using a parameter)
- parameters (`activate(int32 $x) : void`)
- a generic call inside the static (`ids<T>()`, `ids<Self>()`, `ids<int32>()`)

These compile and run:

```echo
public struct Marker
{
    public static function activate() : int32
    {
        return 0;
    }
}

test calls_static_int
{
    assert(Marker::activate() == 0, 'ok');
}
```

```echo
public struct Marker
{
    public function activate() : void
    {
    }
}

test calls_instance_void
{
    Marker $m = Marker();
    $m->activate();
}
```

```echo
public function activate() : void
{
}

test calls_free_void
{
    activate();
}
```

## Workaround

Do not use `static` + `: void`. Either:

1. Return something (`int32`, the type itself, `bool`).
2. Make it a free function (`activateCamera(...) : void` in visu).

## Where visu hit it

`ActiveCamera::activate(Entities, Entity, int32 $tick = 0) : void` was supposed to detach every other marker and attach this one. `Camera::spawn` already works because it returns `Entity`. The static `: void` method never appeared on `ActiveCamera`; tests said `UnknownFunction activate`.

That was first blamed on echoc's 4096 generic-instantiation cap (`ids<Self>` / two `View<T>` on one type). The snippet above has no generics and fails the same way.

Current visu workaround: free function `visu::components::activateCamera`.
