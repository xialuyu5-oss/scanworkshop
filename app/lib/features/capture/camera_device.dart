import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings.dart';

/// Maps [CaptureResolution] to an ordered list of Flutter `camera` plugin
/// [ResolutionPreset]s, from preferred target down to safe fallbacks.
///
/// In `camera_android_camerax` (`android_camera_camerax.dart`), one
/// `ResolutionSelector` is shared across `Preview`, `ImageCapture`, and
/// `ImageAnalysis` (`high` -> 1280×720, `veryHigh` -> 1920×1080,
/// `ultraHigh` -> 3840×2160). Preview and still-capture resolutions therefore
/// move together; if binding a higher preset fails on a device,
/// [PluginCameraBackend.open] steps down this chain.
List<ResolutionPreset> cameraResolutionFallbackChain(
  CaptureResolution resolution,
) => switch (resolution) {
  CaptureResolution.compact => const [
    ResolutionPreset.high,
    ResolutionPreset.medium,
  ],
  CaptureResolution.standard => const [
    ResolutionPreset.veryHigh,
    ResolutionPreset.high,
  ],
  CaptureResolution.high => const [
    ResolutionPreset.ultraHigh,
    ResolutionPreset.veryHigh,
    ResolutionPreset.high,
  ],
};

/// Flash modes offered in the camera top bar.
enum CaptureFlashMode { off, auto, torch }

/// Categories of camera open errors surfaced to the user.
enum CameraErrorKind { permissionDenied, noCamera, inUse, other }

/// Exception thrown by [CameraBackend.open] when the camera cannot be started.
class CameraAccessException implements Exception {
  const CameraAccessException(this.kind, [this.message]);

  final CameraErrorKind kind;
  final String? message;

  @override
  String toString() => 'CameraAccessException($kind, $message)';
}

/// Single 8-bit luma plane delivered from the live camera preview stream.
class CameraLumaFrame {
  const CameraLumaFrame({
    required this.luma,
    required this.width,
    required this.height,
    required this.rowStride,
    required this.sensorOrientation,
  });

  final Uint8List luma;
  final int width;
  final int height;
  final int rowStride;
  final int sensorOrientation;

  /// The last scanline need not include trailing padding.
  bool get hasVisiblePlane =>
      width > 0 &&
      height > 0 &&
      rowStride >= width &&
      luma.length >= width &&
      height - 1 <= (luma.length - width) ~/ rowStride;
}

/// Callback receiving preview luma frames.
typedef CameraLumaFrameCallback = void Function(CameraLumaFrame frame);

/// Optional live exposure adjustment. Returns the applied EV, or null if the
/// camera cannot adjust exposure in the requested direction.
abstract interface class CameraExposureControl {
  Future<double?> setExposure(double ev);
}

/// Each still is a new disposable camera file, not a borrowed input path.
abstract interface class TemporaryStillSession implements CameraSession {}

/// An open camera hardware session. Kept small so widget tests can supply a
/// fake session without real camera hardware.
abstract interface class CameraSession {
  /// Raw preview size reported by the camera sensor.
  Size get previewSize;

  /// Clockwise rotation in degrees (`0`, `90`, `180`, `270`) needed to display
  /// sensor frames upright in portrait orientation.
  int get sensorOrientation;

  /// Builds the live preview widget rendered inside the camera viewport.
  Widget buildPreview(BuildContext context);

  /// Begins streaming 8-bit luma frames to [onFrame].
  Future<void> startLumaStream(CameraLumaFrameCallback onFrame);

  /// Stops the active luma frame stream, if any.
  Future<void> stopLumaStream();

  /// Updates the camera flash / torch setting.
  Future<void> setFlashMode(CaptureFlashMode mode);

  /// Captures a still photo and returns the file path written by the camera.
  Future<String> takePicture();

  /// Releases camera resources. Safe to call more than once.
  Future<void> dispose();
}

/// Factory that opens a [CameraSession].
abstract interface class CameraBackend {
  /// Opens the preferred rear camera (falling back to the first available)
  /// using [resolution]. Throws [CameraAccessException] on permission,
  /// availability, or hardware errors.
  Future<CameraSession> open({
    CaptureResolution resolution = CaptureResolution.standard,
  });
}

/// Riverpod provider for the camera backend. Tests override this with a fake.
final cameraBackendProvider = Provider<CameraBackend>(
  (ref) => const PluginCameraBackend(),
);

/// [CameraBackend] backed by the Flutter `camera` plugin.
class PluginCameraBackend implements CameraBackend {
  const PluginCameraBackend();

  @override
  Future<CameraSession> open({
    CaptureResolution resolution = CaptureResolution.standard,
  }) async {
    final List<CameraDescription> cameras;
    try {
      cameras = await availableCameras();
    } on CameraException catch (e) {
      throw _mapException(e);
    } on PlatformException catch (e) {
      throw _mapPlatformException(e);
    }

    if (cameras.isEmpty) {
      throw const CameraAccessException(CameraErrorKind.noCamera);
    }

    final description = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final presets = cameraResolutionFallbackChain(resolution);
    CameraAccessException? lastError;

    for (var i = 0; i < presets.length; i++) {
      final controller = CameraController(
        description,
        presets[i],
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      try {
        await controller.initialize();
        return _PluginCameraSession(controller);
      } on CameraException catch (e) {
        await _disposeFailedController(controller);
        final mapped = _mapException(e);
        if (mapped.kind != CameraErrorKind.other || i == presets.length - 1) {
          throw mapped;
        }
        lastError = mapped;
      } on PlatformException catch (e) {
        await _disposeFailedController(controller);
        final mapped = _mapPlatformException(e);
        if (mapped.kind != CameraErrorKind.other || i == presets.length - 1) {
          throw mapped;
        }
        lastError = mapped;
      } catch (e) {
        await _disposeFailedController(controller);
        final mapped = CameraAccessException(
          CameraErrorKind.other,
          e.toString(),
        );
        if (i == presets.length - 1) {
          throw mapped;
        }
        lastError = mapped;
      }
    }

    throw lastError ?? const CameraAccessException(CameraErrorKind.other);
  }

  static CameraAccessException _mapException(CameraException e) {
    final code = e.code.toLowerCase();
    if (code.contains('denied') ||
        code.contains('restricted') ||
        code.contains('permission')) {
      return CameraAccessException(
        CameraErrorKind.permissionDenied,
        e.description,
      );
    }
    if (code.contains('inuse') ||
        code.contains('in_use') ||
        code.contains('maxcameras')) {
      return CameraAccessException(CameraErrorKind.inUse, e.description);
    }
    if (code.contains('notfound') || code.contains('nocamera')) {
      return CameraAccessException(CameraErrorKind.noCamera, e.description);
    }
    return CameraAccessException(CameraErrorKind.other, e.description);
  }

  static Future<void> _disposeFailedController(
    CameraController controller,
  ) async {
    try {
      await controller.dispose();
    } catch (_) {
      // The plugin may rethrow its failed initialization while disposing.
      // Preserve the original open error and its resolution fallback.
    }
  }

  static CameraAccessException _mapPlatformException(PlatformException e) {
    final code = e.code.toLowerCase();
    if (code.contains('denied') || code.contains('permission')) {
      return CameraAccessException(CameraErrorKind.permissionDenied, e.message);
    }
    if (code.contains('inuse') || code.contains('in_use')) {
      return CameraAccessException(CameraErrorKind.inUse, e.message);
    }
    return CameraAccessException(CameraErrorKind.other, e.message);
  }
}

class _PluginCameraSession
    implements TemporaryStillSession, CameraExposureControl {
  _PluginCameraSession(this._controller);

  final CameraController _controller;
  CameraLumaFrameCallback? _activeCallback;
  bool _disposed = false;

  @override
  Size get previewSize =>
      _controller.value.previewSize ?? const Size(1280, 720);

  @override
  int get sensorOrientation => _controller.description.sensorOrientation;

  int _frameRotation() {
    // AVFoundation delivers pixels rotated by its video output connection.
    if (defaultTargetPlatform == TargetPlatform.iOS) return 0;
    final deviceDegrees = switch (_controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final front =
        _controller.description.lensDirection == CameraLensDirection.front;
    return (sensorOrientation + (front ? deviceDegrees : -deviceDegrees)) % 360;
  }

  @override
  Widget buildPreview(BuildContext context) {
    if (_disposed || !_controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return CameraPreview(_controller);
  }

  @override
  Future<void> startLumaStream(CameraLumaFrameCallback onFrame) async {
    if (_disposed) return;
    _activeCallback = onFrame;
    if (_controller.value.isStreamingImages) return;
    await _controller.startImageStream((CameraImage image) {
      if (_disposed || image.planes.isEmpty) return;
      final plane = image.planes.first;
      _activeCallback?.call(
        CameraLumaFrame(
          luma: plane.bytes,
          width: image.width,
          height: image.height,
          rowStride: plane.bytesPerRow,
          sensorOrientation: _frameRotation(),
        ),
      );
    });
  }

  @override
  Future<void> stopLumaStream() async {
    _activeCallback = null;
    if (_disposed || !_controller.value.isStreamingImages) return;
    try {
      await _controller.stopImageStream();
    } on CameraException {
      // Ignore stop errors if the camera is already tearing down.
    }
  }

  @override
  Future<double?> setExposure(double ev) async {
    if (_disposed) return null;
    final min = await _controller.getMinExposureOffset();
    final max = await _controller.getMaxExposureOffset();
    if (_disposed || min == max) return null;
    final target = ev.clamp(min, max).toDouble();
    if (ev != 0 && target.sign != ev.sign) return null;
    return _controller.setExposureOffset(target);
  }

  @override
  Future<void> setFlashMode(CaptureFlashMode mode) async {
    if (_disposed || !_controller.value.isInitialized) return;
    final pluginMode = switch (mode) {
      CaptureFlashMode.off => FlashMode.off,
      CaptureFlashMode.auto => FlashMode.auto,
      CaptureFlashMode.torch => FlashMode.torch,
    };
    try {
      await _controller.setFlashMode(pluginMode);
    } on CameraException {
      // Some cameras do not expose flash controls.
    }
  }

  @override
  Future<String> takePicture() async {
    if (_disposed) {
      throw const CameraAccessException(CameraErrorKind.other, 'Disposed');
    }
    final savedCallback = _activeCallback;
    final wasStreaming = _controller.value.isStreamingImages;
    if (wasStreaming) {
      try {
        await _controller.stopImageStream();
      } on CameraException {
        // Continue to takePicture even if stream stop reported an error.
      }
    }
    try {
      final file = await _controller.takePicture();
      return file.path;
    } finally {
      if (wasStreaming && savedCallback != null && !_disposed) {
        try {
          await startLumaStream(savedCallback);
        } on CameraException {
          // Best-effort resume of live detection after capture.
        }
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _activeCallback = null;
    if (_controller.value.isStreamingImages) {
      try {
        await _controller.stopImageStream();
      } on CameraException {
        // Ignore stream teardown errors during disposal.
      }
    }
    await _controller.dispose();
  }
}
