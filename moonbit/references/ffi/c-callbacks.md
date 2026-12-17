# Callbacks & `FuncRef`

C callbacks take either a function pointer plus opaque user-data (`void *`), or
a function pointer alone.

## Function pointer with callback data ("FuncRef + Callback" trampoline)

Pass a closed `FuncRef` trampoline as the C function pointer and the MoonBit
closure as the `void *data` argument so MoonBit manages the closure's lifetime:

```c
// C library signature:
void process_items(int (*callback)(void *, int), void *data);
```

```moonbit
#borrow(closure)          // C calls it during this call only; `#owned` if C retains it
extern "c" fn c_process_items(
  call_closure : FuncRef[((Int) -> Int, Int) -> Int],
  closure : (Int) -> Int,
) = "process_items"

pub fn process_items(callback : (Int) -> Int) -> Unit {
  c_process_items((f, x) => f(x), callback)
}
```

Always parenthesize function-type parameter lists (`(Int) -> Int`). When C
invokes a stored closure asynchronously or across GC boundaries, pair
`moonbit_incref` / `moonbit_decref` around the call (`c-ownership.md`).

## Function pointer only

When the C API takes only a function pointer (no user-data argument), pass a
closed `FuncRef[(...) -> ReturnType]`:

```c
void (*signal(int sig, void (*func)(int)))(int);
```

```moonbit
extern "c" fn moonbit_signal(
  signal : Int,
  callback : FuncRef[(Int) -> Unit],
) -> FuncRef[(Int) -> Unit] = "moonbit_signal"

pub fn signal(
  sig : Int,
  callback : FuncRef[(Int) -> Unit],
) -> FuncRef[(Int) -> Unit] {
  moonbit_signal(sig, callback)
}
```

Use `FuncRef` for stateless function references and the trampoline pattern above
when the callback needs captured state.
