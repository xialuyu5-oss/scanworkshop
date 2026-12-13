# ScanWorkshop

**English** · [简体中文](README.md) · [日本語](README.ja.md) · **[Gallery](https://crazysop.github.io/projects/scanworkshop/)**

<a href="https://crazysop.github.io/projects/scanworkshop/"><img align="right" src=".github/rootseeker.png" width="80" alt="ScanWorkshop"></a>

`Noncommercial source` · Rust · Flutter · PP-OCRv5

**Scan a page, correct perspective and search the text in the exported PDF.**

Fetch the OCR models before building. Recognition runs on the device. Commercial use requires a separate license.

> In v0.1.0 and earlier, exported files may retain cropped pixels or hidden text. Cropping is not redaction.

[Export advisory](docs/security/advisory-2026-001-crop-text-layer.md) · [OCR models](app/assets/models/ppocrv5/README.md)

ScanWorkshop is a local-first document scanner. It targets document capture on iOS and Android phones and tablets, and organizing, editing and exporting on Windows, macOS and Linux. Image processing and text recognition run on-device. It requires no account, contains no ads, adds no export watermarks and does not upload documents automatically.

> **Source-Available Notice**: This repository publishes source code under the [PolyForm Noncommercial 1.0.0](LICENSE) licence. **It is not OSI-approved open source software.** Personal and noncommercial use is free; any commercial use (including internal business document workflows) requires a separate commercial licence. See [COMMERCIAL.md](COMMERCIAL.md).

## Screen Designs

The images below are design mock-ups showing the mobile library, camera capture, review screen and desktop editor. They are not runtime screenshots.

<p>
  <img src="docs/design/screens/phone-library.png" width="240" alt="Phone library design">
  <img src="docs/design/screens/phone-capture.png" width="240" alt="Phone camera design">
  <img src="docs/design/screens/phone-review.png" width="240" alt="Phone review and filter design">
</p>

![Desktop editor design](docs/design/screens/desktop-editor.png)

## Public Edition Features (v0.1)

The public edition provides core scanning, editing, on-device OCR and document export. See the [Feature Matrix](docs/product/feature-matrix.md) for details.

| Area | Public Edition Capabilities |
| --- | --- |
| Capture and import | Mobile camera scanning with live edge detection, automatic capture when stable, multi-page capture and retakes. Both mobile and desktop support importing images (JPEG, PNG, WebP, BMP, TIFF, GIF) and rasterizing PDFs page by page via the file picker. Desktop drag-and-drop and camera capture are not supported. |
| Crop and adjust | Drag corners or edges with a magnifier to align paper boundaries and correct perspective, with optional paper aspect-ratio locking. Five filters (Original, Enhanced, Lightened, Grayscale, Black & White; shadow removal is included in Enhanced and Grayscale) plus brightness and contrast controls. |
| Organize and search | Rotate, reorder, delete and append pages. Browse folders in list or grid view and search by document title or recognized text. |
| On-device OCR | Local PP-OCRv5 inference with no usage quota and no internet connection, targeting Simplified Chinese, Traditional Chinese, Japanese and English. |
| Export and share | Export standard PDFs, searchable PDFs (with an invisible text layer), per-page JPGs and PNGs without watermarks. Choose a destination on desktop or use the system share sheet on mobile. |
| Interface and theme | Chinese, English and Japanese UI with light and dark themes. |

> Note: Real-device camera testing and platform installer verification are still in progress. Review [Security Advisory SWSA-2026-001](docs/security/advisory-2026-001-crop-text-layer.md) regarding known issues in v0.1.0.

## Public vs. Commercial Full Edition

Alongside this source-available core edition, a commercial full edition of ScanWorkshop adds workflow automation, document utilities and commercial licensing. See [COMMERCIAL.md](COMMERCIAL.md) for details.

| Feature | Public Edition (PolyForm Noncommercial) | Commercial Full Edition |
| --- | :---: | :---: |
| Camera scan, perspective crop, filters and adjustments | ✓ | ✓ |
| Library, folders and full-text search | ✓ | ✓ |
| On-device multilingual OCR (PP-OCRv5) | ✓ | ✓ |
| Export PDF, searchable PDF, JPG, PNG | ✓ | ✓ |
| Chinese / English / Japanese UI and light / dark themes | ✓ | ✓ |
| ID card A4 layout and custom templates | — | ✓ |
| PDF merge, split (page selection/reorder) and rotate | — | ✓ |
| Long-image stitching and plain text (TXT) export | — | ✓ |
| Desktop CLI tool (`scanworkshop`) for batch processing | — | ✓ |
| Commercial use rights and upcoming pro features | — | ✓ |

## Privacy and Security Boundaries

- **Offline processing**: Image decoding, perspective correction, filters, PP-OCRv5 OCR and PDF writing all run locally on the device.
- **No telemetry or accounts**: No ads, analytics or crash-reporting SDKs, and no user accounts. Documents and images leave the app only when you explicitly export or share them.
- **Minimal permissions**: The main Android manifest declares only camera access, omits `INTERNET`, and strips audio recording, external storage read/write and network-state permissions during manifest merging.
- See [SECURITY.md](SECURITY.md) for vulnerability reporting and published advisories.

## Building from Source

Requires Flutter 3.47+ (tested on 3.47.7 / Dart 3.13+), Rust stable (pinned in `rust-toolchain.toml`), Python 3 and the native toolchain for your target platform.

### 1. Fetch OCR Models and Dependencies

Start from the repository root. On Windows machines without symlink privileges, run `python tools/win_plugin_links.py` before `flutter pub get`.

```sh
python tools/fetch_models.py --dest app/assets/models/ppocrv5
cd app
flutter pub get
```

### 2. Build for Your Target Platform

From `app/`, run the build command for your target:

| Target | Command |
| --- | --- |
| Android | `flutter build apk --release --split-per-abi` |
| iOS (macOS host) | `flutter build ios --release --no-codesign` |
| Windows | `flutter build windows --release` |
| macOS | `flutter build macos --release` |
| Linux | `flutter build linux --release` |

See the [Sideloading Guide](docs/distribution/sideloading.md) for installing standalone release packages.

## Repository Layout and Documentation

| Path | Contents |
| --- | --- |
| [core/crates/](core/crates/) | Rust core crates: `scan-types`, `scan-imaging`, `scan-pdf`, `scan-ocr` |
| [app/lib/](app/lib/) · [app/rust/](app/rust/) | Flutter UI, local storage and `flutter_rust_bridge` bindings |
| [tools/](tools/) · [packaging/](packaging/) | Model fetcher, l10n merge, licence checks and packaging scripts |
| [docs/architecture/overview.md](docs/architecture/overview.md) | Architecture and data flow |
| [docs/specs/](docs/specs/) | Component specifications |
| [AGENTS.md](AGENTS.md) | Contributor engineering rules and verification commands |
| [SECURITY.md](SECURITY.md) | Security policy and advisories |
| [COMMERCIAL.md](COMMERCIAL.md) | Commercial licensing and full edition overview |
| [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) · [deny.toml](deny.toml) | Third-party permissive licences and Rust licence policy |


**Verification resources** · [App tests](app/test/) · [CI workflow](.github/workflows/ci.yml) · [Release workflow](.github/workflows/release.yml) · [Android manifest](app/android/app/src/main/AndroidManifest.xml) · [Architecture](docs/architecture/)

---

[← RootSeeker · All projects](https://github.com/xialuyu5-oss/xialuyu5-oss/blob/main/README.md)
