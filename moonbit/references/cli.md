# MoonBit CLI, Env & Paths

Command-line argument parsing (`@argparse`), process/environment/entropy APIs
(`@env`), and filesystem paths (`@path`). All three packages require explicit
`moon.pkg` imports (warning `core_package_not_imported`, 0071). Standard streams
(`stdin`, `stdout`, `stderr`) and `println` / `eprintln` are in the prelude and
need no import.

## Argument parsing: `@argparse`

`moonbitlang/core/argparse` is declarative and clap-style: describe the command,
then read typed results from `Matches`:

```mbt nocheck
// moon.pkg: import { "moonbitlang/core/argparse" }
let cmd = @argparse.Command(
  "mytool",
  flags=[@argparse.FlagArg("verbose", short='v', long="verbose")],
  options=[@argparse.OptionArg("output", short='o', long="output")],
  positionals=[
    @argparse.PositionArg("patterns", num_args=@argparse.ValueRange(lower=1)),
  ],
)
let m = cmd.parse(argv=args[:])       // -> Matches raise (or `parse_outcome` for non-raising ParseOutcome)
let verbose = m.flags.get("verbose").unwrap_or(false)
let output = m.values.get("output").map(vs => vs[0])
let patterns = m.values.get("patterns").unwrap_or([])
```

- `Command::parse(argv?, env?) -> Matches raise` raises on unknown flags,
  missing option values, or arity violations; use `Command::parse_outcome` when
  you want a non-raising `ParseOutcome` value instead.
- Results live in `Matches.flags : Map[String, Bool]` and
  `Matches.values : Map[String, Array[String]]` (both options and positionals).
- Also supported (`moon ide doc "@argparse"`): subcommands
  (`Command(subcommands=[...])` → `Matches.subcommand`), env-var fallbacks
  (`env=`), defaults, arg groups (`requires`/`conflicts_with`), auto
  `--help`/`--version`.

## Process, environment, and OS entropy: `@env`

`moonbitlang/core/env`:

- `args() -> Array[String]`, `current_dir() -> String?`
- `get_env_var(String) -> String?`, `get_env_vars() -> Map[String, String]`,
  `set_env_var(k, v)`, `unset_env_var(k)`
- `exit(code : Int32) -> T` — terminate process with exit code
- `rand(n : Int32) -> Bytes?` — OS cryptographic random bytes (native/JS/Wasm;
  `None` on `wasm-gc` or failure)
- `now() -> UInt64` — current timestamp

## Paths: `@path`

`moonbitlang/core/path`:

- Construct with `@path.Path(String)` (`pub(all) struct Path(String)`), join
  with `p / "sub"` (`Div`) or `p.join(other)`.
- Inspect & normalize: `dirname()`, `basename() -> StringView`,
  `extname() -> StringView`, `is_absolute()`, `normalize()`, `to_string()`.
- Resolve against cwd/base: `resolve() -> Path raise ResolveError`,
  `relative(base~) -> Path raise ResolveError`.
- Platform constants: `@path.sep : Char`, `@path.delimiter : Char`.
