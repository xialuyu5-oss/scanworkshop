# ScanWorkshop

ScanWorkshop (扫描工坊) is an on-device document scanner, currently at version 0.1.0. It targets capture on iOS and Android phones and tablets, and editing on Windows, macOS and Linux. It requires no account, shows no ads, adds no export watermark and does not upload documents automatically. [中文版](README.md)

## Screen designs

The library, camera, review and desktop editor shown here are design mock-ups from the Figma file, not screenshots of the running app. [Figma design](https://www.figma.com/design/CExh76OvpXc5ZczyHg3dzD)

<p>
  <img src="docs/design/screens/phone-library.png" width="240" alt="Phone library design">
  <img src="docs/design/screens/phone-capture.png" width="240" alt="Phone camera design">
  <img src="docs/design/screens/phone-review.png" width="240" alt="Phone review and filter design">
</p>

![Desktop editor design](docs/design/screens/desktop-editor.png)

## What works in v0.1

The v0.1 feature set is free. The app, core and CLI currently expose different parts of it. [Feature matrix](docs/product/feature-matrix.md)

| Task | Current implementation |
| --- | --- |
| Capture and import | The mobile camera flow includes live edge detection, automatic capture when stable, multi-page capture and retakes. Camera hardware is untested. On mobile and desktop, use the file dialog to import images or rasterize a PDF page by page. Desktop drag-and-drop import is unavailable. |
| Crop and adjust | Drag any corner or edge with a magnifier to correct perspective. Choose original, enhanced, lightened, grayscale or black and white, or adjust brightness and contrast. |
| Organize | Rotate, reorder, delete or append pages. Browse folders in a list or grid and search titles or saved OCR text. The app has Chinese, English and Japanese interfaces and light and dark themes. |
| Recognize text | Open text recognition from Tools to read and copy text from an image. The app and CLI use PP-OCRv5 locally without a usage quota, targeting simplified and traditional Chinese, Japanese and English. |
| Export and share | From the library or an open document, export a PDF, searchable PDF, JPG or TXT. Choose a save location on desktop or use the system share sheet to save or share on mobile. The CLI also writes image-only and searchable PDFs from one or more images. |
| Edit PDFs | The app can merge PDFs. The CLI can also extract or reorder selected pages to split a file, and rotate selected pages. |
| Lay out ID cards | Select the front and back in the ID card copy tool under Tools. It places both sides at physical size on one A4 page and saves it to the library. |
| Automate | The desktop CLI, `scanworkshop`, exposes scanning, corner detection, OCR and PDF page operations for batch jobs. |

## Comparison

These terms come from the repository's December 5, 2026 research. Account benefits can vary by region and date. [Competitive analysis](docs/product/competitive-analysis.md) · [Sources](docs/product/sources.md)

| Product | Free tier | OCR limits | Free export watermark | Ads | Processing | Platforms |
| --- | --- | --- | --- | --- | --- | --- |
| ScanWorkshop | v0.1 scope above | No quota | None | None | Scanning and OCR on device | iOS, Android, Windows, macOS and Linux targeted. See verification below. |
| CamScanner | Scan, save, share | About 10 uses on basic accounts, 1,000/month for members in the research | Usually present, with a removal option for US basic accounts | Yes | Account-based cloud sync. Processing location by feature unverified. | iOS and Android among others. Desktop coverage unverified. |
| Genius Scan | Unlimited scans | OCR requires Ultra. Quota unspecified. | None | None | Basic scanning works offline | Full platform list unspecified in the comparison |

## Verification

The orchestrator reports that Linux CI on GitHub Actions passed Rust workspace formatting, Clippy, tests (including the OCR model test) and cargo-deny. The Flutter job passed analysis, 65 tests and the licence gate. A manual app launch uses the Rust engine. Automated app tests for OCR, export and ID card copy use `FakeScanEngine`. [CI configuration](.github/workflows/ci.yml) · [App tests](app/test/)

In a separate Windows evaluation, the CLI processed the same **24 rendered document photos** before and after tuning. OCR was scored on text extracted from the output PDFs. [Evaluation report](docs/process/eval-report.md)

| Metric | Before | After |
| --- | ---: | ---: |
| Page quadrilaterals detected | 24/24 | 24/24 |
| Mean corner error as a share of the image diagonal | 0.443% | 0.028% |
| OCR character accuracy | 90.242% | 99.510% |
| Mean time for detection and scanning in the paired rerun | 1.028 s/image | 1.058 s/image |

The orchestrator launched a Windows debug build of the full app on the development machine. The window opened and the database was created. No feature was exercised by hand.

- No run on a real phone or evaluation with real camera photos.
- None of the five platforms’ release packages has been installed or run. iOS sideloading is untried.
- No trademark search or pricing test with users. [Naming record](docs/product/naming.md)

## Install or build

The orchestrator reports that the release workflow built all five targets once from an earlier commit. Sizes below are approximate. [Release workflow](.github/workflows/release.yml) · [Sideloading guide](docs/distribution/sideloading.md)

| Platform | Output from that build | Size |
| --- | --- | --- |
| Android | One APK each for arm64-v8a, armeabi-v7a and x86_64 | 48–58 MB each |
| iOS | Unsigned IPA | 32 MB artifact |
| macOS | DMG | 61 MB |
| Linux | AppImage and deb | 65 MB combined |
| Windows | Installer and portable ZIP | 71 MB combined |

For the app, use Flutter 3.47.7, Rust 1.97.1 and the target platform's native toolchain. Start at the repository root. On Windows without symlink privileges, run `python tools/win_plugin_links.py` from the root before `flutter pub get`.

```sh
python tools/fetch_models.py --dest app/assets/models/ppocrv5
cd app
flutter pub get
```

From `app/`, choose the command for your target. The release workflow lists the required host tools and Rust targets.

| Target | Build command |
| --- | --- |
| Android | `flutter build apk --release --split-per-abi` |
| iOS (macOS host) | `flutter build ios --release --no-codesign` |
| Windows | `flutter build windows --release` |
| macOS | `flutter build macos --release` |
| Linux | `flutter build linux --release` |

For the **CLI**, start at the repository root. The examples print page corners as JSON and create a two-page searchable PDF. Supply your own images. On Windows the executable is `.\target\release\scanworkshop.exe`.

```sh
python tools/fetch_models.py --dest app/assets/models/ppocrv5
cd core
cargo build --release -p scan-cli
./target/release/scanworkshop detect page1.jpg
./target/release/scanworkshop scan page1.jpg page2.jpg --ocr --models ../app/assets/models/ppocrv5 -o document.pdf
```

## Repository and licences

| Path | Contents |
| --- | --- |
| [core/crates/](core/crates/) | Shared types, imaging, OCR, PDF and CLI |
| [app/lib/](app/lib/) · [app/rust/](app/rust/) | Flutter UI, local storage and Rust bridge |
| [tools/](tools/) · [packaging/](packaging/) | Model fetcher, evaluation, licence checks and packaging |
| [docs/architecture/](docs/architecture/) · [docs/specs/](docs/specs/) | Architecture, data flow and work package contracts |
| [Development workflow](docs/process/workflow.md) | Agent assignments and acceptance checks |

The code is under the PolyForm Noncommercial 1.0.0 licence: free for personal and noncommercial use, commercial use requires a separate licence. The repository is currently private. [Project repository](https://github.com/xialuyu5-oss/scan-workshop)

Only allowlisted permissive dependencies may ship. Removing `file_picker` and `desktop_drop` removed the MPL-2.0 `dbus` dependency from the lockfile. File dialogs use `file_selector`. The licence gate (`python tools/list_licenses.py --check`) passes for 207 Rust packages, 139 Dart packages and five assets or SDKs. [Third-party licences](THIRD_PARTY_LICENSES.md) · [Rust policy](deny.toml)

The main Android manifest requests camera access and removes audio recording, external storage read/write and network-state permissions during manifest merging. It declares no `INTERNET` permission. [Android manifest](app/android/app/src/main/AndroidManifest.xml)
