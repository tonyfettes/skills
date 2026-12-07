#!/usr/bin/env python3
"""Verify moonbit skill docs and scripts against the installed moon toolchain.

Checks:
1. Static lint: broken references/...md links, bare ```mbt fences, known
   contradictory/obsolete spellings.
2. Checked doc blocks (```mbt check): compiles and runs every reference doc's
   checked examples with `moon test` (and `moon check` for JS/Wasm FFI blocks),
   failing on any compile/test error or `Warning (deprecated)`.
3. Standalone scripts (moonbit/scripts/*.mbtx): verifies `moon check
   --target native --deny-warn` and `moon fmt --check`.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SKILL_DIR = REPO_ROOT / "moonbit"
REFS_DIR = SKILL_DIR / "references"
SCRIPTS_DIR = SKILL_DIR / "scripts"

CORE_IMPORT_PATTERNS: list[tuple[str, str]] = [
    (r"@utf8\.", "moonbitlang/core/encoding/utf8"),
    (r"@debug\.", "moonbitlang/core/debug"),
    (r"@json\.", "moonbitlang/core/json"),
    (r"@list\.", "moonbitlang/core/list"),
    (r"@test\.", "moonbitlang/core/test"),
    (r"@async\.|\basync\s+test\b", "moonbitlang/core/async"),
    (r"@io\.", "moonbitlang/core/async/io"),
    (r"@fs\.", "moonbitlang/core/async/fs"),
    (r"@process\.", "moonbitlang/core/async/process"),
]


def run_cmd(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=True,
        check=False,
    )


def all_markdown_files() -> list[Path]:
    files = [SKILL_DIR / "SKILL.md"]
    files.extend(sorted(REFS_DIR.rglob("*.md")))
    return files


def extract_fenced_blocks(text: str, lang: str) -> list[tuple[int, str]]:
    """Extract top-level fenced blocks with exact info string `lang`."""
    blocks: list[tuple[int, str]] = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = re.match(r"^(`{3,})(.*)$", lines[i])
        if not m:
            i += 1
            continue
        fence = m.group(1)
        info = m.group(2).strip()
        start_line = i + 1
        body: list[str] = []
        i += 1
        while i < len(lines) and not re.match(rf"^{re.escape(fence)}\s*$", lines[i]):
            body.append(lines[i])
            i += 1
        i += 1
        if info == lang:
            blocks.append((start_line, "\n".join(body)))
    return blocks


def check_static_lint() -> list[str]:
    errors: list[str] = []
    md_files = all_markdown_files()

    for md in md_files:
        rel = md.relative_to(REPO_ROOT)
        text = md.read_text(encoding="utf-8")

        # 1. Verify references/...md links resolve
        for m in re.finditer(r"`(references/[a-zA-Z0-9_./-]+\.md)`", text):
            target = SKILL_DIR / m.group(1)
            if not target.is_file():
                errors.append(f"{rel}: broken reference `{m.group(1)}`")

        # 2. Disallow bare ```mbt fences (not compiled by current toolchain)
        bare_blocks = extract_fenced_blocks(text, "mbt")
        for line_no, _ in bare_blocks:
            errors.append(
                f"{rel}:{line_no}: bare ```mbt fence (use ```mbt check or ```mbt nocheck)"
            )

        # 3. Guard against regressions of previously fixed contradictions
        for line_no, line in enumerate(text.splitlines(), start=1):
            if "arg? : T?" in line:
                errors.append(f"{rel}:{line_no}: double-optional `arg? : T?` (use `arg? : T`)")
            if '"preferred-target"' in line:
                errors.append(
                    f"{rel}:{line_no}: obsolete `\"preferred-target\"` (use top-level `preferred_target`)"
                )
            if "goto-definition" in line and "no `goto-definition`" not in line:
                errors.append(f"{rel}:{line_no}: nonexistent `goto-definition` subcommand")
            if "@buffer.new" in line:
                errors.append(f"{rel}:{line_no}: deprecated `@buffer.new` example")
            if 'See "Access control" below' in line:
                errors.append(f"{rel}:{line_no}: broken internal pointer to Access control")
            if "taking `String`/`Bytes`/`Array` also accept `*View`" in line:
                errors.append(f"{rel}:{line_no}: inverted View implicit conversion direction")
            if "implicit_impl_as_method" in line:
                errors.append(
                    f"{rel}:{line_no}: obsolete warning 0079 (`implicit_impl_as_method`) reference"
                )

    return errors


def infer_core_imports(code: str) -> list[str]:
    imports: list[str] = []
    for pattern, pkg in CORE_IMPORT_PATTERNS:
        if re.search(pattern, code):
            imports.append(pkg)
    return imports


def write_moon_pkg(path: Path, imports: list[str], for_test: bool = True) -> None:
    if not imports:
        path.write_text("", encoding="utf-8")
        return
    entries = "\n".join(f'  "{pkg}",' for pkg in sorted(set(imports)))
    suffix = ' for "test"' if for_test else ""
    path.write_text(f"import {{\n{entries}\n}}{suffix}\n", encoding="utf-8")


def check_doc_code_blocks() -> tuple[list[str], int]:
    """Compile & test all ```mbt check blocks across references/."""
    errors: list[str] = []
    checked_files = 0

    with tempfile.TemporaryDirectory(prefix="moonbit-skill-verify-") as tmp:
        root = Path(tmp)

        # --- Native/portable reference docs ---
        native_mod = root / "native_docs"
        native_mod.mkdir()
        (native_mod / "moon.mod").write_text(
            'name = "verify/docs"\nversion = "0.1.0"\npreferred_target = "native"\n',
            encoding="utf-8",
        )

        # Special handling for js-wasm.md (contains both js and wasm extern blocks)
        js_blocks: list[str] = []
        wasm_blocks: list[str] = []

        for md in sorted(REFS_DIR.rglob("*.md")):
            text = md.read_text(encoding="utf-8")
            blocks = extract_fenced_blocks(text, "mbt check")
            if not blocks:
                continue
            checked_files += 1
            rel = md.relative_to(REFS_DIR)

            if rel == Path("ffi/js-wasm.md"):
                for _, body in blocks:
                    if 'extern "wasm"' in body or '= "math"' in body or '= "env"' in body:
                        wasm_blocks.append(body)
                    else:
                        js_blocks.append(body)
                continue

            pkg_name = re.sub(r"[^a-z0-9_]", "_", rel.with_suffix("").as_posix().lower())
            # testing.md's docstring example uses @stats.sum_array
            if rel == Path("testing.md"):
                pkg_name = "stats"
            # async.md imports moonbitlang/core/async, which would collide with pkg name `async`
            elif rel == Path("async.md"):
                pkg_name = "async_doc"

            pkg_dir = native_mod / pkg_name
            pkg_dir.mkdir(parents=True, exist_ok=True)
            joined = "\n\n".join(body for _, body in blocks)

            # toolchain.md contains `declare` stubs (checked via `moon check`, not `moon test`)
            # testing.md contains a docstring `mbt check` inside an outer `mbt check` block
            if rel == Path("toolchain.md"):
                (pkg_dir / "spec.mbt").write_text(joined + "\n", encoding="utf-8")
                write_moon_pkg(pkg_dir / "moon.pkg", infer_core_imports(joined), for_test=False)
            elif rel == Path("testing.md"):
                # First block is a #skip test; second block is a pub fn with a docstring test
                (pkg_dir / "doc_example.mbt").write_text(joined + "\n", encoding="utf-8")
                write_moon_pkg(pkg_dir / "moon.pkg", infer_core_imports(joined), for_test=False)
            else:
                (pkg_dir / f"{pkg_name}.mbt.md").write_text(text, encoding="utf-8")
                write_moon_pkg(pkg_dir / "moon.pkg", infer_core_imports(joined), for_test=True)

        res = run_cmd(["moon", "test", "--target", "native"], cwd=native_mod)
        output = res.stdout + "\n" + res.stderr
        if res.returncode != 0:
            errors.append(f"native doc tests failed:\n{output.strip()}")
        if "Warning (deprecated)" in output:
            dep_lines = [
                line for line in output.splitlines() if "deprecated" in line or ".mbt" in line
            ]
            errors.append(
                "deprecated warnings found in checked reference blocks:\n"
                + "\n".join(dep_lines[:30])
            )

        # --- JS / Wasm FFI blocks from ffi/js-wasm.md ---
        if js_blocks:
            js_mod = root / "js_docs"
            js_mod.mkdir()
            (js_mod / "moon.mod").write_text(
                'name = "verify/js_docs"\nversion = "0.1.0"\n', encoding="utf-8"
            )
            (js_mod / "moon.pkg").write_text("", encoding="utf-8")
            (js_mod / "ffi_js.mbt").write_text("\n\n".join(js_blocks) + "\n", encoding="utf-8")
            js_res = run_cmd(["moon", "check", "--target", "js"], cwd=js_mod)
            js_out = js_res.stdout + "\n" + js_res.stderr
            if js_res.returncode != 0 or "Warning (deprecated)" in js_out:
                errors.append(f"ffi/js-wasm.md (js blocks) failed:\n{js_out.strip()}")

        if wasm_blocks:
            wasm_mod = root / "wasm_docs"
            wasm_mod.mkdir()
            (wasm_mod / "moon.mod").write_text(
                'name = "verify/wasm_docs"\nversion = "0.1.0"\n', encoding="utf-8"
            )
            (wasm_mod / "moon.pkg").write_text("", encoding="utf-8")
            (wasm_mod / "ffi_wasm.mbt").write_text(
                "\n\n".join(wasm_blocks) + "\n", encoding="utf-8"
            )
            wasm_res = run_cmd(["moon", "check", "--target", "wasm"], cwd=wasm_mod)
            wasm_out = wasm_res.stdout + "\n" + wasm_res.stderr
            if wasm_res.returncode != 0 or "Warning (deprecated)" in wasm_out:
                errors.append(f"ffi/js-wasm.md (wasm blocks) failed:\n{wasm_out.strip()}")

    return errors, checked_files


def check_scripts() -> tuple[list[str], int]:
    errors: list[str] = []
    scripts = sorted(SCRIPTS_DIR.glob("*.mbtx"))
    for script in scripts:
        rel = script.relative_to(REPO_ROOT)
        chk = run_cmd(["moon", "check", "--target", "native", "--deny-warn", str(script)])
        if chk.returncode != 0:
            errors.append(f"{rel}: moon check --deny-warn failed:\n{(chk.stdout + chk.stderr).strip()}")
        fmt = run_cmd(["moon", "fmt", "--check", str(script)])
        if fmt.returncode != 0:
            errors.append(f"{rel}: moon fmt --check failed:\n{(fmt.stdout + fmt.stderr).strip()}")
    return errors, len(scripts)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--skip-moon",
        action="store_true",
        help="Run only static markdown lint without invoking moon",
    )
    args = parser.parse_args()

    all_errors: list[str] = []

    lint_errors = check_static_lint()
    all_errors.extend(lint_errors)
    print(f"[lint] {len(all_markdown_files())} markdown files checked — {len(lint_errors)} issue(s)")

    if not args.skip_moon:
        doc_errors, doc_count = check_doc_code_blocks()
        all_errors.extend(doc_errors)
        print(f"[docs] {doc_count} reference files with `mbt check` verified — {len(doc_errors)} issue(s)")

        script_errors, script_count = check_scripts()
        all_errors.extend(script_errors)
        print(f"[scripts] {script_count} .mbtx script(s) verified — {len(script_errors)} issue(s)")

    if all_errors:
        print("\nFAILURES:", file=sys.stderr)
        for err in all_errors:
            print(f"\n- {err}", file=sys.stderr)
        return 1

    print("\nAll checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
