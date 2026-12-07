# ScanWorkshop — Contributor Engineering Guidelines

ScanWorkshop is a local-first document scanner: capture on iOS/Android, edit on Windows/macOS/Linux. It consists of a Flutter app (`app/`) built on top of a Rust core (`core/`).

## Repository Layout

| Path | Responsibility |
| --- | --- |
| `core/crates/scan-types` | Shared plain types (`Point`, `Quad`, `TextLine`) |
| `core/crates/scan-imaging` | Image decode, document edge detection, perspective warp, filters |
| `core/crates/scan-pdf` | Image and searchable PDF writer |
| `core/crates/scan-ocr` | On-device OCR (PP-OCRv5 ONNX models via pure-Rust runtime) |
| `app/rust` | `flutter_rust_bridge` API (`src/api/scan.rs`); generated Dart bindings live in `app/lib/src/rust` |
| `app/lib/engine` | `ScanEngine` interface, Rust-backed and fake implementations, `PageDraft` |
| `app/lib/ui` | Design tokens (`SwColors`, `SwSpace`, `SwRadius`, `SwBreakpoints`) and `buildTheme` |
| `app/lib/app`, `app/lib/data`, `app/lib/features/*` | App shell, SQLite/Drift repository, feature modules (`capture`, `document`, `export`, `library`, `ocr`, `settings`) |
| `app/lib/l10n/parts` | Per-feature localisation ARB files (`<feature>_zh.arb`, `_en.arb`, `_ja.arb`) |
| `docs/specs` | Component specifications and contracts |
| `docs/architecture` | Architecture overview and technical decisions |

Do not edit generated files (`app/lib/src/rust/**`, `app/lib/l10n/app_*`, `*.g.dart`) by hand.

## Dependency Licence Policy (Hard Rule)

Every dependency, model and asset bundled with ScanWorkshop must be permissively licensed:

- **Allowed**: `MIT`, `Apache-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Zlib`, `0BSD`, `BSL-1.0`, `CC0-1.0`, `Unlicense`, `Unicode-3.0` / `Unicode-DFS-2016`.
- **Forbidden**: `GPL`, `AGPL`, `LGPL`, `MPL`, `EPL`, `CDDL`, `SSPL`, `"non-commercial"` or `"research only"` third-party licences, and any unlabelled/unlicensed package.
- Check both direct dependencies **and their transitive dependency trees**.
- Only add package versions published at least 7 days ago, and pin standard semver ranges (never `*` or open `>=`).
- Do not copy code from GPL/LGPL/AGPL projects or third-party proprietary products.

## Engineering Rules

- **Offline by design**: No network calls, telemetry, analytics, ads, remote config or file access outside caller-specified paths. User documents, photos and OCR results must never leave the device unless explicitly exported or shared by the user.
- **Rust core**: Library crates must return `Result` with typed errors; never panic on malformed input and never print to stdout/stderr.
- **Unsafe code**: Avoid `unsafe` unless strictly necessary; document the safety invariant in a comment whenever it is used.
- **Documentation**: Public APIs carry concise doc comments stating what callers need to know. Avoid comments that merely narrate the code.
- **Deterministic tests**: Unit and widget tests must require no network access, physical camera or external native services. Keep binary test fixtures under 100 KB.

## Flutter Conventions

- **Toolchain**: Flutter 3.47+ (Dart 3.13+) and Rust stable (pinned in `rust-toolchain.toml`).
- **Windows symlink workaround**: On Windows machines without symlink privileges, run `python tools/win_plugin_links.py` from the repository root before `flutter pub get`.
- **State, routing and icons**: Use `flutter_riverpod` 3 (plain `Notifier` / `AsyncNotifier` providers, no code generation), `go_router` and `lucide_icons_flutter`.
- **Design tokens**: Always source colours, spacing and radii from `app/lib/ui/tokens.dart` (`context.sw.bgSurface`, `SwSpace.s16`, `SwRadius.md`) and typography from `Theme.of(context).textTheme`. Never hard-code colours or font sizes inside feature widgets.
- **Responsive layout**: Adapt across `SwBreakpoints` (phone below 600 px, navigation rail from 600 px, three-pane layout from 1024 px). Every screen must work cleanly at 360 px and 1440 px widths in both light and dark themes.
- **Accessibility**: Every interactive control needs a tooltip or semantic label, and touch targets must be at least 44 px.
- **Widget tests**: Override `scanEngineProvider` with `FakeScanEngine`.

## Localisation Strings

- User-visible text must never be hard-coded in widgets.
- Each feature owns three files in `app/lib/l10n/parts/`: `<feature>_zh.arb` (template), `<feature>_en.arb` and `<feature>_ja.arb`.
- Prefix every key with its feature name (for example `libraryEmptyTitle`).
- After editing any part file, run from the repository root and `app/`:

```sh
python tools/merge_arb.py
cd app && flutter gen-l10n
```

`merge_arb.py` fails on duplicate keys or missing translations. Keep strings plain, short and factual — no exclamation marks and no marketing hype. Chinese is the reference wording.

## Verification Commands

### Rust (from `core/`)

Fetch OCR models first if running model accuracy tests (`python tools/fetch_models.py` from the repository root):

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

### Flutter (from `app/`)

```sh
flutter analyze --no-pub
flutter test --no-pub
```

### Licence Checks (from repository root)

```sh
cargo deny --manifest-path core/Cargo.toml check licenses sources
python tools/list_licenses.py --check
```
