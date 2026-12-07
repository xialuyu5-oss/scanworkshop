# Spec: capture, review, crop and filter flow

Your paths: `app/lib/features/capture/**`,
`app/lib/l10n/parts/capture_{zh,en,ja}.arb`, `app/test/capture/**`, and the
camera permission entries in `app/android/app/src/main/AndroidManifest.xml`
and `app/ios/Runner/Info.plist`. Do not edit `pubspec.yaml` (the `camera`
plugin is already a dependency); ask in your report if you need another package.

Already there, use as is: `lib/engine/*` (`ScanEngine` via `scanEngineProvider`,
`PageDraft`, `FakeScanEngine`), `lib/ui/tokens.dart`, `lib/ui/theme.dart`,
`lib/l10n/parts/common_*.arb`.

`lib/features/capture/scan_flow.dart` holds the four entry points the rest of
the app calls. They are stubs now. Implement them; keep the signatures.

All quads are normalised (0..1 of the image width and height).

## Camera screen (`startCameraFlow`)

Always dark, portrait-locked while open. Full-bleed preview. Over it: the
detected page outline (3 px stroke in `scanHighlight`, faint fill), a one-line
hint (point at a document / hold still / capturing), top bar with Close, Flash
(off, auto, torch) and Auto / Manual capture; bottom bar with the last page's
thumbnail and a count badge, the shutter (72 px ring) and "Done (n)".

- Live detection: `startImageStream` with `ImageFormatGroup.yuv420`; take the
  luma plane (`planes[0]`, mind `bytesPerRow`) and call
  `ScanEngine.detectDocumentLuma`. One detection in flight at a time, at most
  about 6 per second, frames in between are dropped.
- Frames arrive in sensor orientation. Map the quad to the upright preview
  with a pure function (rotation 0 / 90 / 180 / 270, front camera mirroring
  not needed) and to preview widget coordinates given the cover-fit crop.
- Auto capture: confidence at least 0.6 and every corner moving less than 2 %
  of the frame diagonal over about one second -> capture. Then wait until the
  page leaves or moves clearly before the next automatic capture, so one sheet
  is never captured twice. Keep this logic in a plain Dart class.
- Capture: `takePicture`, then `ScanEngine.importImage` into the app temp
  directory (this applies EXIF orientation), then `ScanEngine.detectDocument`
  on the still for the final quad (whole image when nothing is found). Short
  visual feedback. No shutter lag surprises: disable the button while saving.
- Handle: permission denied (explain, button to system settings is optional),
  no camera, camera in use, app paused / resumed (release and re-open the
  controller).

## Review screen (after "Done", and for `startImportFlow`, `editPageFlow`)

Pages in a `PageView` with "2 / 5". Each page shows its processed preview:
make one downscaled copy of the source (long edge 1600) and render previews
from that with `ScanEngine.renderPreview`, so switching filters is instant.
Actions: Crop, Rotate (90 degrees clockwise), Delete, Retake (camera flow
only), filter strip (Original, Enhance, Lighten, Greyscale, Black & white:
small live thumbnails of the current page, selected one outlined in the
accent colour), "Apply to all pages", brightness and contrast sliders behind
an Adjust button, and the primary button Save, which returns the drafts.
Leaving with unsaved pages asks for confirmation. From 1024 px wide the
filter strip and sliders move to a right-hand panel and the page is centred.

`startImportFlow(context, paths)` runs `detectDocument` on each file with a
progress indicator, then opens the review screen. `editPageFlow` opens it for
one page and returns the changed draft.

## Crop screen

The source image fitted in the screen, the area outside the quad dimmed, the
quad drawn in the accent colour. Four corner handles and four edge handles
(dragging an edge moves both of its corners), each with a touch target of at
least 44 px. While a handle is dragged, a magnifier shows the pixels under it
with a crosshair, placed away from the finger. Corners stay inside the image
and the quad stays convex with a minimum size. Choose automatic proportions or a portrait/landscape A4, US Letter or ID-1 preset.
Done saves the chosen proportions with the crop. Cancel discards both.
Buttons: Auto (run detection
again), Whole page, Cancel, Done. Mouse works the same; arrow keys nudge the
last handle touched.

## Tests

Pure-Dart unit tests: sensor-to-upright quad mapping for the four rotations,
cover-fit mapping to widget coordinates, the auto-capture stability class
(stable -> fires once; moving -> never; page leaves and returns -> fires
again), crop geometry (corner drag, edge drag, clamping, convexity, minimum
size). Widget tests with `FakeScanEngine`: tapping a filter calls
`renderPreview` and Save returns drafts with that filter; "Apply to all"
changes every draft; the crop screen returns the dragged quad. Camera hardware
is not available in tests: keep the camera behind a small interface so the
screen logic can be tested with a fake.
