import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanworkshop/engine/fake_scan_engine.dart';
import 'package:scanworkshop/engine/page_draft.dart';
import 'package:scanworkshop/engine/scan_engine.dart';
import 'package:scanworkshop/features/capture/page_crop.dart';
import 'package:scanworkshop/features/capture/quad_geometry.dart';

class _SlowFit extends FakeScanEngine {
  final first = Completer<ScanDetection?>();
  int attempts = 0;

  @override
  Future<ScanDetection?> detectDocument(String imagePath) =>
      ++attempts == 1 ? first.future : super.detectDocument(imagePath);
}

void main() {
  const nearlyParallel = ScanQuad(
    tl: ScanPoint(x: .12, y: .11),
    tr: ScanPoint(x: .87, y: .17),
    br: ScanPoint(x: .76, y: .93),
    bl: ScanPoint(x: .22, y: .88),
  );
  // Both pairs converge in this labelled camera scene.
  const perspective = ScanQuad(
    tl: ScanPoint(x: .099, y: .122),
    tr: ScanPoint(x: .900, y: .166),
    br: ScanPoint(x: .810, y: .950),
    bl: ScanPoint(x: .081, y: .952),
  );
  const photo = 'full-still.jpg';
  const filter = ScanFilter.lighten;

  test('a strong one-axis tilt never stretches the automatic output', () async {
    // Pinhole projection at 35 degrees. The corners are good but the width
    // inferred from projected edge lengths is wrong by about 20 percent.
    const tilt = ScanQuad(
      tl: ScanPoint(x: .185, y: .226),
      tr: ScanPoint(x: .815, y: .226),
      br: ScanPoint(x: .700, y: .674),
      bl: ScanPoint(x: .300, y: .674),
    );
    for (final q in [
      nearlyParallel,
      for (final rotation in [0, 90, 180, 270])
        mapSensorQuadToUpright(tilt, rotation),
    ]) {
      final detection = ScanDetection(quad: q, confidence: 1);
      final engine = FakeScanEngine(detection: detection);
      expect(pageOutline(detection), q);
      final draft = await draftFromStill(engine, photo, filter, preview: q);
      expect(draft.quad, fullQuad);
      expect(draft.suggestedCrop, q);
      expect(draft.cropReview, CropReview.fullImage);
      expect(draft.toRecipe().quad, isNull);
      expect(draft.toRecipe().aspectRatio, isNull);
      expect(draft.copyWith(brightness: .2).suggestedCrop, q);
      expect(draft.atSourceCopy('copy.jpg').suggestedCrop, q);
      expect(draft.copyWith(sourcePath: 'new.jpg').suggestedCrop, isNull);
      expect(draft.copyWith(quad: fullQuad).suggestedCrop, isNull);
    }
    final engine = FakeScanEngine(
      detection: const ScanDetection(quad: tilt, confidence: 1),
    );
    final unstable = await draftFromStill(
      engine,
      photo,
      filter,
      conflictingEdges: true,
    );
    expect(unstable.suggestedCrop, isNull);
  });

  test('uncertain proportions are suggestions, not automatic crops', () async {
    const risky = [
      // 35 degrees of pitch, 3 degrees of yaw, optical centre 24 px off.
      ScanQuad(
        tl: ScanPoint(x: 282.6 / 1200, y: 420.1 / 1600),
        tr: ScanPoint(x: 948 / 1200, y: 407.4 / 1600),
        br: ScanPoint(x: 856.6 / 1200, y: 1058.9 / 1600),
        bl: ScanPoint(x: 414.9 / 1200, y: 1053.3 / 1600),
      ),
      // Both axes converge, but this tilted receipt is well off-centre.
      ScanQuad(
        tl: ScanPoint(x: .5924, y: .2651),
        tr: ScanPoint(x: .7815, y: .2591),
        br: ScanPoint(x: .7090, y: .8891),
        bl: ScanPoint(x: .4790, y: .8319),
      ),
      ScanQuad(
        tl: ScanPoint(x: .26, y: .25),
        tr: ScanPoint(x: .74, y: .25),
        br: ScanPoint(x: .71, y: .71),
        bl: ScanPoint(x: .29, y: .71),
      ),
    ];
    const centred = ScanQuad(
      tl: ScanPoint(x: .2502, y: .2157),
      tr: ScanPoint(x: .8065, y: .2207),
      br: ScanPoint(x: .7123, y: .7422),
      bl: ScanPoint(x: .3152, y: .6667),
    );
    for (final rotation in [0, 90, 180, 270]) {
      expect(
        hasAmbiguousAspect(mapSensorQuadToUpright(centred, rotation)),
        isFalse,
      );
      for (final source in risky) {
        final q = mapSensorQuadToUpright(source, rotation);
        final engine = FakeScanEngine(
          detection: ScanDetection(quad: q, confidence: 1),
        );
        final draft = await draftFromStill(engine, photo, filter);
        expect(draft.toRecipe().quad, isNull);
        expect(draft.suggestedCrop, q);
      }
    }
  });

  testWidgets('a timed-out native fit cannot queue more full-size decodes', (
    t,
  ) async {
    final engine = _SlowFit();
    final first = draftFromStill(engine, photo, filter);
    await t.pump(const Duration(seconds: 4));
    expect((await first).toRecipe().quad, isNull);
    final next = [
      for (var i = 0; i < 4; i++) draftFromStill(engine, '$i.jpg', filter),
    ];
    await t.pump();
    expect(engine.attempts, 1);
    for (final draft in await Future.wait(next)) {
      expect(draft.cropReview, CropReview.fullImage);
      expect(draft.toRecipe().quad, isNull);
    }
    engine.first.completeError(StateError('late native failure'));
    await t.pump();
    final recovered = await draftFromStill(engine, photo, filter);
    expect(recovered.quad, engine.detection!.quad);
    expect(engine.attempts, 2);
  });

  test('use still perspective, not a rectangle or the preview', () async {
    final engine = FakeScanEngine(
      detection: const ScanDetection(quad: perspective, confidence: .96),
    );
    final draft = await draftFromStill(engine, photo, filter);
    expect(draft.cropReview, CropReview.automatic);
    expect(draft.toRecipe().quad, perspective);
    expect(draft.sourcePath, photo);
    expect(draft.filter, filter);
    expect(engine.calls, ['detectDocument']);
  });

  test(
    'partially supported sides get a rim until the crop is confirmed',
    () async {
      final engine = FakeScanEngine(
        detection: const ScanDetection(quad: perspective, confidence: .73),
      );
      final draft = await draftFromStill(engine, photo, filter);
      expect(isValidCropQuad(draft.quad), isTrue);
      expect(draft.quad.tl.x, lessThan(perspective.tl.x));
      expect(draft.quad.br.y, greaterThan(perspective.br.y));
      expect(draft.quad.tl.y, lessThan(draft.quad.tr.y));
      expect(draft.copyWith(brightness: .1).cropReview, CropReview.inferred);
      expect(draft.copyWith(quad: draft.quad).cropReview, isNull);
      expect(draft.copyWith(sourcePath: 'retake.jpg').cropReview, isNull);
      expect(draft.atSourceCopy('retry.jpg').cropReview, CropReview.inferred);
    },
  );

  test('ambiguous outlines keep the entire source without a warp', () async {
    const tiny = ScanQuad(
      tl: ScanPoint(x: .3, y: .35),
      tr: ScanPoint(x: .7, y: .35),
      br: ScanPoint(x: .7, y: .58),
      bl: ScanPoint(x: .3, y: .58),
    );
    const pinched = ScanQuad(
      tl: ScanPoint(x: .06, y: .08),
      tr: ScanPoint(x: .93, y: .08),
      br: ScanPoint(x: .61, y: .88),
      bl: ScanPoint(x: .37, y: .88),
    );
    final engine = FakeScanEngine();
    for (final candidate in [
      null,
      const ScanDetection(quad: tiny, confidence: 1),
      const ScanDetection(quad: pinched, confidence: 1),
      const ScanDetection(quad: perspective, confidence: .4),
      const ScanDetection(quad: perspective, confidence: double.nan),
    ]) {
      engine.detection = candidate;
      final draft = await draftFromStill(engine, photo, filter);
      expect(draft.cropReview, CropReview.fullImage);
      expect(draft.toRecipe().quad, isNull);
      expect(draft.sourcePath, photo);
      expect(draft.filter, filter);
    }
    engine.detection = const ScanDetection(quad: perspective, confidence: 1);
    for (final draft in [
      await draftFromStill(engine, photo, filter, preview: fullQuad),
      await draftFromStill(engine, photo, filter, conflictingEdges: true),
    ]) {
      expect(draft.quad, fullQuad);
      expect(draft.toRecipe().quad, isNull);
    }
  });
}
