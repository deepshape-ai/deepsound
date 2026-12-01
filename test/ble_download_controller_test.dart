import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anker_recorder/ble/ble_service.dart';
import 'package:anker_recorder/minutes/minutes_client.dart';
import 'package:anker_recorder/protocol/frame.dart';
import 'package:anker_recorder/protocol/models.dart';
import 'package:anker_recorder/state/recorder_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Ble ble;
  late RecorderController controller;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ble-download-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
    ble = _Ble();
    controller = RecorderController(loadPersistedState: false, ble: ble)
      ..connected = true
      ..encryptReady = true
      ..phase = AppPhase.ready;
  });

  tearDown(() async {
    controller.autoRealtime = false;
    ble.finish();
    await _until(
      () =>
          !controller.autoTransferActive &&
          controller.downloadingFileId == null,
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.dispose();
    await Future<void>.delayed(Duration.zero);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await directory.delete(recursive: true);
  });

  Future<void> startBacklog() async {
    final exports = await Directory(
      '${directory.path}/AnkerRecorder/exports',
    ).create(recursive: true);
    await File('${exports.path}/101.wav').writeAsBytes(List.filled(200, 0));
    await controller.listFiles();
    ble.filePage([103, 102, 101]);
    await _until(() => ble.downloads.isNotEmpty);
    expect(ble.downloads.first, 103);
  }

  test(
    'auto transfer counts completed device recordings, not batch attempts',
    () async {
      await startBacklog();
      expect(controller.statusMessage, startsWith('自动传输 1/3'));
      ble.finish();
      await _until(() => ble.downloads.length == 2);
      expect(controller.statusMessage, startsWith('自动传输 2/3'));
    },
  );

  test('manual download takes priority over a running BLE backlog', () async {
    await startBacklog();
    final requested = controller.files.singleWhere((f) => f.fileId == 102);
    final work = controller.downloadFileOverBle(requested);
    expect(controller.downloadingFileId, 102);
    await _until(() => ble.downloads.contains(102));
    ble.finish();
    await work;
    expect(controller.localPathFor(102), isNotNull);
    expect(controller.downloadingFileId, isNull);
    await _until(() => ble.downloads.length == 3);
    expect(ble.downloads, [103, 102, 103]);
  });

  test(
    'failed automatic downloads do not increment the completed count',
    () async {
      ble.failDownloads.add(103);
      await startBacklog();
      await _until(() => ble.downloads.length == 2);
      expect(controller.statusMessage, startsWith('自动传输 1/3'));
      expect(controller.localPathFor(103), isNull);
    },
  );

  test(
    'manual request during backlog preparation reserves the BLE puller',
    () async {
      Future<void>? manual;
      void request() {
        if (!controller.autoTransferActive || manual != null) return;
        controller.removeListener(request);
        manual = controller.downloadFileOverBle(
          controller.files.singleWhere((file) => file.fileId == 102),
        );
      }

      controller.addListener(request);
      await controller.listFiles();
      ble.filePage([103, 102]);
      await _until(() => ble.downloads.isNotEmpty);
      expect(ble.downloads, [102]);
      expect(controller.downloadingFileId, 102);
      ble.finish();
      await manual;
      await _until(() => ble.downloads.length == 2);
      expect(ble.downloads, [102, 103]);
    },
  );

  test('a truncated local export is downloaded again', () async {
    final exports = await Directory(
      '${directory.path}/AnkerRecorder/exports',
    ).create(recursive: true);
    // One 20 ms frame on disk; the device lists 8 frames (160 ms).
    await File('${exports.path}/101.opus').writeAsBytes(List.filled(160, 0));
    await controller.listFiles();
    ble.filePage([101], listSize: 160);
    await _until(() => ble.downloads.isNotEmpty);
    expect(ble.downloads, [101]);
  });

  test('a complete local export is not downloaded again', () async {
    final exports = await Directory(
      '${directory.path}/AnkerRecorder/exports',
    ).create(recursive: true);
    await File('${exports.path}/101.opus').writeAsBytes(List.filled(1280, 0));
    await controller.listFiles();
    ble.filePage([101], listSize: 160);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(ble.downloads, isEmpty);
  });

  test('refused file list reports an error and keeps the known list', () async {
    controller.autoRealtime = false;
    await controller.listFiles();
    ble.filePage([103, 102]);
    await _until(() => controller.files.length == 2);

    await controller.listFiles();
    ble.refuseFileList();
    await _until(() => controller.errorMessage != null);

    expect(controller.files.map((f) => f.fileId), [103, 102]);
  });

  test(
    'auto transfer uploads downloaded recording to Minutes only when autoTranscribe is enabled',
    () async {
      final localBle = _Ble();
      final uploads = <String>[];
      final fakeClient = _FakeMinutesClient(
        signedIn: true,
        onUpload: (path) => uploads.add(path),
      );
      final autoController = RecorderController(
        loadPersistedState: false,
        ble: localBle,
        minutesClientFactory: () => fakeClient,
      )
        ..connected = true
        ..encryptReady = true
        ..phase = AppPhase.ready
        ..autoTranscribe = true;
      addTearDown(() async {
        autoController.autoRealtime = false;
        localBle.finish();
        await _until(
          () =>
              !autoController.autoTransferActive &&
              autoController.downloadingFileId == null &&
              !autoController.minutesAutoUploadActive,
        );
        await Future<void>.delayed(const Duration(milliseconds: 220));
        autoController.dispose();
      });

      await autoController.listFiles();
      localBle.filePage([201]);
      await _until(() => localBle.downloads.contains(201));
      expect(autoController.bleTransferProgress?.fileId, 201);
      localBle.finish();

      await _until(
        () =>
            uploads.length == 1 &&
            autoController.minutesLinkFor(
                  RecordingReference(path: uploads.single),
                ) !=
                null,
      );
      expect(autoController.bleTransferProgress, isNull);
      expect(
        autoController
            .minutesLinkFor(RecordingReference(path: uploads.single))
            ?.path,
        '/t/mock-201',
      );

      // When autoTranscribe is disabled, subsequent downloads must not upload.
      autoController.setAutoTranscribe(false);
      localBle.filePage([202, 201]);
      await _until(() => localBle.downloads.contains(202));
      localBle.finish();
      await _until(
        () =>
            !autoController.autoTransferActive &&
            autoController.localPathFor(202) != null,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(uploads, hasLength(1));
    },
  );

  test(
    'hardware stop finalizes live recording without Soniox error and auto-uploads to Minutes',
    () async {
      final localBle = _Ble();
      final uploads = <String>[];
      final fakeClient = _FakeMinutesClient(
        signedIn: true,
        onUpload: (path) => uploads.add(path),
      );
      final liveController = RecorderController(
        loadPersistedState: false,
        ble: localBle,
        minutesClientFactory: () => fakeClient,
      )
        ..connected = true
        ..encryptReady = true
        ..phase = AppPhase.ready
        ..autoTranscribe = true;
      addTearDown(() async {
        liveController.autoRealtime = false;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        liveController.dispose();
      });

      // Start hardware recording via 0x1A/0x06 (fileId = 301).
      localBle._packets.add(
        DecodedPacket(
          raw: Uint8List(0),
          statusByte: 1,
          cmdType: 0x1A,
          cmdId: 0x06,
          payload: Uint8List.fromList(u32Le(301)),
        ),
      );
      await _until(() => liveController.recording && liveController.realtimeState.active);
      expect(liveController.transcriptError, isNull);
      final liveView = liveController.recordingView(
        const RecordingReference(fileId: 301),
      );
      expect(liveView.error, isNull);

      // Deliver a live audio slice, then stop via hardware button (0x18/0x82 = 2)
      // plus 0x1A/0x0A file done.
      final rawSlice = Uint8List(175)..fillRange(14, 174, 1);
      localBle._emit(0x08, rawSlice);
      await _until(() => liveController.realtimeState.bytesReceived > 0);

      localBle._packets.add(
        DecodedPacket(
          raw: Uint8List(0),
          statusByte: 1,
          cmdType: 0x18,
          cmdId: 0x82,
          payload: Uint8List.fromList(const [0x02]),
        ),
      );
      localBle._emit(0x0A, Uint8List(10));

      await _until(
        () =>
            !liveController.recording &&
            !liveController.realtimeState.active &&
            uploads.length == 1 &&
            !liveController
                .recordingView(RecordingReference(path: uploads.single))
                .audioLocked,
      );
      expect(liveController.transcriptError, isNull);
      expect(
        liveController
            .minutesLinkFor(RecordingReference(path: uploads.single))
            ?.path,
        '/t/mock-201',
      );
    },
  );
}

Future<void> _until(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(
    ready(),
    isTrue,
    reason: 'BLE operation did not reach the expected state',
  );
}

class _Ble extends BleService {
  final _packets = StreamController<DecodedPacket>.broadcast();
  final downloads = <int>[];
  final failDownloads = <int>{};

  // The list reports 20 units per frame; finish() sends one 160-byte frame.
  void filePage(List<int> ids, {int listSize = 20}) {
    final data = ByteData(2 + ids.length * 12)
      ..setUint16(0, ids.length, Endian.little);
    for (var i = 0; i < ids.length; i++) {
      data.setUint32(2 + i * 12, ids[i], Endian.little);
      data.setUint32(6 + i * 12, ids[i] + 1, Endian.little);
      data.setUint32(10 + i * 12, listSize, Endian.little);
    }
    _packets.add(
      DecodedPacket(
        raw: Uint8List(0),
        statusByte: 1,
        cmdType: 0x1B,
        cmdId: 0x0E,
        payload: data.buffer.asUint8List(),
      ),
    );
  }

  // Firmware 03.56 refusal: success status byte, lone FF payload.
  void refuseFileList() => _packets.add(
    DecodedPacket(
      raw: Uint8List(0),
      statusByte: 1,
      cmdType: 0x1B,
      cmdId: 0x0E,
      payload: Uint8List.fromList(const [0xFF]),
    ),
  );

  void finish() {
    final raw = Uint8List(175)..fillRange(14, 174, 1);
    _emit(0x08, raw);
    _emit(0x0A, Uint8List(10));
  }

  void _emit(int id, Uint8List raw) => _packets.add(
    DecodedPacket(
      raw: raw,
      statusByte: 1,
      cmdType: 0x1A,
      cmdId: id,
      payload: Uint8List(0),
    ),
  );

  @override
  Stream<DecodedPacket> get packets => _packets.stream;
  @override
  Stream<List<ScannedDevice>> get scanResults => const Stream.empty();
  @override
  Stream<bool> get connectionState => const Stream.empty();
  @override
  Stream<String> get logs => const Stream.empty();
  @override
  bool get isConnected => true;
  @override
  Future<void> writeCommand(List<int> frame) async {
    if (frame[5] == 0x1A && frame[6] == 0x07) {
      final id = readU32Le(Uint8List.fromList(frame), 13);
      downloads.add(id);
      if (failDownloads.contains(id)) throw StateError('BLE request failed');
      _emit(0x07, Uint8List(10));
    }
  }

  @override
  Future<void> dispose() => _packets.close();
}

class _MemoryTokenStore implements MinutesTokenStore {
  Map<String, dynamic>? _token = {'access_token': 'ok'};

  @override
  Future<void> clear() async => _token = null;

  @override
  Future<Map<String, dynamic>?> read() async => _token;

  @override
  Future<void> write(Map<String, dynamic> token) async => _token = token;
}

class _FakeMinutesClient extends MinutesClient {
  _FakeMinutesClient({required this.signedIn, required this.onUpload})
    : super(tokenStore: _MemoryTokenStore());

  final bool signedIn;
  final void Function(String path) onUpload;

  @override
  Future<bool> get hasSession async => signedIn;

  @override
  Future<MinutesUploadReceipt> upload(
    File file, {
    DateTime? recordedAt,
    void Function(int sent, int total)? onProgress,
  }) async {
    onProgress?.call(100, 100);
    onUpload(file.path);
    return MinutesUploadReceipt(
      id: 'mock-201',
      url: MinutesClient.baseUri.resolve('/t/mock-201'),
      duplicate: false,
    );
  }
}
