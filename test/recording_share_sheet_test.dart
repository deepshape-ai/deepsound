import 'dart:async';
import 'dart:io';

import 'package:anker_recorder/minutes/minutes_client.dart';
import 'package:anker_recorder/ui/widgets/recording_share_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'native login opens verification, shows the code and uploads after authorization',
    (tester) async {
      final client = _LoginClient();
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MinutesUploadSheet(
              paths: const ['/tmp/1783917051.opus'],
              client: client,
              openUrl: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('飞书登录并上传'));
      await tester.pumpAndSettle();
      expect(opened.single, client.verification);
      expect(find.text('ABCD-EFGH'), findsOneWidget);
      expect(client.uploaded, isEmpty);
      client.authorized.complete();
      await tester.pumpAndSettle();
      expect(find.text('已提交 1 个录音'), findsOneWidget);
      expect(client.uploaded.single, '/tmp/1783917051.opus');
    },
  );
  testWidgets(
    'share panel offers Minutes and system share at large text sizes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      RecordingShareTarget? selected;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: RecordingShareOptions(
              count: 2,
              onSelected: (choice) => selected = choice,
            ),
          ),
        ),
      );
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('上传至 Minutes'), findsOneWidget);
      expect(find.text('系统分享'), findsOneWidget);
      await tester.tap(find.text('上传至 Minutes'));
      expect(selected, RecordingShareTarget.minutes);
      await tester.ensureVisible(find.text('系统分享'));
      await tester.tap(find.text('系统分享'));
      expect(selected, RecordingShareTarget.system);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'upload is explicit and completion preserves links to every recording',
    (tester) async {
      final client = _UploadClient();
      final opened = <Uri>[];
      final linked = <String, Uri>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MinutesUploadSheet(
              paths: const ['/tmp/1783917051.opus', '/tmp/1783917052.wav'],
              client: client,
              onUploaded: (path, receipt) async =>
                  linked[path] = receipt.transcriptUrl,
              openUrl: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(client.uploaded, isEmpty);
      expect(find.textContaining('不进入公司知识库'), findsOneWidget);
      await tester.tap(find.text('上传录音'));
      await tester.pumpAndSettle();
      expect(client.uploaded, ['/tmp/1783917051.opus', '/tmp/1783917052.wav']);
      expect(client.dates.every((date) => date != null), isTrue);
      expect(find.text('已提交 2 个录音'), findsOneWidget);
      await tester.tap(find.text('1783917052.wav'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), 'https://minutes.deepshape.cn/t/2');
      expect(
        linked['/tmp/1783917051.opus'].toString(),
        'https://minutes.deepshape.cn/t/1',
      );
      expect(
        linked['/tmp/1783917052.wav'].toString(),
        'https://minutes.deepshape.cn/t/2',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'batch retry never reuploads recordings with confirmed receipts',
    (tester) async {
      final client = _UploadClient()..failOnce = '/tmp/1783917052.wav';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MinutesUploadSheet(
              paths: const ['/tmp/1783917051.opus', '/tmp/1783917052.wav'],
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('上传录音'));
      await tester.pumpAndSettle();
      expect(find.text('测试上传失败'), findsOneWidget);
      expect(find.text('1783917051.opus'), findsOneWidget);
      await tester.ensureVisible(find.text('重试未完成的上传'));
      await tester.tap(find.text('重试未完成的上传'));
      await tester.pumpAndSettle();
      expect(client.uploaded, [
        '/tmp/1783917051.opus',
        '/tmp/1783917052.wav',
        '/tmp/1783917052.wav',
      ]);
      expect(find.text('已提交 2 个录音'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'retry saves a failed local association without uploading audio again',
    (tester) async {
      final client = _UploadClient();
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MinutesUploadSheet(
              paths: const ['/tmp/1783917051.opus'],
              client: client,
              onUploaded: (_, _) async {
                if (++saves == 1) throw StateError('disk full');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('上传录音'));
      await tester.pumpAndSettle();
      expect(find.text('重试保存链接'), findsOneWidget);
      await tester.tap(find.text('重试保存链接'));
      await tester.pumpAndSettle();
      expect(saves, 2);
      expect(client.uploaded.length, 1);
      expect(find.text('已提交 1 个录音'), findsOneWidget);
    },
  );
}

class _UploadClient extends MinutesClient {
  _UploadClient() : super(tokenStore: _SessionStore());
  final uploaded = <String>[];
  final dates = <DateTime?>[];
  String? failOnce;

  @override
  Future<MinutesUploadReceipt> upload(
    File file, {
    DateTime? recordedAt,
    void Function(int, int)? onProgress,
  }) async {
    uploaded.add(file.path);
    dates.add(recordedAt);
    onProgress?.call(3, 5);
    if (file.path == failOnce) {
      failOnce = null;
      throw const MinutesException('测试上传失败');
    }
    onProgress?.call(5, 5);
    return MinutesUploadReceipt(
      id: '${uploaded.length}',
      url: MinutesClient.baseUri.resolve('/r/${uploaded.length}'),
      duplicate: false,
    );
  }
}

class _SessionStore implements MinutesTokenStore {
  @override
  Future<Map<String, dynamic>?> read() async => {'access_token': 'test'};
  @override
  Future<void> write(Map<String, dynamic> token) async {}
  @override
  Future<void> clear() async {}
}

class _LoginClient extends _UploadClient {
  final authorized = Completer<void>();
  final verification = MinutesClient.baseUri.resolve(
    '/oauth/device/verify?user_code=ABCD-EFGH',
  );
  bool connected = false;
  @override
  Future<bool> get hasSession async => connected;
  @override
  Future<MinutesDeviceLogin> beginLogin() async => MinutesDeviceLogin(
    deviceCode: 'private',
    userCode: 'ABCD-EFGH',
    verificationUri: verification,
    expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    interval: const Duration(seconds: 5),
  );
  @override
  Future<void> completeLogin(MinutesDeviceLogin login) async {
    await authorized.future;
    connected = true;
  }
}
