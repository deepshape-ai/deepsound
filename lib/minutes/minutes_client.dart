import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'minutes_link.dart';

/// Native implementation of the device OAuth and streaming upload protocol
/// published by https://minutes.deepshape.cn/upload.py. No client secret or
/// desktop MCP process is required. All authenticated requests stay on this origin.
abstract interface class MinutesTokenStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> token);
  Future<void> clear();
}

class MinutesException implements Exception {
  const MinutesException(this.message, {this.outcomeUnknown = false});
  final String message;
  final bool outcomeUnknown;

  @override
  String toString() => message;
}

class MinutesCancelled implements Exception {}

class MinutesDeviceLogin {
  const MinutesDeviceLogin({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresAt,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final Uri verificationUri;
  final DateTime expiresAt;
  final Duration interval;
}

class MinutesUploadReceipt {
  const MinutesUploadReceipt({
    required this.id,
    required this.url,
    required this.duplicate,
  });
  final String id;
  final Uri url;
  final bool duplicate;
  Uri get transcriptUrl => MinutesTranscriptLink.fromReceipt(id, url);
}

class MinutesSummary {
  const MinutesSummary({
    required this.id,
    required this.title,
    required this.summary,
    this.status,
  });

  final String id;
  final String title;
  final String summary;
  final String? status;
}

class MinutesClient {
  MinutesClient({
    required this.tokenStore,
    http.Client? httpClient,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  }) : _http = httpClient ?? http.Client(),
       _now = now ?? DateTime.now,
       _sleep = sleep ?? Future<void>.delayed;

  static final baseUri = Uri.parse('https://minutes.deepshape.cn');
  static const clientId = 'deepsound';
  static const maxUploadBytes = 1536 * 1024 * 1024;
  final MinutesTokenStore tokenStore;
  final http.Client _http;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;
  bool _closed = false;
  final Set<Completer<void>> _pendingRequests = {};
  Future<Map<String, dynamic>>? _refreshing;

  Future<bool> get hasSession async => await tokenStore.read() != null;

  void _checkOpen() {
    if (_closed) throw MinutesCancelled();
  }

  void close() {
    _closed = true;
    for (final abort in _pendingRequests) {
      if (!abort.isCompleted) abort.complete();
    }
    _pendingRequests.clear();
    _http.close();
  }

  Future<void> signOut() => tokenStore.clear();

  static Uri trustedUri(String value) {
    final uri = baseUri.resolve(value);
    if (uri.origin != baseUri.origin || uri.userInfo.isNotEmpty) {
      throw const MinutesException('Minutes 返回了无效的链接，请稍后再试');
    }
    return uri;
  }

  Map<String, dynamic> _json(String body) {
    try {
      final value = jsonDecode(body);
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      // Do not expose response bodies: OAuth responses may contain credentials.
    }
    throw const MinutesException('Minutes 返回了无效的响应，请稍后再试');
  }

  Future<Map<String, dynamic>> _form(
    String path,
    Map<String, String> body,
  ) async {
    _checkOpen();
    final abort = Completer<void>();
    _pendingRequests.add(abort);
    final request =
        http.AbortableRequest(
            'POST',
            baseUri.resolve(path),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..bodyFields = body;
    http.Response response;
    try {
      final streamed = await _http
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(
        streamed,
      ).timeout(const Duration(seconds: 30));
    } finally {
      if (!abort.isCompleted) abort.complete();
      _pendingRequests.remove(abort);
    }
    _checkOpen();
    final data = _json(response.body);
    if (response.statusCode >= 500) {
      throw const MinutesException('Minutes 暂时不可用，请稍后重试');
    }
    if ((response.statusCode < 200 || response.statusCode >= 300) &&
        data['error'] == null) {
      throw const MinutesException('Minutes 拒绝了登录请求，请重试');
    }
    return data;
  }

  Future<MinutesDeviceLogin> beginLogin() async {
    final data = await _form('/oauth/device', {'client_id': clientId});
    final code = data['device_code'];
    final userCode = data['user_code'];
    final verification =
        data['verification_uri_complete'] ?? data['verification_uri'];
    final expires = data['expires_in'];
    if (code is! String ||
        code.isEmpty ||
        userCode is! String ||
        verification is! String ||
        expires is! num ||
        expires <= 0) {
      throw const MinutesException('无法开始 Minutes 登录，请重试');
    }
    final interval = data['interval'];
    return MinutesDeviceLogin(
      deviceCode: code,
      userCode: userCode,
      verificationUri: trustedUri(verification),
      expiresAt: _now().add(Duration(seconds: expires.toInt())),
      interval: Duration(
        seconds: interval is num ? interval.toInt().clamp(1, 30) : 5,
      ),
    );
  }

  Future<void> completeLogin(MinutesDeviceLogin login) async {
    var interval = login.interval;
    while (_now().isBefore(login.expiresAt)) {
      await _sleep(interval);
      _checkOpen();
      if (!_now().isBefore(login.expiresAt)) break;
      final data = await _form('/oauth/token', {
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'device_code': login.deviceCode,
      });
      if (data['access_token'] is String) {
        await _saveToken(data);
        return;
      }
      switch (data['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval = Duration(seconds: (interval.inSeconds + 2).clamp(1, 30));
          continue;
        case 'access_denied':
          throw const MinutesException('你取消了 Minutes 授权');
        case 'expired_token':
          throw const MinutesException('登录已超时，请重新登录');
        default:
          throw const MinutesException('Minutes 登录未完成，请重试');
      }
    }
    throw const MinutesException('登录已超时，请重新登录');
  }

  Future<Map<String, dynamic>> _saveToken(
    Map<String, dynamic> data, {
    String? previousRefreshToken,
  }) async {
    _checkOpen();
    final access = data['access_token'];
    final refresh = data['refresh_token'] ?? previousRefreshToken;
    final expires = data['expires_in'];
    if (access is! String ||
        access.isEmpty ||
        refresh is! String ||
        refresh.isEmpty ||
        expires is! num ||
        expires <= 0) {
      throw const MinutesException('Minutes 登录响应不完整，请重新登录');
    }
    final token = <String, dynamic>{
      'access_token': access,
      'refresh_token': refresh,
      'expires_at': _now()
          .add(Duration(seconds: expires.toInt()))
          .millisecondsSinceEpoch,
    };
    await tokenStore.write(token);
    return token;
  }

  Future<String> _accessToken() async {
    _checkOpen();
    final token = await tokenStore.read();
    if (token == null) {
      throw const MinutesException('请先登录 Minutes');
    }
    final access = token['access_token'];
    final expiry = token['expires_at'];
    if (access is String &&
        access.isNotEmpty &&
        expiry is num &&
        expiry >
            _now().add(const Duration(seconds: 60)).millisecondsSinceEpoch) {
      return access;
    }
    final pending = _refreshing;
    if (pending != null) return (await pending)['access_token'] as String;
    final refresh = _refreshToken(token);
    _refreshing = refresh;
    try {
      return (await refresh)['access_token'] as String;
    } finally {
      _refreshing = null;
    }
  }

  Future<Map<String, dynamic>> _refreshToken(Map<String, dynamic> token) async {
    final refresh = token['refresh_token'];
    if (refresh is! String || refresh.isEmpty) {
      await tokenStore.clear();
      throw const MinutesException('登录已失效，请重新登录');
    }
    final data = await _form('/oauth/token', {
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
    });
    if (data['error'] != null) {
      await tokenStore.clear();
      throw const MinutesException('登录已失效，请重新登录');
    }
    return _saveToken(data, previousRefreshToken: refresh);
  }

  /// Streams the original audio, without buffering the recording in memory.
  /// kb=0 deliberately overrides the service's automatic knowledge-base default.
  Future<MinutesUploadReceipt> upload(
    File file, {
    DateTime? recordedAt,
    void Function(int sent, int total)? onProgress,
  }) async {
    _checkOpen();
    final name = file.uri.pathSegments.last;
    if (!RegExp(
      r'\.(mp3|m4a|wav|aac|ogg|opus|flac|amr|mp4|webm|wma)$',
      caseSensitive: false,
    ).hasMatch(name)) {
      throw const MinutesException('此文件不是可上传的音频，请先完成下载和解密');
    }
    final size = await file.length();
    if (size == 0 || size > maxUploadBytes) {
      throw const MinutesException('录音不能为空，且不能超过 1.5 GB');
    }
    final access = await _accessToken();
    _checkOpen();
    final uri = baseUri
        .resolve('/api/upload')
        .replace(
          queryParameters: {
            'name': name,
            'kb': '0',
            if (recordedAt != null)
              'recorded_at': recordedAt.toUtc().toIso8601String(),
          },
        );
    final abort = Completer<void>();
    _pendingRequests.add(abort);
    final request = _AudioRequest(uri, file, size, onProgress, abort.future)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer $access',
        'Content-Type': 'application/octet-stream',
      });
    http.Response response;
    try {
      final streamed = await _http
          .send(request)
          .timeout(const Duration(minutes: 30));
      response = await http.Response.fromStream(
        streamed,
      ).timeout(const Duration(seconds: 30));
      _checkOpen();
    } catch (_) {
      _checkOpen();
      throw const MinutesException(
        '连接中断，上传结果尚未确认。请先到 Minutes 查看，再决定是否重新上传。',
        outcomeUnknown: true,
      );
    } finally {
      // Future.timeout alone does not stop an HTTP upload. Abort the underlying
      // stream as well so retry/cancel cannot leave a hidden transfer running.
      if (!abort.isCompleted) abort.complete();
      _pendingRequests.remove(abort);
    }
    if (response.statusCode == 401) {
      await tokenStore.clear();
      throw const MinutesException('登录已过期，请重新登录后上传');
    }
    if (response.statusCode == 413) {
      throw const MinutesException('文件超过 Minutes 的大小限制');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MinutesException(
        response.statusCode >= 500
            ? 'Minutes 暂时不可用，上传结果尚未确认，请先到 Minutes 查看。'
            : 'Minutes 未接受此录音（${response.statusCode}），请稍后再试',
        outcomeUnknown: response.statusCode >= 500,
      );
    }
    try {
      final data = _json(response.body);
      final id = data['id'];
      if (id is! String || id.isEmpty || data['error'] != null) {
        throw const FormatException();
      }
      final url = data['url'];
      return MinutesUploadReceipt(
        id: id,
        url: url is String ? trustedUri(url) : baseUri,
        duplicate: data['duplicate'] == true,
      );
    } catch (_) {
      throw const MinutesException(
        '录音已发送，但无法确认回执。请到 Minutes 查看后再决定是否重新上传。',
        outcomeUnknown: true,
      );
    }
  }

  static final RegExp _sessionHeadingRe = RegExp(
    r'^##\s+\d+\.\s+\S+\s+(.+)$',
  );
  static final RegExp _docHeadingRe = RegExp(r'^#\s*录音纪要：(.+)$');
  static final RegExp _jobIdRe = RegExp(r'^[A-Za-z0-9_-]+$');

  static MinutesSummary parseMinutesMarkdown(String id, String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    String docTitle = '';
    final sessions = <({bool work, String title, String summary})>[];

    String? curTitle;
    var curWork = true;
    var inMetaOrSection = false;
    final sumLines = <String>[];

    void flushSession() {
      if (curTitle == null) return;
      final t = curTitle!;
      final cleanTitle =
          (t == '（非工作内容）' || t == '（整理失败）') ? '' : t;
      sessions.add((
        work: curWork,
        title: cleanTitle,
        summary: sumLines.join(' ').trim(),
      ));
      curTitle = null;
      curWork = true;
      inMetaOrSection = false;
      sumLines.clear();
    }

    for (final raw in lines) {
      final line = raw.trim();
      final docMatch = _docHeadingRe.firstMatch(line);
      if (docMatch != null && docTitle.isEmpty) {
        docTitle = docMatch
            .group(1)!
            .trim()
            .replaceFirst(
              RegExp(
                r'\.(mp3|m4a|wav|aac|ogg|opus|flac|amr|mp4|webm|wma)$',
                caseSensitive: false,
              ),
              '',
            );
        continue;
      }
      final secMatch = _sessionHeadingRe.firstMatch(line);
      if (secMatch != null) {
        flushSession();
        curTitle = secMatch.group(1)!.trim();
        curWork = !line.contains('非工作内容');
        inMetaOrSection = false;
        continue;
      }
      if (curTitle == null || line.isEmpty) continue;
      if (line.startsWith('参与：')) {
        if (line.contains('非工作内容')) curWork = false;
        continue;
      }
      if (line.startsWith('**') ||
          line.startsWith('- ') ||
          line.startsWith('涉及：')) {
        inMetaOrSection = true;
        continue;
      }
      if (!inMetaOrSection) {
        sumLines.add(line);
      }
    }
    flushSession();

    final ordered = [
      ...sessions.where((s) => s.work),
      ...sessions.where((s) => !s.work),
    ];
    var title = '';
    for (final s in ordered) {
      if (s.title.isNotEmpty) {
        title = s.title;
        break;
      }
    }
    if (title.isEmpty) title = docTitle;

    final withSummary = ordered.where((s) => s.summary.isNotEmpty).toList();
    final summary = withSummary.length == 1
        ? withSummary.single.summary
        : withSummary
              .map((s) => s.title.isNotEmpty ? '${s.title}：${s.summary}' : s.summary)
              .join('\n');

    return MinutesSummary(id: id, title: title, summary: summary);
  }

  Future<http.Response> _authorizedGet(String path, String access) async {
    _checkOpen();
    final abort = Completer<void>();
    _pendingRequests.add(abort);
    final request =
        http.AbortableRequest(
            'GET',
            baseUri.resolve(path),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers.addAll({'Authorization': 'Bearer $access'});
    try {
      final streamed = await _http
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(const Duration(seconds: 30));
      _checkOpen();
      return response;
    } on MinutesException {
      rethrow;
    } catch (_) {
      _checkOpen();
      throw const MinutesException('无法连接 Minutes，请检查网络后重试');
    } finally {
      if (!abort.isCompleted) abort.complete();
      _pendingRequests.remove(abort);
    }
  }

  Future<http.Response> _authorizedJsonPost(
    String path,
    String access,
    Map<String, dynamic> payload,
  ) async {
    _checkOpen();
    final abort = Completer<void>();
    _pendingRequests.add(abort);
    final request =
        http.AbortableRequest(
            'POST',
            baseUri.resolve(path),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers.addAll({
            'Authorization': 'Bearer $access',
            'Content-Type': 'application/json',
          })
          ..body = jsonEncode(payload);
    try {
      final streamed = await _http
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(const Duration(seconds: 30));
      _checkOpen();
      return response;
    } on MinutesException {
      rethrow;
    } catch (_) {
      _checkOpen();
      throw const MinutesException('无法连接 Minutes，请检查网络后重试');
    } finally {
      if (!abort.isCompleted) abort.complete();
      _pendingRequests.remove(abort);
    }
  }

  Future<MinutesSummary> fetchSummary(String jobId) async {
    if (!_jobIdRe.hasMatch(jobId)) {
      throw const MinutesException('无效的 Minutes 录音编号');
    }
    final access = await _accessToken();
    _checkOpen();
    final resp = await _authorizedGet('/api/jobs/$jobId/minutes', access);
    if (resp.statusCode == 401) {
      await tokenStore.clear();
      throw const MinutesException('登录已过期，请重新登录 Minutes');
    }
    if (resp.statusCode == 200) {
      final data = _json(resp.body);
      final status = data['status'] as String?;
      var title = (data['title'] as String? ?? '').trim();
      var summary = (data['summary'] as String? ?? '').trim();
      if (title.isEmpty && summary.isEmpty) {
        final md = (data['minutes_md'] as String? ?? '').trim();
        if (md.isNotEmpty) {
          final parsed = parseMinutesMarkdown(jobId, md);
          title = parsed.title;
          summary = parsed.summary;
        }
      }
      if (title.isEmpty && summary.isEmpty) {
        if (status == 'queued' || status == 'running') {
          throw const MinutesException('Minutes 正在转写中，请稍后再同步');
        }
        if (status == 'failed') {
          throw const MinutesException('Minutes 转写失败，请到网页查看');
        }
      }
      return MinutesSummary(
        id: jobId,
        title: title,
        summary: summary,
        status: status,
      );
    }
    if (resp.statusCode != 404) {
      throw MinutesException(
        resp.statusCode >= 500
            ? 'Minutes 暂时不可用，请稍后重试'
            : '无法从 Minutes 拉取文本（${resp.statusCode}）',
      );
    }

    // Fallback for production servers that expose MCP read_minutes without /api/jobs/{jid}/minutes.
    final mcpResp = await _authorizedJsonPost('/mcp', access, {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': {
        'name': 'read_minutes',
        'arguments': {'id': jobId},
      },
    });
    if (mcpResp.statusCode == 401) {
      await tokenStore.clear();
      throw const MinutesException('登录已过期，请重新登录 Minutes');
    }
    if (mcpResp.statusCode < 200 || mcpResp.statusCode >= 300) {
      throw MinutesException('无法从 Minutes 拉取文本（${mcpResp.statusCode}）');
    }
    final rpc = _json(mcpResp.body);
    final result = rpc['result'];
    if (result is! Map<String, dynamic>) {
      throw const MinutesException('Minutes 返回了无效的纪要数据');
    }
    final content = result['content'];
    var text = '';
    if (content is List && content.isNotEmpty && content.first is Map) {
      text = (content.first['text'] as String? ?? '').trim();
    }
    if (result['isError'] == true) {
      throw MinutesException(text.isNotEmpty ? text : '无法读取 Minutes 纪要');
    }
    if (text.isEmpty || text.contains('纪要未生成')) {
      throw const MinutesException('Minutes 纪要尚未生成，请等待转写完成后再同步');
    }
    return parseMinutesMarkdown(jobId, text);
  }
}

class _AudioRequest extends http.BaseRequest with http.Abortable {
  _AudioRequest(
    Uri uri,
    this.file,
    int size,
    this.onProgress,
    this.abortTrigger,
  ) : super('POST', uri) {
    contentLength = size;
  }

  final File file;
  final void Function(int, int)? onProgress;
  @override
  final Future<void> abortTrigger;

  @override
  http.ByteStream finalize() {
    super.finalize();
    var sent = 0;
    return http.ByteStream(
      file.openRead().map((chunk) {
        sent += chunk.length;
        onProgress?.call(sent, contentLength!);
        return chunk;
      }),
    );
  }
}
