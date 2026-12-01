import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anker_recorder/minutes/minutes_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory directory;
  late File audio;
  late MemoryMinutesTokenStore store;
  final now = DateTime.utc(2026, 11, 30, 5);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('minutes-client-test-');
    audio = File('${directory.path}/1783917051_会议.opus');
    await audio.writeAsBytes([0, 1, 128, 255, 32]);
    store = MemoryMinutesTokenStore()
      ..value = {
        'access_token': 'access-test',
        'refresh_token': 'refresh-test',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      };
  });

  tearDown(() => directory.delete(recursive: true));

  MinutesClient client(
    FutureOr<http.Response> Function(http.Request) handle, {
    DateTime Function()? clock,
    Future<void> Function(Duration)? sleep,
  }) {
    final result = MinutesClient(
      tokenStore: store,
      httpClient: MockClient((request) async => await handle(request)),
      now: clock ?? () => now,
      sleep: sleep,
    );
    addTearDown(result.close);
    return result;
  }

  test(
    'device OAuth uses native client identity and persists only issued tokens',
    () async {
      store.value = null;
      var clock = now;
      final delays = <int>[];
      var polls = 0;
      final c = client(
        (request) {
          expect(request.url.origin, MinutesClient.baseUri.origin);
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], isNull);
          final body = Uri.splitQueryString(request.body);
          if (request.url.path == '/oauth/device') {
            expect(body['client_id'], 'deepsound');
            return jsonResponse({
              'device_code': 'private-device-code',
              'user_code': 'ABCD-EFGH',
              'verification_uri_complete':
                  'https://minutes.deepshape.cn/oauth/device/verify?user_code=ABCD-EFGH',
              'expires_in': 600,
              'interval': 1,
            });
          }
          expect(
            body['grant_type'],
            'urn:ietf:params:oauth:grant-type:device_code',
          );
          expect(body['device_code'], 'private-device-code');
          polls++;
          if (polls == 1) {
            return jsonResponse({'error': 'authorization_pending'}, 400);
          }
          if (polls == 2) return jsonResponse({'error': 'slow_down'}, 400);
          return jsonResponse({
            'access_token': 'issued',
            'refresh_token': 'rotating',
            'expires_in': 3600,
          });
        },
        clock: () => clock,
        sleep: (duration) async {
          delays.add(duration.inSeconds);
          clock = clock.add(duration);
        },
      );
      final login = await c.beginLogin();
      expect(store.value, isNull);
      expect(login.userCode, 'ABCD-EFGH');
      await c.completeLogin(login);
      expect(delays, [1, 1, 3]);
      expect(store.value!['access_token'], 'issued');
      expect(store.value!['refresh_token'], 'rotating');
      expect(store.value!.containsKey('device_code'), isFalse);
    },
  );

  test('denied and expired device grants never save a session', () async {
    store.value = null;
    final c = client(
      (_) => jsonResponse({'error': 'access_denied'}, 400),
      sleep: (_) async {},
    );
    final login = MinutesDeviceLogin(
      deviceCode: 'device',
      userCode: 'ABCD',
      verificationUri: MinutesClient.baseUri,
      expiresAt: now.add(const Duration(minutes: 1)),
      interval: const Duration(seconds: 1),
    );
    await expectLater(c.completeLogin(login), throwsA(isA<MinutesException>()));
    expect(store.value, isNull);
    final expired = MinutesDeviceLogin(
      deviceCode: 'device',
      userCode: 'ABCD',
      verificationUri: MinutesClient.baseUri,
      expiresAt: now,
      interval: const Duration(seconds: 1),
    );
    await expectLater(
      c.completeLogin(expired),
      throwsA(isA<MinutesException>()),
    );
  });

  test(
    'streams exact audio with filename, timestamp and knowledge-base opt out',
    () async {
      final progress = <int>[];
      final recorded = DateTime.utc(2026, 11, 25, 4, 46, 50);
      final c = client((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/upload');
        expect(request.url.queryParameters['name'], '1783917051_会议.opus');
        expect(
          request.url.queryParameters['recorded_at'],
          recorded.toIso8601String(),
        );
        expect(request.url.queryParameters['kb'], '0');
        expect(
          request.url.queryParameters.containsKey('access_token'),
          isFalse,
        );
        expect(request.headers['authorization'], 'Bearer access-test');
        expect(request.headers['content-type'], 'application/octet-stream');
        expect(request.bodyBytes, [0, 1, 128, 255, 32]);
        expect(request.contentLength, 5);
        expect(request.followRedirects, isFalse);
        return jsonResponse({
          'id': 'rec-test',
          'url': '/r/rec-test',
          'duplicate': true,
        });
      });
      final receipt = await c.upload(
        audio,
        recordedAt: recorded,
        onProgress: (sent, total) {
          expect(total, 5);
          progress.add(sent);
        },
      );
      expect(progress.last, 5);
      expect(receipt.id, 'rec-test');
      expect(receipt.duplicate, isTrue);
      expect(receipt.url.toString(), 'https://minutes.deepshape.cn/r/rec-test');
    },
  );

  test(
    'refreshes an expired access token and saves the rotated refresh token',
    () async {
      store.value!['expires_at'] = now.millisecondsSinceEpoch;
      var requests = 0;
      final c = client((request) {
        requests++;
        if (request.url.path == '/oauth/token') {
          expect(Uri.splitQueryString(request.body), {
            'grant_type': 'refresh_token',
            'refresh_token': 'refresh-test',
          });
          return jsonResponse({
            'access_token': 'fresh',
            'refresh_token': 'rotated',
            'expires_in': 3600,
          });
        }
        expect(request.headers['authorization'], 'Bearer fresh');
        return jsonResponse({'id': 'new'});
      });
      await c.upload(audio);
      expect(requests, 2);
      expect(store.value!['refresh_token'], 'rotated');
    },
  );

  test('concurrent uploads share one rotating-token refresh', () async {
    store.value!['expires_at'] = 0;
    var refreshes = 0;
    final refreshed = Completer<http.Response>();
    final requested = Completer<void>();
    final c = client((request) async {
      if (request.url.path == '/oauth/token') {
        refreshes++;
        if (!requested.isCompleted) requested.complete();
        return refreshed.future;
      }
      return jsonResponse({'id': 'ok'});
    });
    final uploads = Future.wait([c.upload(audio), c.upload(audio)]);
    await requested.future;
    refreshed.complete(
      jsonResponse({
        'access_token': 'fresh',
        'refresh_token': 'rotated',
        'expires_in': 3600,
      }),
    );
    await uploads;
    expect(refreshes, 1);
  });

  test('invalid refresh clears the session without uploading audio', () async {
    store.value!['expires_at'] = 0;
    final c = client((request) {
      expect(request.url.path, '/oauth/token');
      return jsonResponse({'error': 'invalid_grant'}, 400);
    });
    await expectLater(c.upload(audio), throwsA(isA<MinutesException>()));
    expect(store.value, isNull);
  });

  test(
    '401 clears credentials and does not silently retry an upload',
    () async {
      var calls = 0;
      final c = client((_) {
        calls++;
        return jsonResponse({'error': 'unauthorized'}, 401);
      });
      await expectLater(c.upload(audio), throwsA(isA<MinutesException>()));
      expect(calls, 1);
      expect(store.value, isNull);
    },
  );

  test(
    'connection loss has an uncertain outcome and is never automatically retried',
    () async {
      var calls = 0;
      final c = client((_) {
        calls++;
        throw http.ClientException('connection closed');
      });
      await expectLater(
        c.upload(audio),
        throwsA(
          isA<MinutesException>().having(
            (e) => e.outcomeUnknown,
            'uncertain result',
            isTrue,
          ),
        ),
      );
      expect(calls, 1);
    },
  );

  test(
    'server errors and malformed success receipts retain outcome uncertainty',
    () async {
      for (final response in [
        http.Response('failure', 500),
        jsonResponse({'unexpected': 'body'}),
        jsonResponse({
          'id': 'accepted',
          'url': 'https://untrusted.example/steal',
        }),
      ]) {
        final c = client((_) => response);
        await expectLater(
          c.upload(audio),
          throwsA(
            isA<MinutesException>().having(
              (e) => e.outcomeUnknown,
              'uncertain result',
              isTrue,
            ),
          ),
        );
      }
    },
  );

  test(
    'rejects encrypted, empty and unauthenticated files before upload',
    () async {
      final c = client((_) => throw StateError('must not send'));
      final encrypted = File('${directory.path}/recording.opus.bin');
      await encrypted.writeAsBytes([1]);
      await expectLater(c.upload(encrypted), throwsA(isA<MinutesException>()));
      await audio.writeAsBytes([]);
      await expectLater(c.upload(audio), throwsA(isA<MinutesException>()));
      await audio.writeAsBytes([1]);
      store.value = null;
      await expectLater(c.upload(audio), throwsA(isA<MinutesException>()));
    },
  );

  test(
    'untrusted browser links and polling after cancellation are rejected',
    () async {
      expect(
        () => MinutesClient.trustedUri('http://minutes.deepshape.cn/'),
        throwsA(isA<MinutesException>()),
      );
      expect(
        () => MinutesClient.trustedUri('https://other.example/'),
        throwsA(isA<MinutesException>()),
      );
      final pause = Completer<void>();
      final c = client(
        (_) => throw StateError('must not poll'),
        sleep: (_) => pause.future,
      );
      final login = MinutesDeviceLogin(
        deviceCode: 'd',
        userCode: 'u',
        verificationUri: MinutesClient.baseUri,
        expiresAt: now.add(const Duration(minutes: 1)),
        interval: const Duration(seconds: 1),
      );
      final poll = c.completeLogin(login);
      final expectation = expectLater(poll, throwsA(isA<MinutesCancelled>()));
      c.close();
      pause.complete();
      await expectation;
    },
  );

  test('closing the client aborts the in-flight upload stream', () async {
    final transport = _AbortCaptureClient();
    final c = MinutesClient(
      tokenStore: store,
      httpClient: transport,
      now: () => now,
    );
    final upload = c.upload(audio);
    final expectation = expectLater(upload, throwsA(isA<MinutesCancelled>()));
    await transport.sent.future;
    c.close();
    await expectation;
    expect(transport.aborted, isTrue);
  });

  test('fetchSummary reads title & summary from /api/jobs/{id}/minutes', () async {
    final c = client((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/jobs/20261201-4ed569fa/minutes');
      expect(request.headers['authorization'], 'Bearer access-test');
      return jsonResponse({
        'id': '20261201-4ed569fa',
        'status': 'done',
        'title': '产品设计周会',
        'summary': '确认了 Android 前台保活与 Minutes 摘要同步方案。',
      });
    });

    final summary = await c.fetchSummary('20261201-4ed569fa');
    expect(summary.title, '产品设计周会');
    expect(summary.summary, '确认了 Android 前台保活与 Minutes 摘要同步方案。');
  });

  test('fetchSummary falls back to MCP read_minutes when REST route returns 404', () async {
    final c = client((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/jobs/20261201-4ed569fa/minutes') {
        return jsonResponse({'detail': 'Not Found'}, 404);
      }
      if (request.method == 'POST' && request.url.path == '/mcp') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['method'], 'tools/call');
        return jsonResponse({
          'jsonrpc': '2.0',
          'id': 1,
          'result': {
            'content': [
              {
                'type': 'text',
                'text':
                    '# 录音纪要：demo.wav\n\n'
                    '录音时间 2026-12-01 · 共 1 段对话。\n\n'
                    '## 1. 00:00–12:30 蓝牙连接与保活评审\n'
                    '参与：潘强\n\n'
                    '梳理了连接后启用 Android 前台服务与详情页拉取纪要的设计。\n\n'
                    '**要点**\n'
                    '- 保持蓝牙长连接\n',
              },
            ],
          },
        });
      }
      return jsonResponse({'error': 'unexpected'}, 500);
    });

    final summary = await c.fetchSummary('20261201-4ed569fa');
    expect(summary.title, '蓝牙连接与保活评审');
    expect(summary.summary, '梳理了连接后启用 Android 前台服务与详情页拉取纪要的设计。');
  });
}

class _AbortCaptureClient extends http.BaseClient {
  final sent = Completer<void>();
  bool aborted = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request, isA<http.Abortable>());
    await request.finalize().drain<void>();
    sent.complete();
    await (request as http.Abortable).abortTrigger;
    aborted = true;
    throw http.RequestAbortedException(request.url);
  }
}

http.Response jsonResponse(Map<String, dynamic> data, [int status = 200]) =>
    http.Response(
      jsonEncode(data),
      status,
      headers: {'content-type': 'application/json'},
    );

class MemoryMinutesTokenStore implements MinutesTokenStore {
  Map<String, dynamic>? value;
  @override
  Future<Map<String, dynamic>?> read() async => value;
  @override
  Future<void> write(Map<String, dynamic> token) async => value = token;
  @override
  Future<void> clear() async => value = null;
}
