# AGENTS.md

## Fork & Git Policy (Important)

- **Personal fork — do NOT upstream.** `cynomain/OpenSCQ30` is a personal, vibecoded fork of `Oppzippy/OpenSCQ30` and is **never** to be upstreamed.
- **Never** open PRs, push branches, or file issues against `Oppzippy/OpenSCQ30`.
- When creating pull requests with `gh`, always target this fork explicitly:
  ```bash
  gh pr create --repo cynomain/OpenSCQ30 --base master
  ```

### Keeping Downstream Updates Easy

Pulling updates downstream from `Oppzippy/OpenSCQ30` into this fork should remain low-friction and conflict-free:

- **Minimize edits to upstream-tracked files.** Prefer adding new files, modules, or helper functions rather than heavily modifying existing upstream code.
- **Keep fork-only additions isolated.** Place fork-specific docs, configs, and scripts in dedicated files (such as `AGENTS.md` and `.agents/`) rather than mixing them into upstream files like `README.md`, `justfile`, or CI workflows unless necessary.
- **Avoid unrelated churn.** Do not reformat, rename, reorder, or refactor untouched upstream code. Keep diffs narrowly scoped to the task.
- **Use small, focused commits.** Keep fork changes cleanly separated so merging or rebasing upstream `Oppzippy/OpenSCQ30` updates is straightforward and any conflicts are easy to resolve.

## Project Overview

OpenSCQ30 is a Rust workspace (plus an Android Kotlin/Gradle app) for controlling Soundcore headphones and earbuds.

### Workspace Layout

- `lib/` (`openscq30-lib`): Core Bluetooth/RFCOMM protocol, device definitions, packet parsing, and SQLite storage.
- `lib-macros/`, `lib-has/`: Procedural macros and `Has` derive utilities for device state structs.
- `cli/` (`openscq30-cli`): Command-line interface (`openscq30`).
- `gui/` (`openscq30-gui`): Desktop GUI built with `libcosmic`.
- `android/`: Android app using Gradle/Kotlin + UniFFI Rust bindings (`uniffi-bindgen/`).
- `i18n/`, `i18n-macros/`: Fluent localization crates.
- `docs/`: Platform build instructions and [`docs/development.md`](docs/development.md) (guide for adding new Soundcore devices).

## Development Environment

- Environment setup is automated via `.agents/environment.json` (installs `pkg-config`, `libdbus-1-dev`, `libxkbcommon-dev`, `shellcheck`, `fd-find`, `just`, and runs `cargo fetch`).
- Task runner: `just` (run `just --list` to see all recipes).
- Tool versions used by CI are tracked in `.build-tool-versions`.

## Common Commands

### Tests

- Run Rust library, CLI, and GUI tests:
  ```bash
  just lib::test
  just cli::test
  just gui::test
  ```
- Run all tests including Android Gradle unit tests:
  ```bash
  just test
  ```

### Builds

Use the `-fast` recipes for local builds (full release uses LTO and is slow):

```bash
just build-cli-fast   # outputs build-output/openscq30
just build-gui-fast   # outputs build-output/openscq30-gui
```

### Formatting & Linting

```bash
just format
just format-check
just shellcheck
```

Note: `[workspace.lints.clippy]` in `Cargo.toml` enables strict clippy warnings across the workspace.
