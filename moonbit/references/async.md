# MoonBit Async (`moonbitlang/core/async`)

Single-threaded cooperative multitasking with structured concurrency, built into
the standard library (`moonbitlang/core/async`). MoonBit has no `await` keyword
— async functions and tests use the `async` prefix (`[pub] async fn ...`,
`async test ...`) and raise implicitly (add `noraise` only when non-raising; see
`errors.md`). `defer` / `errdefer` semantics live in `control-flow.md`.

**Targets.** Full support on `native` and `wasm` (Wasm1) across
Linux/macOS/Windows; browser-compatible subset on `js` (HTTP client +
`@js_async`); unsupported on `wasm-gc`. A few APIs (`@raw_fd`,
`Directory::open`/`remove`) are `native`-only.

**API discovery.** Read `${MOON_HOME}/lib/core/async/<subpkg>/pkg.generated.mbti`
(and `README.mbt.md`) before quoting signatures or relying on edge-case
behavior. Each subpackage (`.../io`, `.../fs`, `.../process`, `.../stdio`,
`.../http`, `.../websocket`, `.../socket`, `.../tls`, `.../tty`, `.../signal`,
`.../os_error`, `.../raw_fd`, `.../js_async`) is imported separately in
`moon.pkg`, except `Queue`, `Semaphore`, and `Cond` which root
`moonbitlang/core/async` re-exports via `pub using` alongside `Mutex`.

If an existing codebase still imports the legacy registry package
`moonbitlang/async` (0.22.x), check `moon.pkg` first — its types are distinct
from `core/async`. See "Legacy `moonbitlang/async` and migration" at the end.

## Setup, `async fn main`, and `async test`

No `moon.mod` dependency is needed; `moonbitlang/core/async` ships in core.
Import `moonbitlang/core/async` (required for `async fn main` and `async test`)
plus the subpackages you use:

1. In `moon.mod`, set `preferred_target = "native"` (or `"wasm"`).
2. In an executable's `moon.pkg`:
   ```
   import {
     "moonbitlang/core/async",
     "moonbitlang/core/async/stdio",
   }
   supported_targets = "native"
   pkgtype(kind: "executable")
   ```
3. In `main.mbt`, write `async fn main` and call async functions directly:
   ```mbt nocheck
   ///|
   async fn main {
     @async.with_task_group(group => {
       group.spawn_bg(() => {
         @async.sleep(50)
         @stdio.stdout.text.write("A\n")
       })
       group.spawn_bg(() => {
         @async.sleep(20)
         @stdio.stdout.text.write("B\n")
       })
     })
   }
   ```

For `async test`, import `moonbitlang/core/async` (and any needed subpackages)
under `import { ... } for "test"`. Async tests run in parallel by default —
isolate ports, temp files, env vars, and global mutable state across tests. Run
with `moon test --target native` unless `moon.mod` sets
`preferred_target = "native"`.

**Cooperative scheduling caveat.** Tasks only yield at suspension points (async
IO, timers, `@async.pause()`). Long CPU loops without `@async.pause()` or
synchronous blocking FFI calls stall the entire runtime and delay cancellation.

## Structured concurrency (`with_task_group`) and primitives

```mbt nocheck
@async.with_task_group(async (TaskGroup) -> Unit) -> Unit
```

`TaskGroup` is non-generic and `with_task_group` returns `Unit`:

- Every spawned task is guaranteed to have terminated before `with_task_group`
  returns.
- If a child fails without `allow_failure=true`, peer tasks are cancelled and
  the error propagates. Cancelled tasks do not cancel peers on their own.
- **Getting a value out of a task group**: hoist the mutable result state (or a
  `failure : E?` for early exits) into outer locals and compute the return value
  after `with_task_group` finishes. Do not write `let mut r = None` inside and
  `r.unwrap()` after.
- **Spawn closure syntax**: use `() => { ... }` or `async fn() { ... }`. Forms
  like `async () => ...` and `fn() async { ... }` are parse errors.

### Resource ownership in `no_wait` tasks

`no_wait=true` does not detach a child task. It only lets the group body finish
without waiting for that child; the group then cancels the child and still waits
for it to terminate before returning.

When a child blocks on a resource (listener, pipe, queue), register
`defer resource.close()` at the top of the child that owns the blocking call:

```mbt nocheck
@async.with_task_group() <| group => {
  let server = make_server()
  group.spawn_bg(no_wait=true) <| () => {
    defer server.close()
    server.run_forever(handler)
  }
  exercise(server.local_addr())
}
```

Do not rely only on `defer server.close()` in the surrounding group body or
`group.add_defer` when closing the resource is what unblocks the child — both
run after the group finishes waiting on children, causing a shutdown hang.
`close()` on connections, listeners, and IO handles is idempotent, so a single
`defer x.close()` at the top of the owning task is the whole cleanup.

### Built-in concurrency helpers (`@async` and `@signal`)

- **Combinators**: `@async.all(tasks, max_concurrency?)`,
  `@async.any(tasks, max_concurrency?, allow_failure?)`.
- **Retries & loops**: `@async.retry(method, max_retry?, fatal_error?, f)` with
  `Immediate | FixedDelay(ms) | ExponentialDelay(initial~, factor~, maximum~)`;
  `group.spawn_loop(..., retry?, max_retry?, fatal_error?)` runs repeatedly
  until the body raises `BreakFromSpawnLoop`.
- **Timeouts**: `@async.with_timeout(ms, f, error?)` raises `TimeoutError` (or
  custom `error`); `with_timeout_opt(ms, f) -> X?` returns `None`. Prefer the
  raising form when timeout is a failure so it shares the normal `catch` path.
- **Timers & lazy init**: `@async.Timer(ms)` (`wait()`, `refresh()`,
  `cancel(err?)`), `@async.Lazy(f)` (`wait()`).
- **Sync primitives** (re-exported from `@async`): `Queue(kind=...)`
  (`Blocking(n) | DiscardOldest(n) | DiscardLatest(n) | Unbounded`), `Mutex()`,
  `Semaphore(n, initial_value?)`, `Cond()`.
- **Platform, signals & diagnostics**: `@async.platform` (`Linux | MacOS |
  Windows`), `@async.set_deadlock_handler(...)`, and
  `@signal.set_global_cancellation_signals([SIGINT, SIGTERM])` to route OS
  signals into structured cancellation.

## Cancellation, `nocancel`, and cancellation-safe cleanup

Cancellation is delivered as a sticky signal at suspension points. It runs
`defer` / `errdefer` blocks, **never reaches `catch`**, and persists until the
task exits.

- Do not write catch-all `catch { _ => () }` except for genuinely best-effort
  probes. Because `catch` cannot intercept cancellation, the old guard
  `error if @async.is_being_cancelled() => raise error` is dead code — delete it
  on sight.
- Use `@async.is_being_cancelled()` only to break out of a retry loop whose body
  has a `catch`. To observe cancellation explicitly, use
  `@async.handle_cancellation(f)` (returns `None` on cancellation; the task
  stays cancelled).
- **`nocancel` functions**: `async fn f() -> T nocancel` cannot be interrupted
  by cancellation. The compiler rejects any cancellable call inside its body
  (error 4227). `@async.protect_from_cancel(f)` is itself `nocancel` and bridges
  cancellable work into a `nocancel` context. `@fs.remove` (and
  `Directory::remove`) are already `nocancel`.
- **Fixing `cancellable_defer` (0098)**: any unprotected async call inside
  `defer` / `errdefer` cancels immediately when the task is cancelled, and
  `TaskGroup::add_defer` requires an `async () -> Unit nocancel` callback. Fix
  in order of preference:
  1. Mark the cleanup helper `nocancel` when its body is sync code plus
     `protect_from_cancel` sections:
     `async fn Program::close(self) -> Unit nocancel { ... }`. Every
     `defer program.close()` is then warning-free and compiler-checked.
  2. Wrap the call: `defer @async.protect_from_cancel(() => restore_terminal())`.
  3. Never silence with `#warnings("-cancellable_defer")`.

```mbt nocheck
defer @async.protect_from_cancel(() => restore_terminal())   // must-complete
group.add_defer(() => @fs.remove(tmp, allow_missing=true) catch { _ => () })
```

**Deadlock & timeout refinements from production review:**
- Never protect a cleanup that waits on another task in the **same** cancelled
  task group (worker queue, actor): the worker is already cancelled, so the
  shielded wait deadlocks. Run that cleanup after the task group has joined.
- Protect only the cancelled path and leave the normal path cancellable so outer
  `with_timeout` still works (known compromise: cancellation arriving
  mid-normal-cleanup still cancels it, because elapsed-time-preserving dual-path
  shielding needs runtime support).
- Always bound a protected cancelled-path cleanup with its own hard
  `with_timeout`, and during error propagation catch **only** the cleanup
  `TimeoutError` so it never masks the original body error.

## IO streams (`@io`): `BinaryReader`/`BinaryWriter` vs `TextReader`/`TextWriter`

`moonbitlang/core/async/io` separates binary and UTF-8 text IO explicitly:

- **Every IO handle is binary-first** (`BinaryReader` and/or `BinaryWriter`):
  `@fs.File`, `FileView`, `@stdio.Input`/`Output`, `@process.ReadFromProcess` /
  `WriteToProcess`, `@socket.Tcp`, `@tls.Tls`, `@http.ClientConnection` /
  `ServerConnection`, `@websocket.Conn`/`Message`, `@raw_fd.RawFdStream`,
  `@js_async.ReadableStream`, `MemoryPipeRead`/`MemoryPipeWrite`, `MemoryReader`,
  `BufferedWriter`.
- **Text IO is opt-in via `.text` or adapters**:
  - Built-in `pub text` fields: `File` / `ClientConnection` / `ServerConnection`
    expose `text : @io.Utf8TextView` (both `TextReader` + `TextWriter`);
    `@stdio.Input` / `ReadFromProcess` / `websocket.Message` expose
    `text : @io.Utf8Reader`; `@stdio.Output` / `WriteToProcess` /
    `websocket.Conn` expose `text : @io.Utf8Writer`.
  - For streams without `.text` (`Tcp`, `Tls`, `FileView`, `MemoryPipe*`), wrap
    with `@io.Utf8Reader(r)` / `@io.Utf8Writer(w)`.

Key methods and contracts:

- **`BinaryReader`** (buffered lookahead):
  - `read() -> Bytes?` (`None` at EOF), `read_into(MutArrayView[Byte]) -> Int32`
    (`0` at EOF), `read_at_least(n)`, `read_exactly(n)`, `read_all()`,
    `read_until(delim, include_delimiter?)`, `drop_exactly(n)`,
    `drop_all() -> Int64`.
  - Zero-copy lookahead: `peek() -> BytesView?`, `peek_at_least(n)`,
    `peek_exactly(n)`, `peek_until(delim, include_delimiter?)`. **A `peek*` view
    is valid only until the next operation on that reader** — call `.to_owned()`
    if you keep it across calls.
  - `read_until` consumes the delimiter (excluded by default); EOF acts as a
    final delimiter so an unterminated trailing segment is returned once before
    `None`.
- **`TextReader`**: `read() -> String?`, `read_all()`,
  `read_line(include_newline?)`, `read_lines(include_newline?)`,
  `read_until(StringView, include_delimiter?)`. Invalid UTF-8 raises
  `@io.ReaderError::MalformedText`.
- **`BinaryWriter` / `TextWriter`**: `write(BytesView)` commits the whole view;
  `write_reader(&BinaryReader)` copies until EOF; `TextWriter` provides
  `write(StringView)`, `write_string(String)`, `write_json(@json.Json)`, and
  `write_string_interpolation(&Show)`.
- **Single-operation rule**: do not run concurrent reads on the same reader or
  concurrent writes on the same writer.
- **Errors**: `@io.ReaderError` (`UnexpectedEof | LengthLimitExceeded |
  MalformedText | TransportError(Error, context~)`, `#non_exhaustive`) and
  `@io.WriterError` (`TransportError(Error, context~)`).
- **Utilities**:
  - `@io.memory_pipe()` → connected `(MemoryPipeRead, MemoryPipeWrite)` with
    backpressure; close writer to signal EOF.
  - `@io.MemoryReader(async (&BinaryWriter) -> Unit)` turns a producer callback
    into a `BinaryReader`; closing the reader cancels the producer.
  - `@io.BufferedWriter(w, size?)` batches small writes — always call `flush()`
    at protocol boundaries and before closing `w`.
- **Custom endpoints**: store a `BinaryReaderController` /
  `BinaryWriterController`, implement `BinaryReaderImpl` (`name`,
  `get_controller`, `raw_read_impl`) or `BinaryWriterImpl` (plus
  `flush_partial_data`), and declare `pub impl BinaryReader` / `BinaryWriter` to
  inherit the full high-level method set.

```mbt check
///|
async test "memory_pipe with BinaryReader peek and Utf8Reader" {
  @async.with_task_group() <| group => {
    let (r, w) = @io.memory_pipe()
    defer r.close()
    group.spawn_bg() <| () => {
      defer w.close()
      let tw = @io.Utf8Writer(w)
      tw.write("HEAD|line1\nline2")
    }
    inspect(@utf8.decode(r.peek_exactly(4)), content="HEAD")
    r.drop_exactly(5)
    let tr = @io.Utf8Reader(r)
    json_inspect(tr.read_lines(), content=["line1", "line2"])
  }
}
```

## File system (`@fs`) and positioned IO (`file.at(offset)`)

- **One-shot helpers**: `@fs.read_text`, `read_lines`, `read_binary`,
  `write_text`, `write_binary` (default `create_mode=CreateOrTruncate`;
  `append=true` creates or appends; other `CreateMode` values: `OpenExisting`,
  `TruncateExisting`, `OpenOrCreate`, `CreateNew`; `sync=NoSync|Data|Full`).
- **Delete & directories**: `@fs.remove(path, recursive?, allow_missing?)` is
  `nocancel` and handles files and directories (`@fs.rmdir` is deprecated). Use
  `allow_missing=true` instead of catching `NotFound` around cleanup. Also:
  `mkdir(..., recursive?, allow_existing?)`, `readdir(..., sort?)`,
  `walk(path, f, exclude?, max_concurrency?, allow_failure?)`,
  `tmpdir(prefix~)`.
- **Open `File`**: `@fs.open(path, mode=ReadOnly|WriteOnly|ReadWrite, ...)` or
  `@fs.create(path)` — always `defer file.close()`. A `File` implements
  `BinaryReader` + `BinaryWriter` with **independent** sequential read and
  write cursors, and exposes `file.text` (`@io.Utf8TextView`) for UTF-8.
- **Random access via `file.at(offset) -> FileView`**: `File` has no `seek`.
  `file.at(offset)` creates an unbounded `FileView` (implements `BinaryReader` +
  `BinaryWriter`; wrap with `@io.Utf8Reader`/`Utf8Writer` for text):
  - Works on seekable files (regular files / block devices) only.
  - Each `FileView` has its own independent read and write cursors and never
    moves the parent `File`'s or sibling views' cursors.
  - Closing the parent `File` invalidates its views.
  - Positioned writes through `file.at(...)` are forbidden on files opened with
    `append=true`.
- **Relative directory handles, locks, watching, OS errors**:
  - `@fs.opendir(path)` (or `file.as_dir()`) gives a `Directory` (`defer
    dir.close()`): `next() -> DirectoryEntry?` (`{ name, is_dir }`), plus
    native-only `dir.open(...)` and `dir.remove(...)` (race-free relative to the
    open handle; rejects `..`).
  - `file.lock(Shared | Exclusive)` / `try_lock` / `unlock`; `file.sync(only_data?)`.
  - `@fs.Watcher(path, debounce_timeout?, max_debounce_delay?,
    report_child_event?, report_event_on_init?, ignored_paths?)` watches a tree
    recursively (`defer watcher.close()`); `wait()` returns net changes as
    `Array[FsEvent]` (`Modify | Create | Remove | Rename(old~, new~)`) with
    `/`-separated relative paths; `wait_any()` skips building the event list.
  - Match OS errors structurally on `@os_error.OsError(NotFound, ..)` (`Kind`:
    `NotFound | AlreadyExists | AccessDenied | NotDirectory | ConnectionRefused
    | OperationNotSupported | NotEmpty | Unknown`, `#non_exhaustive`).

```mbt check
///|
async test "file.at random access" {
  let dir = @fs.tmpdir(prefix="async_doc_")
  defer @fs.remove(dir, recursive=true, allow_missing=true)
  let path = "\{dir}/data.bin"
  {
    let file = @fs.open(path, mode=ReadWrite, create_mode=CreateOrTruncate)
    defer file.close()
    file.write(b"abcdef")
    file.at(2).write(b"CD")
    inspect(@utf8.decode(file.at(1).read_exactly(4)), content="bCDe")
  }
  inspect(@fs.read_text(path), content="abCDef")
}
```

## Subprocesses (`@process`) and `Cmd` pipelines

Default to `@process.run`, `@process.spawn`, or `@process.Cmd`. Do not import
`moonbitlang/core/async/shell` (the entire package is `#deprecated` in favor of
`@process.Cmd`).

**Never reach for `@process.spawn_orphan` on your own.** It detaches the child
from every task group so it outlives the scope and requires manual
`proc.close()`. Use it only when the user explicitly requests or confirms a
detached/daemon process.

- **One-shot `@process.run(prog, args, ...)`**:
  - Returns `ProcessResult` (`exit_code : Int32`, `stdout_text()`,
    `stdout_binary()`, `stderr_text()`, `stderr_binary()` — accessors fail if
    that stream was not redirected with `Collect`).
  - Nonzero exit codes are **not** raised by default; pass
    `accepted_exit_code=code => code == 0` to raise
    `@process.CommandFailed(code, program~, args~)`.
  - Options: `extra_env?`, `inherit_env?`, `cwd?`, `stdin?`, `stdout?`,
    `stderr?`, `no_console_window?`, `cancel_handler?`, `accepted_exit_code?`.
- **Declarative redirection (`ProcessInput` / `ProcessOutput`)**:
  - `ProcessInput`: `Inherit`, `Stdin`, `FeedFromParent` (`spawn` → `child.stdin`),
    `Empty` (immediate EOF), `FromFile(path)`, `Shared(SharedProcessInput)`.
  - `ProcessOutput`: `Inherit`, `Stdout`, `Stderr`, `Collect` (`run` →
    `ProcessResult`; `spawn` → `child.stdout`/`.stderr`), `Discard`,
    `ToFile(path)`, `AppendFile(path)`, `DuplicateStdout` (`stderr` only; merges
    into `stdout`), `Shared(SharedProcessOutput)`.
  - **`spawn` handles**: `FeedFromParent` and `Collect` close the child-side
    pipe automatically; the parent-facing `child.stdin` (`WriteToProcess`),
    `child.stdout`, `child.stderr` (`ReadFromProcess`) are **caller-owned** —
    always `defer child.stdin.close()` so the child sees EOF. Use `.text` for
    UTF-8.
  - **`Shared(x)` handles**: endpoints from `read_from_process()`,
    `write_to_process()`, `pipe_between_process()`, `redirect_from_file()`, and
    `redirect_to_file()` are **caller-owned** — close the shared child-side
    endpoint right after spawning the last child (and on spawn failure), or
    readers hang waiting for EOF.
- **Reusable commands & pipelines (`@process.Cmd`)**:
  - `Cmd(prog, args, ...)` describes a command without starting it.
  - Compose pipelines with `left | right` (`Cmd::pipe`; `pipefail` — raises the
    rightmost rejected exit code) and ordered runs with `Cmd::sequence([...])`
    (`set -e` when `accepted_exit_code` rejects).
  - Scope redirections/cwd with `.with_context(...)`, then execute with
    `.run(...)` or `.spawn(group, ...)`. `FeedFromParent` and `Collect` are only
    allowed on the outermost `.run()` / `.spawn()`.
- **Cancellation**: defaults to `graceful_cancel(timeout=5000)` (`SIGTERM` on
  POSIX / `SIGBREAK` on Windows, then kill). Override with
  `cancel_handler=@process.graceful_cancel(timeout~, signal?)` or
  `@process.hard_cancel()`.

```mbt check
///|
async test "process.run and Cmd pipeline" {
  let res = @process.run(
    "printf",
    ["hello"],
    stdout=Collect,
    accepted_exit_code=c => c == 0,
  )
  inspect(res.stdout_text(), content="hello")
  let pipe = @process.Cmd("printf", ["alpha\nbeta\n"]) |
    @process.Cmd("grep", ["beta"])
  let out = pipe.run(stdout=Collect, stderr=Discard)
  inspect(out.stdout_text(), content="beta\n")
}
```

## HTTP, WebSocket, Sockets, TLS, TTY, and JS interop

### HTTP (`@http`)

- **One-shot requests**: `@http.get(url, headers?, proxy?)`,
  `post_text`/`post_binary`/`post_json`, `put_*`, `request_*` perform one
  request, collect the body, close the connection, and return
  `(ResponseHeader, MessageBody)`. They do **not** follow redirects. Decode
  `MessageBody` on demand via `.text()`, `.json()` (both raise), or `.binary()`.
- **Headers**: `type Headers = Map[CaseInsensitiveString, String]`. String
  literals convert implicitly, so `headers={ "Authorization": "Bearer \{tok}" }`
  and `req.headers.get("content-type")` both work and match case-insensitively.
- **Streaming**: `@http.get_stream(url)` returns `(ResponseHeader,
  ClientConnection)`; `post_stream` / `put_stream` / `request_stream` return
  `ClientConnection` — write the request body via `BinaryWriter` or `.text`,
  call `conn.end_request()` to obtain `ResponseHeader`, then read the response.
  Always `defer conn.close()`. On streaming reads, `read()` returns one
  available chunk; for bounded reads loop into a `Buffer` with a size guard
  instead of unbounded `read_all()`.
- **Client & Proxy**: `@http.Client(headers?)` holds default headers (close with
  `defer client.close()`); `@http.Proxy(url, username?, password?)` or
  `Proxy::custom_tunnel(...)`.
- **Server**:
  ```mbt nocheck
  let server = @http.Server(listen_addr) // address via server.local_addr()
  server.run_forever((req, conn) => {
    // req.meth (not `method`), req.path, req.headers
    conn.send_response(200, "OK")
    conn.text.write("path=\{req.path}")
    // conn.end_response() is called automatically on normal return
  })
  ```

### Other subpackages (quick pointers)

- **`@websocket`**: `Conn::connect(url, ...)` / `from_http_client` /
  `from_http_server`. One-shot `send_text`/`send_binary` or streaming
  `start_message(Text|Binary)` + `write`/`conn.text.write` + `end_message()`;
  `recv() -> Message` (`msg.kind`, `msg.text : @io.Utf8Reader`, `BinaryReader`).
- **`@socket` & `@tls`**: `Addr::resolve(host, port~, protocol?)`,
  `Tcp::connect_to_host(host, port~, protocol?)`,
  `TcpServer(addr, reuse_port_lb=true)` (`SO_REUSEPORT` is Linux-only; ignored
  elsewhere), `UdpServer::multicast(...)`;
  `@tls.Tls::client(stream, host?, trust=SystemRoot|CustomPemFile(p)|NoVerification)`.
- **`@tty`**: `@tty.open()` with `enter_raw_mode()` / `leave_raw_mode()`,
  `size() -> (Int32, Int32)`, `wait_resize() -> Event` (`Input | Resize`), plus
  binary read/write methods.
- **`@js_async`** (`js` target only): `run_promise((AbortSignal) -> Promise[X])`
  wires MoonBit cancellation directly to JS `AbortSignal`; `Promise::from_async`
  / `Promise::wait`; `ReadableStream::from_js` adapts JS streams to
  `BinaryReader`.

## Pipeline backpressure and shutdown

Use **bounded** queues (`@async.Queue(kind=Blocking(n))`, `DiscardOldest(n)`, or
`DiscardLatest(n)`) between reader/writer tasks — `Unbounded` removes
backpressure and can OOM the process. On forced shutdown, close queues with
`clear=true` so stale frames do not leak across reconnects, and verify consumer
loops actually exit after the queue closes instead of spinning.

## Legacy `moonbitlang/async` and migration

Older projects pin `"moonbitlang/async@0.22.x"` in `moon.mod` (fetch exact
interfaces with `moon fetch moonbitlang/async@<version>` and inspect
`.repos/moonbitlang/async/<version>/.../pkg.generated.mbti`).

From `moonbitlang/async` 0.22.7 onward, the registry library runs on core's
scheduler so packages in one program can migrate incrementally. **Types remain
distinct** (`TaskGroup`, `@fs.File`, IO traits, `OSError` vs `OsError`): migrate
any package that exposes those types together with its callers, and grep
dependents (including tests) for `@os_error.OSError` — old `catch` arms keep
compiling against core `OsError` and silently stop matching (and snapshot output
drops the `OSError("...")` wrapper).

| Legacy `moonbitlang/async` (0.22.x) | `moonbitlang/core/async` (v1.0.0-rc1) |
|---|---|
| `moon.mod` dep `"moonbitlang/async@0.22.x"` | Built into core; import `"moonbitlang/core/async..."` in `moon.pkg` |
| `with_task_group(async (TaskGroup[X]) -> X) -> X` | `with_task_group(async (TaskGroup) -> Unit) -> Unit` |
| `@fs.read_file(p).text()` / `.binary()` | `@fs.read_text(p)` / `@fs.read_binary(p)` |
| `@fs.write_file(p, data, ...)` | `@fs.write_text(p, text, ...)` / `@fs.write_binary(p, bytes, ...)` |
| `@fs.rmdir(p, recursive?)` | `@fs.remove(p, recursive?, allow_missing?)` (`nocancel`) |
| `@os_error.OSError(_) as e if e.is_ENOENT()` | `@os_error.OsError(NotFound, ..)` |
| `@process.collect_output` / `collect_stdout` / `collect_output_merged` | `@process.run(prog, args, stdout=Collect)` (`stderr=DuplicateStdout` for merged) |
| `stdin=reader`, `stdout=writer` (auto-closed on spawn) | `stdin=FeedFromParent` / `stdout=Collect` (on `spawn`) or `Shared(x)` (caller closes) |
| `@http.get(url)` → `(Response, &@io.Data)` | `@http.get(url)` → `(ResponseHeader, MessageBody)` (`.text()`/`.binary()`/`.json()`) |
| `@http.post(url, body)` | `@http.post_text` / `post_binary` / `post_json` / `post_stream` |
| HTTP server handler `(req, body, conn) => ...` | `(req, conn) => ...` (read body directly on `conn` / `conn.text`) |
| `@stdio.stdout.write("hi")`, `@stdio.stdin.read_all().text()` | `@stdio.stdout.text.write("hi")`, `@stdio.stdin.text.read_all()` |
| `server.addr()` | `server.local_addr()` |
