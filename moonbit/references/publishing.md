# Publishing & Dependency Tooling

Publishing modules to mooncakes.io and binary/toolchain commands. Day-to-day
`moon add`/`remove`/`update`/`search`/`view`/`fetch`/`tree` live in
`project-config.md`.

## Account & pre-publish checklist

Run `moon register` (or `moon login`) once — saves token to
`$MOON_HOME/credentials.json` (default `~/.moon`); check with `moon whoami`.

1. **Name & semver**: `username/module` + `MAJOR.MINOR.PATCH` (mooncakes uses
   minimal version selection).
2. **Metadata** in `moon.mod`: `license` (SPDX, e.g. `"Apache-2.0"`),
   `keywords`, `repository`, `description`, `readme` (`"README.mbt.md"`).
3. **Visibility**: omit `private` (or set `private = false`) for public
   publication; `private = true` requests restricted registry visibility
   (checked by the registry).
4. **Verify archive & checks**: run `moon package --list`, `moon fmt`,
   `moon info`, `moon test`. `moon package` / `moon publish` run `moon check`
   and include fresh `pkg.generated.mbti` files.

```sh
moon publish --dry-run  # preview without uploading
moon publish            # push to mooncakes.io (in moon.work, use `moon -C mod_a publish`)
```

## Publish filtering: `.moonignore` / `.gitignore`

Control published files exclusively via `.gitignore` / `.moonignore` (same
syntax; `.moonignore` **replaces** `.gitignore` in the same directory). To keep
a subset of an ignored directory, ignore its contents and re-include the subset:

```
# .moonignore
build/*
!build/assets/
```

Details that bite:

- Because `.moonignore` replaces the same directory's `.gitignore`, repeat any
  entries you still need — a comment-only `.moonignore` exposes files
  `.gitignore` had hidden.
- Anchoring follows gitignore rules: `sidecar/` also drops `internal/sidecar/`;
  write `/sidecar/` for top-level only.
- A `moon.work` listing member directories stays in the zip, so excluding a
  member (`tests/`, `examples/`) breaks consumers with
  `failed to resolve workspace member` — exclude `/moon.work` as well, or keep
  the members in.

Confirm with `moon package --list` (and inspect `_build/publish/<user>-<module>-<version>.zip`
with `unzip -lv` to check download size).

## Binary & toolchain tooling

- **`scripts.postadd` is being retired**: dependencies no longer run `postadd`
  automatically on `moon add` (`moon run-postadd` exists only as a temporary
  compatibility command). Use `--moonbit-unstable-prebuild` (`project-config.md`)
  for native build setup instead.
- `moon deprecate <user/module> --reason "..."` (`--undo`, `--dry-run`) —
  advisory deprecation across all published versions.
- `moon install <source>` — install an executable package
  (`pkgtype(kind: "executable")`) globally to `$MOON_HOME/bin/` (override with
  `--bin <dir>`). Source: local path, git URL (`--rev`/`--branch`/`--tag`), or
  registry `user/module/pkg[@version]` (append `/...` for all executables).
- `moon upgrade [--dev] [-f]` — upgrades the **toolchain** (`moon`/`moonc`),
  not module dependencies.
