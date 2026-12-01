import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:mobile_scanner/src/method_channel/mobile_scanner_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late MethodChannelMobileScanner platform;

  setUp(() {
    platform = MethodChannelMobileScanner();
    MobileScannerPlatform.instance = platform;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(platform.methodChannel, null)
      ..setMockStreamHandler(platform.camerasChangedEventChannel, null);
  });

  group('listCameras', () {
    test('maps each native camera to a ScannerCameraInfo', () async {
      messenger.setMockMethodCallHandler(platform.methodChannel, (call) async {
        if (call.method ==
            MethodChannelMobileScanner.kAuthorizationStateMethodName) {
          return 1;
        }
        if (call.method == MethodChannelMobileScanner.kListCamerasMethodName) {
          return [
            {
              'id': 'aukey-1',
              'name': 'Aukey Camera',
              'kind': 2,
              'showsPicture': true,
            },
            {
              'id': 'mac-1',
              'name': 'MacBook Pro Camera',
              'kind': 0,
              'showsPicture': false,
            },
            {'id': 'back-1', 'name': 'Back Camera', 'kind': 1},
            {'id': 'odd-1', 'name': 'Odd', 'kind': -1, 'showsPicture': true},
          ];
        }
        return null;
      });

      final cameras = await MobileScannerController.listCameras();

      expect(cameras, const [
        ScannerCameraInfo(
          id: 'aukey-1',
          name: 'Aukey Camera',
          kind: CameraFacing.external,
          showsPicture: true,
        ),
        ScannerCameraInfo(
          id: 'mac-1',
          name: 'MacBook Pro Camera',
          kind: CameraFacing.front,
          showsPicture: false,
        ),
        // A camera that does not say whether it shows a picture is assumed to.
        ScannerCameraInfo(
          id: 'back-1',
          name: 'Back Camera',
          kind: CameraFacing.back,
          showsPicture: true,
        ),
        ScannerCameraInfo(
          id: 'odd-1',
          name: 'Odd',
          kind: CameraFacing.unknown,
          showsPicture: true,
        ),
      ]);
    });

    test('returns an empty list when the device has no cameras', () async {
      messenger.setMockMethodCallHandler(
        platform.methodChannel,
        (call) async =>
            call.method ==
                    MethodChannelMobileScanner.kAuthorizationStateMethodName
                ? 1
                : <Object?>[],
      );

      expect(await MobileScannerController.listCameras(), isEmpty);
    });

    test('is unsupported off iOS, without asking the platform', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      var asked = false;
      messenger.setMockMethodCallHandler(platform.methodChannel, (call) async {
        asked = true;
        return null;
      });

      await expectLater(
        MobileScannerController.listCameras(),
        throwsA(isA<UnimplementedError>()),
      );
      expect(asked, isFalse);
    });
  });

  group('listCameras and the camera permission', () {
    test(
      'asks for permission when undecided, and lists after the answer',
      () async {
        final calls = <String>[];
        messenger.setMockMethodCallHandler(platform.methodChannel, (
          call,
        ) async {
          calls.add(call.method);
          return switch (call.method) {
            MethodChannelMobileScanner.kAuthorizationStateMethodName => 0,
            MethodChannelMobileScanner.kRequestAuthorizationMethodName => true,
            MethodChannelMobileScanner.kListCamerasMethodName => [
              {'id': 'a', 'name': 'A', 'kind': 0, 'showsPicture': true},
            ],
            _ => null,
          };
        });

        final cameras = await MobileScannerController.listCameras();

        expect(calls, ['state', 'request', 'listCameras']);
        expect(cameras.single.id, 'a');
      },
    );

    test('a refused permission is an error, not an empty list', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(platform.methodChannel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          MethodChannelMobileScanner.kAuthorizationStateMethodName => 2,
          MethodChannelMobileScanner.kRequestAuthorizationMethodName => false,
          _ => <Object?>[],
        };
      });

      await expectLater(
        MobileScannerController.listCameras(),
        throwsA(
          isA<MobileScannerException>().having(
            (e) => e.errorCode,
            'errorCode',
            MobileScannerErrorCode.permissionDenied,
          ),
        ),
      );
      expect(calls, isNot(contains('listCameras')));
    });
  });

  group('one entry per physical camera', () {
    Map<String, Object?> camera(String id, String name, int kind) => {
      'id': id,
      'name': name,
      'kind': kind,
      'showsPicture': true,
    };

    test('drops the second stream of a camera, in the list', () async {
      messenger.setMockMethodCallHandler(
        platform.methodChannel,
        (call) async =>
            call.method ==
                    MethodChannelMobileScanner.kAuthorizationStateMethodName
                ? 1
                : [
                  camera('0x214', 'Aukey', 2),
                  camera('6C70-0001', 'MacBook Pro Camera', 0),
                  camera('0x214__2', 'Aukey', 2),
                  camera('6C70-0001__2', 'MacBook Pro Camera', 1),
                ],
      );

      final cameras = await MobileScannerController.listCameras();

      expect(cameras.map((c) => c.id), ['0x214', '6C70-0001']);
      expect(cameras.map((c) => c.kind), [
        CameraFacing.external,
        CameraFacing.front,
      ]);
    });

    test('keeps a camera whose own id merely ends in __2', () async {
      messenger.setMockMethodCallHandler(
        platform.methodChannel,
        (call) async =>
            call.method ==
                    MethodChannelMobileScanner.kAuthorizationStateMethodName
                ? 1
                : [camera('lonely__2', 'Odd', 2)],
      );

      final cameras = await MobileScannerController.listCameras();

      expect(cameras.map((c) => c.id), ['lonely__2']);
    });

    test('follows the same rule in the change stream', () async {
      messenger.setMockStreamHandler(
        platform.camerasChangedEventChannel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            events
              ..success([
                camera('0x214', 'Aukey', 2),
                camera('0x214__2', 'Aukey', 2),
              ])
              ..endOfStream();
          },
        ),
      );

      final lists = await MobileScannerController.camerasChanged.toList();

      expect(lists.single.map((c) => c.id), ['0x214']);
    });
  });

  group('camerasChanged', () {
    test('delivers each new list as it is sent, with no session', () async {
      messenger.setMockStreamHandler(
        platform.camerasChangedEventChannel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {
            events
              ..success([
                {
                  'id': 'mac-1',
                  'name': 'MacBook Pro Camera',
                  'kind': 0,
                  'showsPicture': false,
                },
              ])
              ..success([
                {
                  'id': 'mac-1',
                  'name': 'MacBook Pro Camera',
                  'kind': 0,
                  'showsPicture': true,
                },
                {
                  'id': 'aukey-1',
                  'name': 'Aukey Camera',
                  'kind': 2,
                  'showsPicture': true,
                },
              ])
              ..endOfStream();
          },
        ),
      );

      final lists = await MobileScannerController.camerasChanged.toList();

      expect(lists, hasLength(2));
      expect(lists.first.single.showsPicture, isFalse);
      expect(lists.last.map((c) => c.id), ['mac-1', 'aukey-1']);
      expect(lists.last.last.kind, CameraFacing.external);
    });

    test('stays empty off iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      expect(await MobileScannerController.camerasChanged.toList(), isEmpty);
    });
  });

  group('start with a camera id', () {
    test('a start that errors does not block a later start', () async {
      var starts = 0;
      messenger.setMockMethodCallHandler(platform.methodChannel, (call) async {
        if (call.method ==
            MethodChannelMobileScanner.kAuthorizationStateMethodName) {
          return 1;
        }
        if (call.method == MethodChannelMobileScanner.kStartCameraMethodName) {
          starts++;
          if (starts == 1) {
            throw PlatformException(code: 'MOBILE_SCANNER_GENERIC_ERROR');
          }
          return <String, Object?>{
            'textureId': 7,
            'size': <String, Object?>{'width': 1080.0, 'height': 1920.0},
            'currentTorchState': -1,
            'cameraDirection': 1,
            'initialDeviceOrientation': 'PORTRAIT_UP',
          };
        }
        return null;
      });

      const options = StartOptions(
        cameraDirection: CameraFacing.back,
        cameraLensType: CameraLensType.any,
        cameraResolution: null,
        detectionSpeed: DetectionSpeed.normal,
        detectionTimeoutMs: 250,
        formats: [],
        returnImage: false,
        torchEnabled: false,
        invertImage: false,
        autoZoom: false,
        initialZoom: null,
      );

      await expectLater(
        platform.start(options),
        throwsA(isA<MobileScannerException>()),
      );

      final attributes = await platform.start(options);

      expect(starts, 2);
      expect(attributes.cameraDirection, CameraFacing.back);
    });

    test(
      'sends the id to the platform and reports an external camera',
      () async {
        Map<Object?, Object?>? startArguments;
        messenger.setMockMethodCallHandler(platform.methodChannel, (
          call,
        ) async {
          switch (call.method) {
            case MethodChannelMobileScanner.kAuthorizationStateMethodName:
              return 1; // authorized
            case MethodChannelMobileScanner.kStartCameraMethodName:
              startArguments = call.arguments as Map<Object?, Object?>;
              return <String, Object?>{
                'textureId': 7,
                'size': <String, Object?>{'width': 1080.0, 'height': 1920.0},
                'currentTorchState': -1,
                'cameraDirection': 2,
                'initialDeviceOrientation': 'PORTRAIT_UP',
              };
          }
          return null;
        });

        final attributes = await platform.start(
          const StartOptions(
            cameraDirection: CameraFacing.front,
            cameraLensType: CameraLensType.any,
            cameraResolution: null,
            detectionSpeed: DetectionSpeed.normal,
            detectionTimeoutMs: 250,
            formats: [],
            returnImage: false,
            torchEnabled: false,
            invertImage: false,
            autoZoom: false,
            initialZoom: null,
            cameraId: 'aukey-1',
          ),
        );

        expect(startArguments?['cameraId'], 'aukey-1');
        expect(attributes.cameraDirection, CameraFacing.external);
      },
    );

    test('an unknown id surfaces as cameraNotFound', () async {
      messenger.setMockMethodCallHandler(platform.methodChannel, (call) async {
        if (call.method ==
            MethodChannelMobileScanner.kAuthorizationStateMethodName) {
          return 1;
        }
        if (call.method == MethodChannelMobileScanner.kStartCameraMethodName) {
          throw PlatformException(
            code: 'MOBILE_SCANNER_CAMERA_NOT_FOUND',
            message: 'No camera has the given id.',
          );
        }
        return null;
      });

      await expectLater(
        platform.start(
          const StartOptions(
            cameraDirection: CameraFacing.front,
            cameraLensType: CameraLensType.any,
            cameraResolution: null,
            detectionSpeed: DetectionSpeed.normal,
            detectionTimeoutMs: 250,
            formats: [],
            returnImage: false,
            torchEnabled: false,
            invertImage: false,
            autoZoom: false,
            initialZoom: null,
            cameraId: 'gone',
          ),
        ),
        throwsA(
          isA<MobileScannerException>().having(
            (e) => e.errorCode,
            'errorCode',
            MobileScannerErrorCode.cameraNotFound,
          ),
        ),
      );
    });
  });
}
