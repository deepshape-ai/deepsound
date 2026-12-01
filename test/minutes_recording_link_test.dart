import 'dart:convert';
import 'dart:io';

import 'package:anker_recorder/minutes/minutes_client.dart';
import 'package:anker_recorder/minutes/minutes_link.dart';
import 'package:anker_recorder/state/export_catalog.dart';
import 'package:anker_recorder/state/recorder_controller.dart';
import 'package:anker_recorder/ui/screens/recording_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

void main() {
  const url = 'https://minutes.deepshape.cn/t/20261130-4ed569fa';

  test(
    'validates transcript pages and derives the stable web link from receipts',
    () {
      expect(
        MinutesTranscriptLink.parse(' $url?from=upload#paragraph '),
        Uri.parse(url),
      );
      final receipt = MinutesUploadReceipt(
        id: '20261130-4ed569fa',
        url: Uri.parse('https://minutes.deepshape.cn'),
        duplicate: false,
      );
      expect(receipt.transcriptUrl, Uri.parse(url));
      for (final invalid in [
        'http://minutes.deepshape.cn/t/1',
        'https://minutes.deepshape.cn.evil.example/t/1',
        'https://user@minutes.deepshape.cn/t/1',
        'https://minutes.deepshape.cn/',
        'https://minutes.deepshape.cn/t/one/two',
        'https://minutes.deepshape.cn/t/a%2Fb',
      ]) {
        expect(
          () => MinutesTranscriptLink.parse(invalid),
          throwsFormatException,
        );
      }
    },
  );

  testWidgets(
    'existing audio can link to a web transcript, open it and unlink locally',
    (tester) async {
      const path = '/tmp/1783917051.wav';
      final c = _Controller()..exportedPaths = [path];
      addTearDown(c.dispose);
      final opened = <Uri>[];
      await tester.pumpWidget(
        ChangeNotifierProvider<RecorderController>.value(
          value: c,
          child: MaterialApp(
            home: RecordingDetailScreen(
              reference: const RecordingReference(path: path),
              openUrl: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关联 Minutes 网页'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'https://evil.example/t/id',
      );
      await tester.tap(find.text('保存链接'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('请输入 https://minutes.deepshape.cn/t/'),
        findsOneWidget,
      );
      expect(c.link, isNull);
      await tester.enterText(find.byType(TextField), url);
      await tester.tap(find.text('保存链接'));
      await tester.pumpAndSettle();
      expect(c.link, Uri.parse(url));
      await tester.tap(find.byKey(const ValueKey('recording-minutes-link')));
      await tester.pumpAndSettle();
      expect(opened.single, Uri.parse(url));
      await tester.tap(find.byTooltip('修改 Minutes 关联'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('解除关联'));
      await tester.pumpAndSettle();
      expect(c.link, isNull);
      expect(
        find.byKey(const ValueKey('recording-minutes-link')),
        findsNothing,
      );
    },
  );

  test(
    'syncMinutesText renames local export and saves summary onto recording',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('minutes-sync-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path,
          );
      final wav = File(p.join(dir.path, '1783917051.wav'));
      await wav.writeAsBytes(List.filled(128, 0));

      final mockHttp = MockClient((request) async {
        expect(request.url.path, '/api/jobs/20261130-4ed569fa/minutes');
        return http.Response(
          jsonEncode({
            'id': '20261130-4ed569fa',
            'status': 'done',
            'title': '需求同步会议',
            'summary': '确定本周完成前台保活与录音概要同步。',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final c = RecorderController(
        loadPersistedState: false,
        minutesClientFactory: () => MinutesClient(
          tokenStore: _StaticTokenStore(),
          httpClient: mockHttp,
        ),
      );
      addTearDown(() async {
        mockHttp.close();
        c.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      c.exportedPaths = [wav.path];
      c.localPathsByFileId[1783917051] = wav.path;
      await c.setMinutesLink(
        RecordingReference(fileId: 1783917051, path: wav.path),
        Uri.parse(url),
      );

      final result = await c.syncMinutesText(
        RecordingReference(fileId: 1783917051, path: wav.path),
      );
      expect(result.title, '需求同步会议');
      expect(result.summary, '确定本周完成前台保活与录音概要同步。');
      expect(result.newPath, isNotNull);
      expect(File(result.newPath!).existsSync(), isTrue);
      expect(p.basename(result.newPath!), '1783917051_需求同步会议.wav');
      expect(
        c.minutesLinkFor(const RecordingReference(fileId: 1783917051)),
        Uri.parse(url),
      );
      expect(
        c.recordingNoteFor(const RecordingReference(fileId: 1783917051)),
        '确定本周完成前台保活与录音概要同步。',
      );
    },
  );

  testWidgets(
    'sync Minutes text button pulls title and summary onto recording',
    (tester) async {
      const path = '/tmp/1783917051.wav';
      final mockHttp = MockClient((request) async {
        expect(request.url.path, '/api/jobs/20261130-4ed569fa/minutes');
        return http.Response(
          jsonEncode({
            'id': '20261130-4ed569fa',
            'status': 'done',
            'title': '需求同步会议',
            'summary': '确定本周完成前台保活与录音概要同步。',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final c = _SyncController(
        minutesClientFactory: () => MinutesClient(
          tokenStore: _StaticTokenStore(),
          httpClient: mockHttp,
        ),
      );
      c.exportedPaths = [path];
      c.localPathsByFileId[1783917051] = path;
      await c.setMinutesLink(
        const RecordingReference(fileId: 1783917051, path: path),
        Uri.parse(url),
      );
      addTearDown(() {
        mockHttp.close();
        c.dispose();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<RecorderController>.value(
          value: c,
          child: const MaterialApp(
            home: RecordingDetailScreen(
              reference: RecordingReference(fileId: 1783917051, path: path),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final openFinder = find.text('打开 Minutes 网页');
      final syncFinder = find.byKey(const ValueKey('sync-minutes-text'));
      expect(openFinder, findsOneWidget);
      expect(syncFinder, findsOneWidget);
      expect(
        tester.getCenter(syncFinder).dy,
        greaterThan(tester.getCenter(openFinder).dy),
      );

      await tester.tap(syncFinder);
      await tester.pumpAndSettle();

      expect(find.text('需求同步会议'), findsWidgets);
      expect(find.text('确定本周完成前台保活与录音概要同步。'), findsOneWidget);
      expect(
        c.recordingNoteFor(const RecordingReference(fileId: 1783917051)),
        '确定本周完成前台保活与录音概要同步。',
      );
    },
  );
}

class _StaticTokenStore implements MinutesTokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<Map<String, dynamic>?> read() async => {
    'access_token': 'tok-1',
    'refresh_token': 'ref-1',
    'expires_at': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
  };

  @override
  Future<void> write(Map<String, dynamic> token) async {}
}

class _Controller extends RecorderController {
  _Controller() : super(loadPersistedState: false);
  Uri? link;
  @override
  Uri? minutesLinkFor(RecordingReference reference) => link;
  @override
  Future<void> setMinutesLink(RecordingReference reference, Uri? value) async {
    link = value;
    notifyListeners();
  }
}

class _SyncController extends RecorderController {
  _SyncController({super.minutesClientFactory})
    : super(loadPersistedState: false);

  Uri? _link;
  String _note = '';

  @override
  Uri? minutesLinkFor(RecordingReference reference) => _link;

  @override
  Future<void> setMinutesLink(RecordingReference reference, Uri? value) async {
    _link = value;
    notifyListeners();
  }

  @override
  String recordingNoteFor(RecordingReference reference) => _note;

  @override
  Future<void> setRecordingNote(
    RecordingReference reference,
    String value,
  ) async {
    _note = value.trim();
    notifyListeners();
  }

  @override
  Future<String> renameLocalExport(String path, String label) async {
    final targetName = ExportCatalog.renamedFileName(path, label);
    final targetPath = p.join(p.dirname(path), targetName);
    exportedPaths = exportedPaths
        .map((item) => item == path ? targetPath : item)
        .toList();
    final id = ExportCatalog.fileIdFromPath(path);
    if (id != null && localPathsByFileId[id] == path) {
      localPathsByFileId[id] = targetPath;
    }
    notifyListeners();
    return targetPath;
  }
}
