# Migrating Legacy `moonbitlang/async` (0.22.x) to `moonbitlang/core/async`

Load this reference **only** when maintaining or migrating a codebase that pins
`"moonbitlang/async@0.22.x"` in `moon.mod`. For new async code, use
`references/async.md`.

## Inspecting pinned legacy interfaces

Fetch the exact pinned version with `moon fetch moonbitlang/async@<version>` and
inspect `.repos/moonbitlang/async/<version>/<subpkg>/pkg.generated.mbti` (see
the "API Lookup Rule" in `SKILL.md`).

## Incremental migration rules

From `moonbitlang/async` 0.22.7 onward, the registry library runs on core's
scheduler so packages in one program can migrate incrementally.

- **Types remain distinct** (`TaskGroup`, `@fs.File`, IO traits, `OSError` vs
  `OsError`): migrate any package that exposes those types together with its
  callers.
- **Audit `@os_error.OSError` catches**: when a package migrates to core
  `OsError`, old `catch` arms matching `@os_error.OSError` keep compiling and
  silently stop matching (and snapshot output drops the `OSError("...")`
  wrapper). Grep dependents (tests included) before migrating.
- **`Shared(x)` pipe ends are caller-owned**: when replacing raw pipe handles
  with `Shared(x)`, close the child-side endpoint right after `spawn` (and on
  spawn failure), or switch to `FeedFromParent` / `Collect`.

## API mapping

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
| `moonbitlang/core/async/shell` (`#deprecated`) | `@process.Cmd` pipelines (`left \| right`, `Cmd::sequence`) |
