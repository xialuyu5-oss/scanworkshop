import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/quad_geometry.dart';

void main() {
  group('mapSensorQuadToUpright', () {
    const sampleQuad = ScanQuad(
      tl: ScanPoint(x: 0.2, y: 0.1),
      tr: ScanPoint(x: 0.8, y: 0.15),
      br: ScanPoint(x: 0.75, y: 0.85),
      bl: ScanPoint(x: 0.15, y: 0.8),
    );

    void expectPointClose(ScanPoint actual, ScanPoint expected) {
      expect(actual.x, closeTo(expected.x, 1e-6));
      expect(actual.y, closeTo(expected.y, 1e-6));
    }

    test('rotation 0 keeps coordinates and corner order unchanged', () {
      final mapped = mapSensorQuadToUpright(sampleQuad, 0);
      expectPointClose(mapped.tl, sampleQuad.tl);
      expectPointClose(mapped.tr, sampleQuad.tr);
      expectPointClose(mapped.br, sampleQuad.br);
      expectPointClose(mapped.bl, sampleQuad.bl);
    });

    test('rotation 90 rotates clockwise and updates corner roles', () {
      final mapped = mapSensorQuadToUpright(sampleQuad, 90);
      // (x, y) -> (1 - y, x), and sensor bl becomes upright tl.
      expectPointClose(mapped.tl, const ScanPoint(x: 0.2, y: 0.15));
      expectPointClose(mapped.tr, const ScanPoint(x: 0.9, y: 0.2));
      expectPointClose(mapped.br, const ScanPoint(x: 0.85, y: 0.8));
      expectPointClose(mapped.bl, const ScanPoint(x: 0.15, y: 0.75));

      final full = mapSensorQuadToUpright(fullQuad, 90);
      expectPointClose(full.tl, fullQuad.tl);
      expectPointClose(full.tr, fullQuad.tr);
      expectPointClose(full.br, fullQuad.br);
      expectPointClose(full.bl, fullQuad.bl);
    });

    test('rotation 180 rotates 180 degrees and updates corner roles', () {
      final mapped = mapSensorQuadToUpright(sampleQuad, 180);
      // (x, y) -> (1 - x, 1 - y), and sensor br becomes upright tl.
      expectPointClose(mapped.tl, const ScanPoint(x: 0.25, y: 0.15));
      expectPointClose(mapped.tr, const ScanPoint(x: 0.85, y: 0.2));
      expectPointClose(mapped.br, const ScanPoint(x: 0.8, y: 0.9));
      expectPointClose(mapped.bl, const ScanPoint(x: 0.2, y: 0.85));

      final full = mapSensorQuadToUpright(fullQuad, 180);
      expectPointClose(full.tl, fullQuad.tl);
      expectPointClose(full.tr, fullQuad.tr);
      expectPointClose(full.br, fullQuad.br);
      expectPointClose(full.bl, fullQuad.bl);
    });

    test('rotation 270 rotates 270 degrees clockwise and updates corner roles', () {
      final mapped = mapSensorQuadToUpright(sampleQuad, 270);
      // (x, y) -> (y, 1 - x), and sensor tr becomes upright tl.
      expectPointClose(mapped.tl, const ScanPoint(x: 0.15, y: 0.2));
      expectPointClose(mapped.tr, const ScanPoint(x: 0.85, y: 0.25));
      expectPointClose(mapped.br, const ScanPoint(x: 0.8, y: 0.85));
      expectPointClose(mapped.bl, const ScanPoint(x: 0.1, y: 0.8));

      final full = mapSensorQuadToUpright(fullQuad, 270);
      expectPointClose(full.tl, fullQuad.tl);
      expectPointClose(full.tr, fullQuad.tr);
      expectPointClose(full.br, fullQuad.br);
      expectPointClose(full.bl, fullQuad.bl);
    });

    test('uprightPreviewSize swaps dimensions on 90 and 270', () {
      const sensor = Size(1280, 720);
      expect(uprightPreviewSize(sensor, 0), const Size(1280, 720));
      expect(uprightPreviewSize(sensor, 90), const Size(720, 1280));
      expect(uprightPreviewSize(sensor, 180), const Size(1280, 720));
      expect(uprightPreviewSize(sensor, 270), const Size(720, 1280));
    });
  });

  group('cover-fit mapping', () {
    test('maps identically when content and widget aspect ratios match', () {
      final offsets = mapUprightQuadToCoverWidget(
        fullQuad,
        contentSize: const Size(720, 1280),
        widgetSize: const Size(360, 640),
      );
      expect(offsets[0].dx, closeTo(0, 1e-6));
      expect(offsets[0].dy, closeTo(0, 1e-6));
      expect(offsets[2].dx, closeTo(360, 1e-6));
      expect(offsets[2].dy, closeTo(640, 1e-6));
    });

    test('crops left and right when content is wider than widget', () {
      // Content 1000x1000 (1:1) inside widget 400x800 (1:2).
      // Scale = 0.8 -> scaled 800x800, offsetX = -200, offsetY = 0.
      final center = mapUprightPointToCoverWidget(
        const ScanPoint(x: 0.5, y: 0.5),
        contentSize: const Size(1000, 1000),
        widgetSize: const Size(400, 800),
      );
      expect(center.dx, closeTo(200, 1e-6));
      expect(center.dy, closeTo(400, 1e-6));

      final leftEdge = mapUprightPointToCoverWidget(
        const ScanPoint(x: 0.0, y: 0.25),
        contentSize: const Size(1000, 1000),
        widgetSize: const Size(400, 800),
      );
      expect(leftEdge.dx, closeTo(-200, 1e-6));
      expect(leftEdge.dy, closeTo(200, 1e-6));

      final visibleLeft = mapUprightPointToCoverWidget(
        const ScanPoint(x: 0.25, y: 1.0),
        contentSize: const Size(1000, 1000),
        widgetSize: const Size(400, 800),
      );
      expect(visibleLeft.dx, closeTo(0, 1e-6));
      expect(visibleLeft.dy, closeTo(800, 1e-6));
    });

    test('crops top and bottom when content is taller than widget', () {
      // Content 600x1200 (1:2) inside widget 600x600 (1:1).
      // Scale = 1.0 -> scaled 600x1200, offsetX = 0, offsetY = -300.
      final center = mapUprightPointToCoverWidget(
        const ScanPoint(x: 0.5, y: 0.5),
        contentSize: const Size(600, 1200),
        widgetSize: const Size(600, 600),
      );
      expect(center.dx, closeTo(300, 1e-6));
      expect(center.dy, closeTo(300, 1e-6));

      final topEdge = mapUprightPointToCoverWidget(
        const ScanPoint(x: 0.5, y: 0.0),
        contentSize: const Size(600, 1200),
        widgetSize: const Size(600, 600),
      );
      expect(topEdge.dx, closeTo(300, 1e-6));
      expect(topEdge.dy, closeTo(-300, 1e-6));
    });
  });

  group('crop geometry', () {
    const box = ScanQuad(
      tl: ScanPoint(x: 0.2, y: 0.2),
      tr: ScanPoint(x: 0.8, y: 0.2),
      br: ScanPoint(x: 0.8, y: 0.8),
      bl: ScanPoint(x: 0.2, y: 0.8),
    );

    test('corner drag moves only that corner', () {
      final moved = moveCropHandle(box, CropHandle.tl, const Offset(0.1, 0.05));
      expect(moved.tl.x, closeTo(0.3, 1e-6));
      expect(moved.tl.y, closeTo(0.25, 1e-6));
      expect(moved.tr, box.tr);
      expect(moved.br, box.br);
      expect(moved.bl, box.bl);
    });

    test('edge drag moves both corners of the edge', () {
      final movedTop =
          moveCropHandle(box, CropHandle.top, const Offset(0.0, 0.1));
      expect(movedTop.tl.y, closeTo(0.3, 1e-6));
      expect(movedTop.tr.y, closeTo(0.3, 1e-6));
      expect(movedTop.br, box.br);
      expect(movedTop.bl, box.bl);

      final movedRight =
          moveCropHandle(box, CropHandle.right, const Offset(-0.15, 0.0));
      expect(movedRight.tr.x, closeTo(0.65, 1e-6));
      expect(movedRight.br.x, closeTo(0.65, 1e-6));
      expect(movedRight.tl, box.tl);
      expect(movedRight.bl, box.bl);
    });

    test('clamps corners inside 0..1 image bounds', () {
      final movedCorner =
          moveCropHandle(box, CropHandle.tl, const Offset(-0.5, -0.5));
      expect(movedCorner.tl.x, closeTo(0.0, 1e-6));
      expect(movedCorner.tl.y, closeTo(0.0, 1e-6));

      final movedBottom =
          moveCropHandle(box, CropHandle.bottom, const Offset(0.0, 0.5));
      expect(movedBottom.br.y, closeTo(1.0, 1e-6));
      expect(movedBottom.bl.y, closeTo(1.0, 1e-6));
      expect(isValidCropQuad(movedBottom), isTrue);
    });

    test('preserves strict convexity when dragging corner past diagonal', () {
      final dragged =
          moveCropHandle(box, CropHandle.tl, const Offset(0.75, 0.75));
      expect(isValidCropQuad(dragged), isTrue);
      // tl must remain strictly on the top-left side of diagonal tr(0.8,0.2)-bl(0.2,0.8)
      // where x + y < 1.0.
      expect(dragged.tl.x + dragged.tl.y, lessThan(1.0));
    });

    test('enforces minimum size when collapsing edges or corners', () {
      final collapsedTop =
          moveCropHandle(box, CropHandle.top, const Offset(0.0, 0.9));
      expect(isValidCropQuad(collapsedTop), isTrue);
      expect(quadArea(collapsedTop), greaterThanOrEqualTo(0.01 - 1e-6));
      expect(collapsedTop.bl.y - collapsedTop.tl.y, greaterThanOrEqualTo(0.08 - 1e-3));

      // Shrink both axes down to minimum size.
      var small = box;
      small = moveCropHandle(small, CropHandle.top, const Offset(0.0, 0.9));
      small = moveCropHandle(small, CropHandle.left, const Offset(0.9, 0.0));
      expect(isValidCropQuad(small), isTrue);
      expect(quadArea(small), greaterThanOrEqualTo(0.01 - 1e-6));
    });

    test('rotateClockwise cycles through all quarter turns', () {
      expect(rotateClockwise(ScanRotation.deg0), ScanRotation.deg90);
      expect(rotateClockwise(ScanRotation.deg90), ScanRotation.deg180);
      expect(rotateClockwise(ScanRotation.deg180), ScanRotation.deg270);
      expect(rotateClockwise(ScanRotation.deg270), ScanRotation.deg0);
    });
  });
}
