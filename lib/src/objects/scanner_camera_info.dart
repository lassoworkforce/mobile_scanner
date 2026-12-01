import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/src/enums/camera_facing.dart';

/// A camera the device reports, as returned by
/// `MobileScannerController.listCameras`.
@immutable
class ScannerCameraInfo {
  /// Construct a new [ScannerCameraInfo] instance.
  const ScannerCameraInfo({
    required this.id,
    required this.name,
    required this.kind,
    required this.showsPicture,
  });

  /// Parse a [ScannerCameraInfo] from the map that the platform sends.
  factory ScannerCameraInfo.fromMap(Map<Object?, Object?> map) {
    return ScannerCameraInfo(
      id: map['id']! as String,
      name: map['name'] as String? ?? '',
      kind: CameraFacing.fromRawValue(map['kind'] as int?),
      showsPicture: map['showsPicture'] as bool? ?? true,
    );
  }

  /// The identifier of the camera.
  ///
  /// Pass it as `cameraId` to `MobileScannerController.start`.
  /// On iOS this is the `uniqueID` of the `AVCaptureDevice`.
  final String id;

  /// The name of the camera, as the system shows it.
  final String name;

  /// Whether this is a front, back or external camera.
  final CameraFacing kind;

  /// Whether the camera delivers a picture right now.
  ///
  /// This is false when the system has suspended the camera, for example the
  /// built-in camera of a Mac whose lid is closed, or an external camera with
  /// its privacy shutter closed.
  final bool showsPicture;

  @override
  bool operator ==(Object other) {
    return other is ScannerCameraInfo &&
        other.id == id &&
        other.name == name &&
        other.kind == kind &&
        other.showsPicture == showsPicture;
  }

  @override
  int get hashCode => Object.hash(id, name, kind, showsPicture);

  @override
  String toString() {
    return 'ScannerCameraInfo(id: $id, name: $name, kind: $kind, '
        'showsPicture: $showsPicture)';
  }
}
