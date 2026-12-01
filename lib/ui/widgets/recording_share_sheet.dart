import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../minutes/minutes_client.dart';
import '../../minutes/minutes_token_store.dart';
import '../../state/export_catalog.dart';
import '../../state/recorder_controller.dart';
import '../../state/recording_time.dart';
import '../../theme/app_theme.dart';

enum RecordingShareTarget { minutes, system }

Future<bool> shareRecordingsWithSystem(
  BuildContext context, {
  required RecorderController controller,
  required List<String> audioPaths,
  required String title,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final paths = await controller.prepareLocalSharePaths(audioPaths);
  if (paths.isEmpty) throw StateError('录音文件不存在');
  if (!context.mounted) return false;
  final result = await SharePlus.instance.share(
    ShareParams(
      files: paths.map(XFile.new).toList(),
      title: title,
      subject: '录音导出',
      sharePositionOrigin: origin,
    ),
  );
  return result.status == ShareResultStatus.success;
}

Future<bool> showRecordingShareSheet(
  BuildContext context, {
  required RecorderController controller,
  required List<String> audioPaths,
  required String title,
}) async {
  final selected = List<String>.unmodifiable(audioPaths.toSet());
  final choice = await showModalBottomSheet<RecordingShareTarget>(
    context: context,
    backgroundColor: AppColors.bgCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    showDragHandle: true,
    builder: (sheetContext) => RecordingShareOptions(
      count: selected.length,
      onSelected: (target) => Navigator.pop(sheetContext, target),
    ),
  );
  if (!context.mounted || choice == null) return false;
  if (choice == RecordingShareTarget.system) {
    return shareRecordingsWithSystem(
      context,
      controller: controller,
      audioPaths: selected,
      title: title,
    );
  }
  // Reuse the controller's finished-recording check. Transcript sidecars stay
  // exclusively in the system-share payload, never in the audio upload.
  final prepared = await controller.prepareLocalSharePaths(selected);
  final ready = selected.where(prepared.contains).toList();
  if (ready.length != selected.length) throw StateError('录音文件不存在');
  if (!context.mounted) return false;
  return await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: AppColors.bgCard,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => MinutesUploadSheet(
          paths: ready,
          onUploaded: (path, receipt) => controller.setMinutesLink(
            RecordingReference(path: path),
            receipt.transcriptUrl,
          ),
        ),
      ) ??
      false;
}

class RecordingShareOptions extends StatelessWidget {
  const RecordingShareOptions({
    super.key,
    required this.count,
    required this.onSelected,
  });

  final int count;
  final ValueChanged<RecordingShareTarget> onSelected;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '分享录音 · $count 个',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (Navigator.canPop(context))
                Material(
                  color: AppColors.pillSoft,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.pop(context),
                    child: const Padding(
                      padding: EdgeInsets.all(7),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Material(
            color: AppColors.accentSoft.withValues(alpha: 0.72),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: AppColors.accent.withValues(alpha: 0.25),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.cloud_upload_outlined,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              title: const Text(
                '上传至 Minutes',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                '生成纪要和逐字稿 · 仅本人可见',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.accent,
              ),
              onTap: () => onSelected(RecordingShareTarget.minutes),
            ),
          ),
          const SizedBox(height: 12),
          Material(
            color: AppColors.bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.border),
                ),
                child: const Icon(
                  Icons.ios_share_rounded,
                  color: AppColors.textPrimary,
                  size: 19,
                ),
              ),
              title: const Text(
                '系统分享',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                '分享音频和已有逐字稿，或保存到其他应用',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
              onTap: () => onSelected(RecordingShareTarget.system),
            ),
          ),
        ],
      ),
    ),
  );
}

class MinutesUploadSheet extends StatefulWidget {
  const MinutesUploadSheet({
    super.key,
    required this.paths,
    this.client,
    this.openUrl,
    this.onUploaded,
  });

  final List<String> paths;
  final MinutesClient? client;
  final Future<bool> Function(Uri)? openUrl;
  final Future<void> Function(String path, MinutesUploadReceipt receipt)?
  onUploaded;

  @override
  State<MinutesUploadSheet> createState() => _MinutesUploadSheetState();
}

class _MinutesUploadSheetState extends State<MinutesUploadSheet> {
  late final MinutesClient _client;
  final List<MinutesUploadReceipt> _receipts = [];
  bool _loading = true;
  bool _connected = false;
  bool _busy = false;
  bool _done = false;
  String? _error;
  MinutesDeviceLogin? _login;
  int _fileIndex = 0;
  int _savedLinks = 0;
  bool _linkSaveFailed = false;
  double _progress = 0;
  int _lastPercent = -1;

  @override
  void initState() {
    super.initState();
    _client =
        widget.client ?? MinutesClient(tokenStore: SecureMinutesTokenStore());
    unawaited(_loadSession());
  }

  Future<void> _loadSession() async {
    try {
      final connected = await _client.hasSession;
      if (mounted) setState(() => _connected = connected);
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取安全登录信息，请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<bool> _open(Uri uri) =>
      widget.openUrl?.call(uri) ??
      launchUrl(uri, mode: LaunchMode.externalApplication);

  Future<void> _openLogin() async {
    final login = _login;
    if (login == null) return;
    try {
      if (!await _open(login.verificationUri) && mounted) {
        setState(() => _error = '无法打开浏览器，请点击下方按钮重试');
      }
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开浏览器，请点击下方按钮重试');
    }
  }

  Future<void> _openMinutes(Uri uri) async {
    try {
      if (await _open(uri)) return;
    } catch (_) {
      // Keep the completed receipt visible if opening another app fails.
    }
    if (mounted) setState(() => _error = '无法打开 Minutes，请稍后在浏览器查看');
  }

  Future<void> _upload() async {
    if (_busy || _loading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _savePendingLinks();
      if (_fileIndex == widget.paths.length) {
        if (mounted) setState(() => _done = true);
        return;
      }
      if (!await _client.hasSession) {
        final login = await _client.beginLogin();
        if (!mounted) return;
        setState(() => _login = login);
        await _openLogin();
        await _client.completeLogin(login);
        if (!mounted) return;
        setState(() {
          _connected = true;
          _login = null;
          _error = null;
        });
      }
      // A retry resumes after confirmed receipts, not from the first recording.
      while (_fileIndex < widget.paths.length) {
        if (!mounted) return;
        setState(() {
          _progress = 0;
          _lastPercent = -1;
        });
        final path = widget.paths[_fileIndex];
        final receipt = await _client.upload(
          File(path),
          recordedAt: recordingDateFromFileId(
            ExportCatalog.fileIdFromPath(path),
          ),
          onProgress: (sent, total) {
            final percent = (sent * 100 / total).floor();
            if (mounted && percent != _lastPercent) {
              setState(() {
                _lastPercent = percent;
                _progress = sent / total;
              });
            }
          },
        );
        if (!mounted) return;
        setState(() {
          _receipts.add(receipt);
          _fileIndex++;
        });
        await _savePendingLinks();
      }
      if (mounted) setState(() => _done = true);
    } on MinutesCancelled {
      // Closing the sheet owns cancellation and closes the HTTP client.
    } on MinutesException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '无法完成操作，请检查网络、文件和安全存储后重试');
      }
    } finally {
      if (mounted) {
        final connected = await _client.hasSession.catchError((_) => false);
        if (mounted) {
          setState(() {
            _connected = connected;
            _busy = false;
            _login = null;
          });
        }
      }
    }
  }

  Future<void> _savePendingLinks() async {
    while (_savedLinks < _receipts.length) {
      try {
        await widget.onUploaded?.call(
          widget.paths[_savedLinks],
          _receipts[_savedLinks],
        );
        _savedLinks++;
        _linkSaveFailed = false;
      } catch (_) {
        _linkSaveFailed = true;
        throw const MinutesException('录音已上传，但 Minutes 链接尚未保存。请重试保存链接，无需重新上传。');
      }
    }
  }

  Future<void> _close() async {
    if (_busy) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_login == null ? '停止上传？' : '取消登录？'),
          content: const Text('已被 Minutes 接收的录音仍会继续处理，关闭后可在 Minutes 查看。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('继续'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('停止'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (mounted) Navigator.pop(context, _done);
  }

  Future<void> _switchAccount() async {
    setState(() => _loading = true);
    try {
      await _client.signOut();
      if (mounted) setState(() => _connected = false);
    } catch (_) {
      if (mounted) setState(() => _error = '无法清除登录信息，请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final login = _login;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: AppColors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.cloud_upload_outlined,
                      color: AppColors.accent,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '上传至 Minutes',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Material(
                    color: AppColors.pillSoft,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: '关闭',
                      onPressed: _close,
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.paths.length} 个录音 · minutes.deepshape.cn',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '仅本人可见，不进入公司知识库。上传后由 Minutes 生成纪要和逐字稿。',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '上传时请保持 App 在前台。',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (login != null) ...[
                const SizedBox(height: 24),
                const Text('在浏览器用飞书登录并授权，然后返回这里。请核对授权码：'),
                const SizedBox(height: 12),
                SelectableText(
                  login.userCode,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                TextButton.icon(
                  onPressed: _openLogin,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('打开登录页面'),
                ),
                const Text('正在等待授权…', textAlign: TextAlign.center),
              ] else if (_busy) ...[
                const SizedBox(height: 24),
                Text(
                  _savedLinks < _receipts.length
                      ? '正在保存 Minutes 链接…'
                      : '正在上传 ${_fileIndex + 1}/${widget.paths.length}',
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 8),
                Text(
                  _savedLinks < _receipts.length
                      ? '正在保存在本机…'
                      : _progress >= 1
                      ? '音频已发送，等待 Minutes 确认…'
                      : '${(_progress * 100).floor()}%',
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: const TextStyle(color: AppColors.coral)),
                TextButton(
                  onPressed: () => _openMinutes(MinutesClient.baseUri),
                  child: const Text('打开 Minutes 查看'),
                ),
              ],
              if (_done) ...[
                const SizedBox(height: 24),
                Text(
                  '已提交 ${_receipts.length} 个录音',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text('转写会在后台继续，稍后可在 Minutes 查看。重复文件会复用已有稿件。'),
              ],
              for (var i = 0; i < _receipts.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.check_circle_outline,
                    color: AppColors.mint,
                  ),
                  title: Text(
                    widget.paths[i].split('/').last,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    _receipts[i].duplicate ? '已存在，使用已有稿件' : '已提交，等待转写',
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _openMinutes(_receipts[i].transcriptUrl),
                ),
              const SizedBox(height: 20),
              if (!_busy)
                FilledButton(
                  onPressed: _loading
                      ? null
                      : _done
                      ? _close
                      : _upload,
                  child: Text(
                    _loading
                        ? '正在读取登录信息…'
                        : _done
                        ? '完成'
                        : _linkSaveFailed
                        ? '重试保存链接'
                        : _connected
                        ? (_error == null ? '上传录音' : '重试未完成的上传')
                        : '飞书登录并上传',
                  ),
                ),
              if (_connected && !_busy && !_done)
                TextButton(
                  onPressed: _loading || _receipts.isNotEmpty
                      ? null
                      : _switchAccount,
                  child: const Text('切换账号'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
