import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/apple_speech.dart';
import '../../ai/stt_types.dart';
import '../../minutes/minutes_client.dart';
import '../../minutes/minutes_link.dart';
import '../../state/export_catalog.dart';
import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import '../recording_navigation.dart';
import '../widgets/inline_player.dart';
import '../widgets/recording_share_sheet.dart';
import '../widgets/scan_sheet.dart';
import '../widgets/widgets.dart';

class _RecordingNoteDialog extends StatefulWidget {
  const _RecordingNoteDialog({required this.initial, required this.onSave});
  final String initial;
  final Future<void> Function(String) onSave;

  @override
  State<_RecordingNoteDialog> createState() => _RecordingNoteDialogState();
}

class _RecordingNoteDialogState extends State<_RecordingNoteDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_text.text);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = '备注未能保存，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('录音备注'),
      content: SingleChildScrollView(
        child: TextField(
          key: const ValueKey('recording-note-input'),
          controller: _text,
          autofocus: true,
          enabled: !_saving,
          minLines: 3,
          maxLines: 8,
          maxLength: 5000,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            hintText: '填写录音备注…',
            helperText: '仅保存在本机；清空并保存可删除备注',
            helperMaxLines: 2,
            errorText: _error,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存备注'),
        ),
      ],
    ),
  );
}

class _MinutesLinkDialog extends StatefulWidget {
  const _MinutesLinkDialog({this.initial});
  final Uri? initial;

  @override
  State<_MinutesLinkDialog> createState() => _MinutesLinkDialogState();
}

class _MinutesLinkDialogState extends State<_MinutesLinkDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final url = MinutesTranscriptLink.parse(_text.text);
      Navigator.pop(context, url.toString());
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('关联 Minutes 网页'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('粘贴这条录音对应的 Minutes 稿件链接。查看时会打开网页，可能需要飞书登录。'),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Minutes 链接',
              hintText: 'https://minutes.deepshape.cn/t/20261130-4ed569fa',
              errorText: _error,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
    ),
    actions: [
      if (widget.initial != null)
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('解除关联'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存链接')),
    ],
  );
}

class RecordingDetailScreen extends StatefulWidget {
  const RecordingDetailScreen({
    super.key,
    required this.reference,
    this.openUrl,
  });

  final RecordingReference reference;
  final Future<bool> Function(Uri)? openUrl;

  @override
  State<RecordingDetailScreen> createState() => _RecordingDetailScreenState();
}

class _RecordingDetailScreenState extends State<RecordingDetailScreen> {
  bool _showTranslation = false;
  bool _selectionInitialized = false;
  bool _syncingMinutes = false;
  String? _selectedRecordingLanguage;
  Timer? _liveTimer;
  int _elapsedSeconds = 0;

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  void _syncLiveTimer(bool ticking) {
    if (ticking && _liveTimer == null) {
      _liveTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _elapsedSeconds++);
      });
    } else if (!ticking && _liveTimer != null) {
      _liveTimer?.cancel();
      _liveTimer = null;
    }
  }

  static String _formatClock(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m : $s';
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openMinutes(Uri link) async {
    try {
      final opened =
          await (widget.openUrl?.call(link) ??
              launchUrl(link, mode: LaunchMode.externalApplication));
      if (!opened) _notice('无法打开 Minutes 网页，请稍后重试');
    } catch (_) {
      _notice('无法打开 Minutes 网页，请稍后重试');
    }
  }

  Future<void> _syncMinutesText(RecordingViewData recording) async {
    if (_syncingMinutes) return;
    setState(() => _syncingMinutes = true);
    try {
      final result = await context.read<RecorderController>().syncMinutesText(
        recording.reference,
      );
      if (!mounted) return;
      final hasTitle = result.title?.isNotEmpty == true;
      final hasSummary = result.summary?.isNotEmpty == true;
      _notice(
        hasTitle && hasSummary
            ? '已同步 Minutes 标题与概要'
            : hasTitle
            ? '已同步 Minutes 标题'
            : '已同步 Minutes 概要',
      );
    } on MinutesException catch (error) {
      _notice(error.message);
    } on StateError catch (error) {
      _notice(error.message);
    } on ArgumentError catch (error) {
      _notice('${error.message ?? error}');
    } catch (_) {
      _notice('同步 Minutes 文本失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _syncingMinutes = false);
    }
  }

  Future<void> _editNote(RecordingViewData recording) async {
    final controller = context.read<RecorderController>();
    await showDialog<void>(
      context: context,
      builder: (_) => _RecordingNoteDialog(
        initial: controller.recordingNoteFor(recording.reference),
        onSave: (value) =>
            controller.setRecordingNote(recording.reference, value),
      ),
    );
  }

  Future<void> _editMinutesLink(RecordingViewData recording) async {
    final controller = context.read<RecorderController>();
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _MinutesLinkDialog(
        initial: controller.minutesLinkFor(recording.reference),
      ),
    );
    if (value == null || !mounted) return;
    try {
      await controller.setMinutesLink(
        recording.reference,
        value.isEmpty ? null : MinutesTranscriptLink.parse(value),
      );
      _notice(value.isEmpty ? '已解除本地关联，Minutes 稿件保留' : '已关联 Minutes 网页');
    } catch (_) {
      _notice('无法保存 Minutes 关联，请重试');
    }
  }

  Future<void> _share(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    try {
      await showRecordingShareSheet(
        context,
        controller: context.read<RecorderController>(),
        audioPaths: [path],
        title: recording.title,
      );
    } catch (error) {
      _notice('无法分享，请重试');
    }
  }

  Future<void> _save(RecordingViewData recording) async {
    if (recording.audioLocked || recording.path == null) return;
    try {
      if (Platform.isIOS) {
        await shareRecordingsWithSystem(
          context,
          controller: context.read<RecorderController>(),
          audioPaths: [recording.path!],
          title: recording.title,
        );
        return;
      }
      final destination = await getDirectoryPath(
        confirmButtonText: '保存',
        canCreateDirectories: true,
      );
      if (destination == null || !mounted) return;
      final result = await context.read<RecorderController>().saveLocalCopies([
        recording.path!,
      ], destination);
      _notice(
        result.failed.isEmpty
            ? '已保存录音${result.transcripts > 0 ? '和转写文本' : ''}'
            : '保存失败，请重试',
      );
    } catch (error) {
      _notice('无法保存，请重试');
    }
  }

  Future<void> _rename(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    final label = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: '重命名录音',
        label: '录音名称',
        initialName: ExportCatalog.editableLabelFromPath(path),
        maxLength: 100,
        validate: (value) {
          ExportCatalog.renamedFileName(path, value);
          return value.trim();
        },
      ),
    );
    if (label == null || !mounted) return;
    try {
      await context.read<RecorderController>().renameLocalExport(path, label);
    } catch (error) {
      _notice('无法重命名，请检查名称后重试');
    }
  }

  Future<void> _transcribe(
    RecordingViewData recording, {
    String? sourceLanguage,
    bool prepareLanguages = false,
  }) async {
    final controller = context.read<RecorderController>();
    if (recording.audioLocked ||
        recording.processing ||
        controller.fileProcessingBusy) {
      return;
    }
    final apple = controller.speechProvider == SttProvider.apple;
    if (recording.text.isNotEmpty) {
      if (apple) {
        final choice = await showDialog<(String, bool)>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('重新转写？'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('成功后将替换当前文本、自定义说话人姓名和译文。失败时保留现有结果。'),
                const SizedBox(height: 20),
                _AppleTranscriptionForm(
                  reference: widget.reference,
                  initialLanguage:
                      _selectedRecordingLanguage ?? recording.sourceLanguage,
                  enabled: true,
                  retranscribing: true,
                  onLanguageChanged: (language) =>
                      _selectedRecordingLanguage = language,
                  onSubmit: (language, prepare) async =>
                      Navigator.pop(dialogContext, (language, prepare)),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        sourceLanguage = choice.$1;
        prepareLanguages = choice.$2;
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('重新转写？'),
            content: const Text('成功后将替换当前文本、自定义说话人姓名和译文。失败时保留现有结果。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('重新转写'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
    }
    if (apple && sourceLanguage == null) return;
    await controller.transcribeRecording(
      widget.reference,
      sourceLanguage: apple ? sourceLanguage : null,
      prepareLanguages: apple && prepareLanguages,
    );
  }

  Future<void> _speakers(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    final controller = context.read<RecorderController>();
    final speaker = await showModalBottomSheet<TranscriptSpeaker>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .65,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  '说话人姓名',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              for (final speaker in controller.transcriptSpeakersForPath(path))
                ListTile(
                  title: Text(speaker.displayLabel),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => Navigator.pop(context, speaker),
                ),
            ],
          ),
        ),
      ),
    );
    if (speaker == null || !mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: '重命名说话人',
        label: '说话人姓名',
        initialName: speaker.displayLabel,
        maxLength: 40,
        inputKey: const ValueKey('speaker-name-input'),
        validate: (value) {
          final name = value
              .trim()
              .replaceFirst(RegExp(r'[:：]\s*$'), '')
              .trimRight();
          if (name.isEmpty) throw ArgumentError('请输入说话人姓名');
          return name;
        },
      ),
    );
    if (name == null || !mounted) return;
    try {
      await controller.renameTranscriptSpeaker(path, speaker.id, name);
    } catch (error) {
      _notice('无法保存姓名，请重试');
    }
  }

  Future<void> _translate(RecordingViewData recording) async {
    final controller = context.read<RecorderController>();
    final languages = controller.appleCapabilities.translationLanguages;
    if (languages.isEmpty) {
      _notice('此设备不支持 Apple 翻译');
      return;
    }
    final pair = await showDialog<(String, String, bool)>(
      context: context,
      builder: (_) => _TranslationDialog(
        languages: languages,
        preparedSource:
            controller.appleCapabilities.translationStatus ==
                SpeechResourceStatus.ready
            ? controller.appleSourceLanguage
            : null,
        preparedTarget:
            controller.appleCapabilities.translationStatus ==
                SpeechResourceStatus.ready
            ? controller.translationTargetLanguage
            : null,
        source: recording.sourceLanguage ?? controller.appleSourceLanguage,
        target:
            recording.translation?.targetLanguage ??
            controller.translationTargetLanguage,
      ),
    );
    if (pair == null || !mounted) return;
    if (pair.$3) {
      await controller.prepareRecordingTranslation(
        widget.reference,
        sourceLanguage: pair.$1,
        targetLanguage: pair.$2,
      );
    } else {
      await controller.translateRecording(
        widget.reference,
        sourceLanguage: pair.$1,
        targetLanguage: pair.$2,
      );
    }
    if (mounted &&
        controller.recordingView(widget.reference).translation != null) {
      setState(() => _showTranslation = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final recording = c.recordingView(widget.reference);
    if (!_selectionInitialized) {
      _selectionInitialized = true;
      _showTranslation =
          recording.live && recording.mode == SttDisplayMode.translation;
    }
    final isLiveMode = recording.live || recording.audioLocked;
    _syncLiveTimer(recording.live && !recording.paused && c.recording);

    final translated = recording.translation?.text ?? '';
    final hasTranslation = translated.isNotEmpty;
    final source = normalizeSttText(recording.text);
    final text = _showTranslation && hasTranslation ? translated : source;
    final fileReady = recording.path != null && !recording.audioLocked;
    final minutesLink = c.minutesLinkFor(recording.reference);
    final note = c.recordingNoteFor(recording.reference);
    final canEditNote =
        recording.reference.fileId != null || recording.path != null;
    final canProcess = fileReady && !c.fileProcessingBusy && !c.isLiveSession;
    final canOfferTranslation =
        source.isNotEmpty && !recording.live && c.appleCapabilities.supported;
    final hasReaderHeader =
        recording.processing ||
        recording.error != null ||
        (source.isEmpty && translated.isEmpty) ||
        (recording.path == null && !recording.live && !recording.audioLocked);
    final hasSpeakers =
        recording.path != null &&
        c.transcriptSpeakersForPath(recording.path!).isNotEmpty;

    if (isLiveMode) {
      return _buildLiveScaffold(
        context,
        c: c,
        recording: recording,
        source: source,
        translated: translated,
        hasTranslation: hasTranslation,
        text: text,
        hasReaderHeader: hasReaderHeader,
      );
    }

    return GradientScaffold(
      key: ValueKey('recording-detail-${widget.reference.key}'),
      appBar: AppBar(
        leadingWidth: 58,
        leading: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Center(
            child: _CircleHeaderButton(
              child: const BackButton(color: AppColors.textPrimary),
            ),
          ),
        ),
        title: Text(
          recording.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          _CircleHeaderButton(
            child: IconButton(
              tooltip: '分享录音',
              onPressed: fileReady ? () => _share(recording) : null,
              icon: Icon(
                Icons.ios_share_rounded,
                size: 19,
                color: fileReady ? AppColors.accent : AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _CircleHeaderButton(
            child: PopupMenuButton<String>(
              tooltip: '更多操作',
              icon: const Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: AppColors.textPrimary,
              ),
              onSelected: (action) {
                switch (action) {
                  case 'rename':
                    _rename(recording);
                  case 'save':
                    _save(recording);
                  case 'transcribe':
                    _transcribe(recording);
                  case 'speakers':
                    _speakers(recording);
                  case 'minutes':
                    _editMinutesLink(recording);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'minutes',
                  enabled: fileReady,
                  child: Text(
                    minutesLink == null ? '关联 Minutes 网页' : '修改 Minutes 关联',
                  ),
                ),
                PopupMenuItem(
                  value: 'rename',
                  enabled: fileReady,
                  child: const Text('重命名'),
                ),
                PopupMenuItem(
                  value: 'save',
                  enabled: fileReady,
                  child: const Text('保存录音'),
                ),
                if (source.isNotEmpty && c.autoTranscribe)
                  PopupMenuItem(
                    value: 'transcribe',
                    enabled:
                        canProcess &&
                        (c.speechProvider == SttProvider.apple ||
                            c.sttConfigured),
                    child: const Text('重新转写'),
                  ),
                if (hasSpeakers)
                  PopupMenuItem(
                    value: 'speakers',
                    enabled: fileReady && !recording.processing,
                    child: const Text('说话人姓名'),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
        ],
      ),
      bottom: fileReady
          ? Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.88),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                border: const Border(
                  top: BorderSide(color: AppColors.border),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: InlinePlayer(
                        path: recording.path!,
                        fileId: recording.reference.fileId,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (minutesLink != null) ...[
                  _MinutesBannerCard(
                    link: minutesLink,
                    onOpen: () => _openMinutes(minutesLink),
                    onSync: () => _syncMinutesText(recording),
                    syncing: _syncingMinutes,
                    onEdit: () => _editMinutesLink(recording),
                  ),
                  const SizedBox(height: 10),
                ],
                _LocalNoteCard(
                  note: note,
                  canEdit: canEditNote,
                  onEdit: () => _editNote(recording),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _TranscriptCard(
                    hasTranslation: hasTranslation,
                    showTranslation: _showTranslation,
                    onSelectTranslation: (v) =>
                        setState(() => _showTranslation = v),
                    titleLabel: '文字记录',
                    processing: recording.processing,
                    hasSpeakers: hasSpeakers && fileReady && !recording.processing,
                    onSpeakers: () => _speakers(recording),
                    canOfferTranslation: canOfferTranslation,
                    canProcess: canProcess,
                    onTranslate: () => _translate(recording),
                    copyTooltip: _showTranslation && hasTranslation
                        ? '复制译文'
                        : '复制原文',
                    onCopy: text.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            _notice(
                              _showTranslation && hasTranslation
                                  ? '已复制译文'
                                  : '已复制原文',
                            );
                          },
                    child: IndexedStack(
                      index: _showTranslation && hasTranslation ? 1 : 0,
                      children: [
                        for (final translation in [false, true])
                          RecordingTextReader(
                            key: ValueKey(
                              translation
                                  ? 'translation-reader'
                                  : 'source-reader',
                            ),
                            text: translation ? translated : source,
                            live: recording.live,
                            visible:
                                translation ==
                                (_showTranslation && hasTranslation),
                            header:
                                !hasReaderHeader ||
                                    (translation && !hasTranslation)
                                ? null
                                : _ReaderHeaderContent(
                                    recording: recording,
                                    source: source,
                                    translated: translated,
                                    canProcess: canProcess,
                                    controller: c,
                                    minutesLink: minutesLink,
                                    selectedRecordingLanguage:
                                        _selectedRecordingLanguage,
                                    onLanguageChanged: (language) =>
                                        _selectedRecordingLanguage = language,
                                    onShare: () => _share(recording),
                                    onOpenMinutes: minutesLink == null
                                        ? null
                                        : () => _openMinutes(minutesLink),
                                    onSyncMinutes: minutesLink == null
                                        ? null
                                        : () => _syncMinutesText(recording),
                                    syncingMinutes: _syncingMinutes,
                                    onTranscribe: ({
                                      sourceLanguage,
                                      prepareLanguages = false,
                                    }) => _transcribe(
                                      recording,
                                      sourceLanguage: sourceLanguage,
                                      prepareLanguages: prepareLanguages,
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveScaffold(
    BuildContext context, {
    required RecorderController c,
    required RecordingViewData recording,
    required String source,
    required String translated,
    required bool hasTranslation,
    required String text,
    required bool hasReaderHeader,
  }) {
    final hasLiveText = source.isNotEmpty || translated.isNotEmpty;
    final statusLabel = recording.live
        ? (recording.paused ? '已暂停' : '录音中')
        : '正在保存录音';
    final statusColor = recording.live && !recording.paused
        ? AppColors.stopCrimson
        : AppColors.textSecondary;

    return GradientScaffold(
      key: ValueKey('recording-detail-${widget.reference.key}'),
      strongMist: true,
      bottom: _LiveControls(recording: recording),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 20, 6),
              child: Row(
                children: [
                  _CircleHeaderButton(
                    child: const BackButton(color: AppColors.textPrimary),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '后台保留录音 · 返回',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const DeepsoundBrandIcon(size: 24),
                  const SizedBox(width: 6),
                  const Text(
                    'deepsound',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (c.connected)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.9),
                    shape: const StadiumBorder(
                      side: BorderSide(color: AppColors.border),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => RecordingNavigation.openDevice(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.mic_rounded,
                              size: 14,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              c.info?.battery != null
                                  ? '${c.displayDeviceName} · ${c.info!.battery}%'
                                  : c.displayDeviceName,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!hasLiveText)
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '让每一次对话\n都值得留下',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            height: 1.32,
                            letterSpacing: -0.4,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              statusLabel,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _formatClock(_elapsedSeconds),
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            color: AppColors.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 28),
                        NeedleWaveform(
                          barCount: 44,
                          height: 76,
                          progress: 0.56,
                          phase: _elapsedSeconds,
                          activeColor: Colors.white,
                          inactiveColor: Colors.white.withValues(alpha: 0.35),
                          playheadColor: Colors.white,
                        ),
                        if (recording.error != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            recording.error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppColors.stopCrimson,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _formatClock(_elapsedSeconds),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NeedleWaveform(
                      barCount: 40,
                      height: 36,
                      progress: 0.56,
                      phase: _elapsedSeconds,
                      activeColor: AppColors.accent,
                      inactiveColor: AppColors.accent.withValues(alpha: 0.28),
                      playheadColor: AppColors.highlightPurple,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: _TranscriptCard(
                        hasTranslation: hasTranslation,
                        showTranslation: _showTranslation,
                        onSelectTranslation: (v) =>
                            setState(() => _showTranslation = v),
                        titleLabel: recording.paused
                            ? '已暂停'
                            : (!recording.transcriptionEnabled ||
                                      recording.provider == SttProvider.moss
                                  ? '录音中'
                                  : '实时转写'),
                        processing: recording.processing,
                        hasSpeakers: false,
                        onSpeakers: () {},
                        canOfferTranslation: false,
                        canProcess: false,
                        onTranslate: () {},
                        copyTooltip: _showTranslation && hasTranslation
                            ? '复制译文'
                            : '复制原文',
                        onCopy: text.isEmpty
                            ? null
                            : () async {
                                await Clipboard.setData(
                                  ClipboardData(text: text),
                                );
                                _notice(
                                  _showTranslation && hasTranslation
                                      ? '已复制译文'
                                      : '已复制原文',
                                );
                              },
                        child: IndexedStack(
                          index: _showTranslation && hasTranslation ? 1 : 0,
                          children: [
                            for (final translation in [false, true])
                              RecordingTextReader(
                                key: ValueKey(
                                  translation
                                      ? 'translation-reader'
                                      : 'source-reader',
                                ),
                                text: translation ? translated : source,
                                live: recording.live,
                                visible:
                                    translation ==
                                    (_showTranslation && hasTranslation),
                                header:
                                    !hasReaderHeader ||
                                        (translation && !hasTranslation)
                                    ? null
                                    : _ReaderHeaderContent(
                                        recording: recording,
                                        source: source,
                                        translated: translated,
                                        canProcess: false,
                                        controller: c,
                                        minutesLink: null,
                                        selectedRecordingLanguage:
                                            _selectedRecordingLanguage,
                                        onLanguageChanged: (language) =>
                                            _selectedRecordingLanguage =
                                                language,
                                        onShare: () {},
                                        onOpenMinutes: null,
                                        onTranscribe: ({
                                          sourceLanguage,
                                          prepareLanguages = false,
                                        }) {},
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadow,
      ),
      child: Center(child: child),
    );
  }
}

class _MinutesBannerCard extends StatelessWidget {
  const _MinutesBannerCard({
    required this.link,
    required this.onOpen,
    required this.onEdit,
    this.onSync,
    this.syncing = false,
  });

  final Uri link;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback? onSync;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      borderRadius: 20,
      padding: EdgeInsets.zero,
      backgroundColor: AppColors.accentSoft,
      borderColor: AppColors.accent.withValues(alpha: 0.22),
      shadow: false,
      child: InkWell(
        key: const ValueKey('recording-minutes-link'),
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.open_in_new_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '在 Minutes 查看纪要和逐字稿',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      link.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              if (onSync != null)
                IconButton(
                  key: const ValueKey('banner-sync-minutes'),
                  tooltip: '同步 Minutes 文本',
                  icon: syncing
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                      : const Icon(
                          Icons.sync_rounded,
                          size: 18,
                          color: AppColors.accent,
                        ),
                  onPressed: syncing ? null : onSync,
                ),
              IconButton(
                tooltip: '修改 Minutes 关联',
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: AppColors.accent,
                ),
                onPressed: onEdit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalNoteCard extends StatelessWidget {
  const _LocalNoteCard({
    required this.note,
    required this.canEdit,
    required this.onEdit,
  });

  final String note;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      borderRadius: 20,
      padding: EdgeInsets.zero,
      child: InkWell(
        key: const ValueKey('recording-note'),
        borderRadius: BorderRadius.circular(20),
        onTap: canEdit ? onEdit : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(
                Icons.notes_rounded,
                size: 20,
                color: AppColors.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '本机备注',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !canEdit
                          ? '录音保存后可填写备注'
                          : note.isEmpty
                          ? '点击填写/编辑录音备注'
                          : note,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: note.isEmpty
                            ? AppColors.textMuted
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: note.isEmpty ? '添加备注' : '修改备注',
                icon: Icon(
                  note.isEmpty ? Icons.add_rounded : Icons.edit_outlined,
                  size: 19,
                  color: canEdit ? AppColors.accent : AppColors.textMuted,
                ),
                onPressed: canEdit ? onEdit : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TranscriptCard extends StatelessWidget {
  const _TranscriptCard({
    required this.hasTranslation,
    required this.showTranslation,
    required this.onSelectTranslation,
    required this.titleLabel,
    required this.processing,
    required this.hasSpeakers,
    required this.onSpeakers,
    required this.canOfferTranslation,
    required this.canProcess,
    required this.onTranslate,
    required this.copyTooltip,
    required this.onCopy,
    required this.child,
  });

  final bool hasTranslation;
  final bool showTranslation;
  final ValueChanged<bool> onSelectTranslation;
  final String titleLabel;
  final bool processing;
  final bool hasSpeakers;
  final VoidCallback onSpeakers;
  final bool canOfferTranslation;
  final bool canProcess;
  final VoidCallback onTranslate;
  final String copyTooltip;
  final VoidCallback? onCopy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 330 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                child: Row(
                  children: [
                    if (hasTranslation)
                      Expanded(
                        child: SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('原文')),
                            ButtonSegment(value: true, label: Text('译文')),
                          ],
                          selected: {showTranslation},
                          showSelectedIcon: false,
                          onSelectionChanged: (value) =>
                              onSelectTranslation(value.first),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          titleLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    if (processing) ...[
                      const SizedBox(width: 8),
                      const Tooltip(
                        message: '正在处理',
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ],
                    if (hasSpeakers) ...[
                      const SizedBox(width: 6),
                      _HeaderActionPill(
                        label: compact ? null : '说话人',
                        icon: Icons.people_outline_rounded,
                        backgroundColor: AppColors.accentSoft,
                        foregroundColor: AppColors.accent,
                        tooltip: '说话人姓名',
                        onPressed: onSpeakers,
                      ),
                    ],
                    if (canOfferTranslation) ...[
                      const SizedBox(width: 6),
                      if (hasTranslation)
                        IconButton(
                          tooltip: '翻译为其他语言',
                          onPressed: canProcess ? onTranslate : null,
                          icon: const Icon(Icons.translate_rounded, size: 20),
                        )
                      else
                        _HeaderActionPill(
                          label: compact ? null : '翻译',
                          icon: Icons.translate_rounded,
                          backgroundColor: AppColors.pillSoft,
                          foregroundColor: AppColors.textPrimary,
                          tooltip: '翻译',
                          onPressed: canProcess ? onTranslate : null,
                        ),
                    ],
                    const SizedBox(width: 6),
                    _HeaderActionPill(
                      label: compact ? null : '复制',
                      icon: Icons.copy_outlined,
                      backgroundColor: AppColors.pillSoft,
                      foregroundColor: onCopy == null
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                      tooltip: copyTooltip,
                      onPressed: onCopy,
                    ),
                  ],
                ),
              );
            },
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _HeaderActionPill extends StatelessWidget {
  const _HeaderActionPill({
    this.label,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.tooltip,
    required this.onPressed,
  });

  final String? label;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: label == null ? 9 : 11,
              vertical: 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: foregroundColor),
                if (label != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    label!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: foregroundColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReaderHeaderContent extends StatelessWidget {
  const _ReaderHeaderContent({
    required this.recording,
    required this.source,
    required this.translated,
    required this.canProcess,
    required this.controller,
    required this.minutesLink,
    required this.selectedRecordingLanguage,
    required this.onLanguageChanged,
    required this.onShare,
    required this.onOpenMinutes,
    this.onSyncMinutes,
    this.syncingMinutes = false,
    required this.onTranscribe,
  });

  final RecordingViewData recording;
  final String source;
  final String translated;
  final bool canProcess;
  final RecorderController controller;
  final Uri? minutesLink;
  final String? selectedRecordingLanguage;
  final ValueChanged<String> onLanguageChanged;
  final VoidCallback onShare;
  final VoidCallback? onOpenMinutes;
  final VoidCallback? onSyncMinutes;
  final bool syncingMinutes;
  final void Function({String? sourceLanguage, bool prepareLanguages})
  onTranscribe;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recording.processing) _ProcessingStatus(progress: recording.progress),
        if (recording.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              recording.error!,
              style: const TextStyle(color: AppColors.stopCrimson, height: 1.4),
            ),
          ),
        if (source.isEmpty && translated.isEmpty)
          _EmptyRecording(
            key: const ValueKey('empty-recording'),
            recording: recording,
            canTranscribe:
                canProcess &&
                (controller.speechProvider == SttProvider.apple ||
                    controller.sttConfigured),
            configured: controller.sttConfigured,
            backendTranscription:
                !controller.autoTranscribe ||
                (!controller.sttConfigured &&
                    controller.speechProvider != SttProvider.apple),
            onUpload: onShare,
            onOpenMinutes: onOpenMinutes,
            onSyncMinutes: onSyncMinutes,
            syncingMinutes: syncingMinutes,
            onTranscribe: () => onTranscribe(),
            appleForm: controller.speechProvider == SttProvider.apple
                ? _AppleTranscriptionForm(
                    reference: recording.reference,
                    initialLanguage:
                        selectedRecordingLanguage ?? recording.sourceLanguage,
                    enabled: canProcess,
                    onLanguageChanged: onLanguageChanged,
                    onSubmit: (language, prepare) async => onTranscribe(
                      sourceLanguage: language,
                      prepareLanguages: prepare,
                    ),
                  )
                : null,
          ),
        if (recording.path == null && !recording.live && !recording.audioLocked)
          _DeviceDownload(recording: recording),
      ],
    );
  }
}

/// Paragraphs are created lazily, with independent source/translation positions.
class RecordingTextReader extends StatefulWidget {
  const RecordingTextReader({
    super.key,
    required this.text,
    required this.live,
    this.visible = true,
    this.header,
  });
  final String text;
  final bool live;
  final bool visible;
  final Widget? header;

  @override
  State<RecordingTextReader> createState() => _RecordingTextReaderState();
}

class _TranscriptUtterance {
  const _TranscriptUtterance({
    required this.raw,
    this.speaker,
    this.timestamp,
    this.body,
  });

  final String raw;
  final String? speaker;
  final String? timestamp;
  final String? body;

  bool get isDiarized => speaker != null && body != null;
}

class _RecordingTextReaderState extends State<RecordingTextReader> {
  static final RegExp _speakerLineRe = RegExp(r'^([^：\r\n]{1,20})：(.*)$');
  static final RegExp _timestampPrefixRe = RegExp(
    r'^[\[\(]?(\d{1,2}:\d{2}(?::\d{2})?)[\]\)]?\s+(.*)$',
  );

  final _scroll = ScrollController();
  bool _following = true;
  late List<_TranscriptUtterance> _paragraphs;

  @override
  void initState() {
    super.initState();
    _paragraphs = _split(widget.text);
    _follow();
  }

  static List<_TranscriptUtterance> _split(String text) {
    final paragraphs = <_TranscriptUtterance>[];
    for (final line in text.split(RegExp(r'\n+'))) {
      if (line.trim().isEmpty) continue;
      final speakerMatch = _speakerLineRe.firstMatch(line);
      if (speakerMatch != null) {
        final speaker = speakerMatch.group(1)!.trim();
        var body = speakerMatch.group(2)!.trim();
        String? ts;
        final tsMatch = _timestampPrefixRe.firstMatch(body);
        if (tsMatch != null) {
          ts = tsMatch.group(1);
          body = tsMatch.group(2)!.trim();
        }
        paragraphs.add(
          _TranscriptUtterance(
            raw: line,
            speaker: speaker,
            timestamp: ts,
            body: body,
          ),
        );
        continue;
      }

      // Some services emit an entire recording as one line. Bound paragraph
      // size too, so a long unpunctuated transcript still lays out lazily.
      var runes = line.runes.toList();
      while (runes.length > 1200) {
        var end = 1200;
        for (var index = 1199; index > 800; index--) {
          if (' 。！？.!?'.runes.contains(runes[index])) {
            end = index + 1;
            break;
          }
        }
        paragraphs.add(
          _TranscriptUtterance(raw: String.fromCharCodes(runes.take(end))),
        );
        runes = runes.sublist(end);
      }
      if (runes.isNotEmpty) {
        paragraphs.add(_TranscriptUtterance(raw: String.fromCharCodes(runes)));
      }
    }
    return paragraphs;
  }

  @override
  void didUpdateWidget(RecordingTextReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _paragraphs = _split(widget.text);
      _follow();
    } else if (!oldWidget.visible && widget.visible) {
      _follow();
    }
  }

  void _follow([int remaining = 6]) {
    if (!widget.live || !widget.visible || !_following) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !_following || !widget.visible) {
        return;
      }
      final target = _scroll.position.maxScrollExtent;
      if ((_scroll.offset - target).abs() < 1) return;
      _scroll.jumpTo(target);
      // Lazy variable-height paragraphs can refine their extent after a jump.
      if (remaining > 0) _follow(remaining - 1);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 && widget.live && _scroll.hasClients) {
              final following =
                  notification.direction == ScrollDirection.forward
                  ? false
                  : _scroll.position.extentAfter < 96;
              if (_following != following) {
                setState(() => _following = following);
              }
            }
            return false;
          },
          child: Scrollbar(
            controller: _scroll,
            child: SelectionArea(
              child: ListView.builder(
                key: ValueKey('recording-text-scroll-${widget.key}'),
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  16,
                  14,
                  16,
                  widget.live ? 80 : 20,
                ),
                itemCount: _paragraphs.length + (widget.header == null ? 0 : 1),
                itemBuilder: (context, index) => Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom:
                              (widget.header != null && index == 0) ||
                                  index ==
                                      _paragraphs.length +
                                          (widget.header == null ? 0 : 1) -
                                          1
                              ? 0
                              : 12,
                        ),
                        child: widget.header != null && index == 0
                            ? widget.header!
                            : _UtteranceRow(
                                item:
                                    _paragraphs[index -
                                        (widget.header == null ? 0 : 1)],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.live && !_following)
          Positioned(
            right: 20,
            bottom: 16,
            child: FilledButton.icon(
              key: const ValueKey('follow-latest'),
              onPressed: () {
                setState(() => _following = true);
                _follow();
              },
              icon: const Icon(Icons.arrow_downward_rounded),
              label: const Text('最新内容'),
            ),
          ),
      ],
    );
  }
}

class _UtteranceRow extends StatelessWidget {
  const _UtteranceRow({required this.item});

  static final RegExp _unassignedSpeakerRe = RegExp(r'^说话人\s+(.+)$');

  final _TranscriptUtterance item;

  @override
  Widget build(BuildContext context) {
    if (!item.isDiarized) {
      return Text(
        item.raw,
        style: const TextStyle(
          fontSize: 15,
          height: 1.6,
          color: AppColors.textPrimary,
        ),
      );
    }

    final speaker = item.speaker!;
    final unassignedMatch = _unassignedSpeakerRe.firstMatch(speaker);
    final isUnassigned = unassignedMatch != null;
    final avatarBg = isUnassigned
        ? AppColors.speakerUnassignedBg
        : AppColors.accentSoft;
    final avatarFg = isUnassigned
        ? AppColors.speakerUnassignedFg
        : AppColors.accent;
    final avatarLabel = isUnassigned
        ? unassignedMatch.group(1)!.trim()
        : speaker.substring(0, 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: avatarBg,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      avatarLabel.length > 2
                          ? avatarLabel.substring(0, 2)
                          : avatarLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: avatarFg,
                      ),
                    ),
                  ),
                  if (isUnassigned)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.border,
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          Icons.edit_rounded,
                          size: 6,
                          color: avatarFg,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                speaker,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (item.timestamp != null) ...[
              const SizedBox(width: 8),
              Text(
                item.timestamp!,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 32, top: 2),
          child: Text(
            item.body!,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _LiveControls extends StatelessWidget {
  const _LiveControls({required this.recording});
  final RecordingViewData recording;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final busy = c.phase == AppPhase.busy;
    final saving = !c.recording && recording.audioLocked;
    final canStop = recording.live && c.recording && !busy;
    final canTogglePause =
        !saving &&
        (c.recording ? !busy : !c.blocksRecordingControl && c.connected);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (recording.error != null)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: '查看处理错误',
                  color: Colors.white,
                  icon: const Icon(Icons.error_outline_rounded),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('处理未完成'),
                      scrollable: true,
                      content: Text(recording.error!),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('stop-recording'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.stopCrimson,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.stopCrimson.withValues(
                        alpha: 0.45,
                      ),
                      disabledForegroundColor: Colors.white.withValues(
                        alpha: 0.7,
                      ),
                      minimumSize: const Size(0, 58),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      elevation: 2,
                    ),
                    onPressed: canStop ? c.pauseRecord : null,
                    icon: const Icon(Icons.stop_rounded, size: 22),
                    label: const Text(
                      '停止',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ElevatedButton.icon(
                    key: const ValueKey('pause-recording'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.96),
                      foregroundColor: AppColors.textPrimary,
                      disabledBackgroundColor: Colors.white.withValues(
                        alpha: 0.55,
                      ),
                      disabledForegroundColor: AppColors.textMuted,
                      minimumSize: const Size(0, 58),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      elevation: 2,
                    ),
                    onPressed: canTogglePause
                        ? (c.recording ? c.pauseRecord : c.startRecord)
                        : null,
                    icon: Icon(
                      c.recording
                          ? Icons.pause_rounded
                          : saving
                          ? Icons.hourglass_top_rounded
                          : Icons.play_arrow_rounded,
                      size: 22,
                      color: AppColors.accent,
                    ),
                    label: Text(
                      c.recording
                          ? '暂停'
                          : saving
                          ? '保存中…'
                          : '继续',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRecording extends StatelessWidget {
  const _EmptyRecording({
    super.key,
    required this.recording,
    required this.canTranscribe,
    required this.configured,
    required this.onTranscribe,
    this.appleForm,
    this.backendTranscription = false,
    this.onUpload,
    this.onOpenMinutes,
    this.onSyncMinutes,
    this.syncingMinutes = false,
  });
  final RecordingViewData recording;
  final bool canTranscribe;
  final bool configured;
  final VoidCallback onTranscribe;
  final Widget? appleForm;
  final bool backendTranscription;
  final VoidCallback? onUpload;
  final VoidCallback? onOpenMinutes;
  final VoidCallback? onSyncMinutes;
  final bool syncingMinutes;
  @override
  Widget build(BuildContext context) {
    final local = recording.path != null;
    final message = recording.processing
        ? '正在生成转写文本'
        : recording.live
        ? (!recording.transcriptionEnabled
              ? '自动转写已关闭'
              : !recording.speechReady
              ? '录音结束后将自动上传至 Minutes 进行转写'
              : recording.provider == SttProvider.moss
              ? '录音结束后生成文字'
              : '开始说话后，文字会显示在这里')
        : !local
        ? '下载录音后即可播放或上传至 Minutes'
        : backendTranscription
        ? (onOpenMinutes != null
              ? '已关联 Minutes，在网页查看后端转写结果'
              : '上传至 Minutes，由后端生成纪要和逐字稿')
        : !configured && appleForm == null
        ? '在设置中准备语音服务后即可转写'
        : '这段录音还没有转写文本';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (local &&
              !recording.live &&
              backendTranscription &&
              !recording.processing) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: recording.audioLocked
                  ? null
                  : onOpenMinutes ?? onUpload,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(
                onOpenMinutes != null ? '打开 Minutes 网页' : '上传录音至 Minutes',
              ),
            ),
            if (onOpenMinutes != null && onSyncMinutes != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('sync-minutes-text'),
                onPressed: recording.audioLocked || syncingMinutes
                    ? null
                    : onSyncMinutes,
                icon: syncingMinutes
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded, size: 18),
                label: Text(
                  syncingMinutes ? '正在同步 Minutes…' : '同步 Minutes 文本',
                ),
              ),
            ],
          ] else if (local && !recording.live && appleForm != null) ...[
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: appleForm!,
            ),
          ] else if (local && !recording.live && !recording.processing) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: canTranscribe ? onTranscribe : null,
              icon: const Icon(Icons.subtitles_outlined),
              label: const Text('转写录音'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A manual recording choice is independent of the next-live-recording settings.
class _AppleTranscriptionForm extends StatefulWidget {
  const _AppleTranscriptionForm({
    required this.reference,
    required this.initialLanguage,
    required this.enabled,
    required this.onLanguageChanged,
    required this.onSubmit,
    this.retranscribing = false,
  });

  final RecordingReference reference;
  final String? initialLanguage;
  final bool enabled;
  final bool retranscribing;
  final ValueChanged<String> onLanguageChanged;
  final Future<void> Function(String language, bool prepareLanguages) onSubmit;

  @override
  State<_AppleTranscriptionForm> createState() =>
      _AppleTranscriptionFormState();
}

class _AppleTranscriptionFormState extends State<_AppleTranscriptionForm> {
  String? _language;
  SpeechResourceStatus? _status;
  bool _checking = false;
  bool _submitting = false;
  String? _error;
  int _requestRevision = 0;

  static String _normalized(String value) =>
      value.replaceAll('_', '-').toLowerCase();

  String? _supportedLanguage(String? code) {
    if (code == null) return null;
    final languages = context
        .read<RecorderController>()
        .appleCapabilities
        .speechLanguages;
    return languages
        .where((language) => _normalized(language.code) == _normalized(code))
        .firstOrNull
        ?.code;
  }

  @override
  void initState() {
    super.initState();
    _initializeLanguage();
  }

  @override
  void didUpdateWidget(_AppleTranscriptionForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_language == null) _initializeLanguage();
  }

  void _initializeLanguage() {
    final known = _supportedLanguage(widget.initialLanguage);
    if (known == null) return;
    _language = known;
    _checkLanguage();
  }

  Future<void> _checkLanguage() async {
    final language = _language;
    if (language == null) return;
    final revision = ++_requestRevision;
    setState(() {
      _checking = true;
      _status = null;
      _error = null;
    });
    try {
      final status = await context
          .read<RecorderController>()
          .recordingSpeechStatus(language);
      if (!mounted || revision != _requestRevision || language != _language) {
        return;
      }
      setState(() {
        _checking = false;
        _status = status;
      });
    } catch (_) {
      if (!mounted || revision != _requestRevision || language != _language) {
        return;
      }
      setState(() {
        _checking = false;
        _error = '无法检查语言，请重试';
      });
    }
  }

  void _selectLanguage(String language) {
    setState(() => _language = language);
    widget.onLanguageChanged(language);
    _checkLanguage();
  }

  Future<void> _submit() async {
    final language = _language;
    if (language == null ||
        _checking ||
        _submitting ||
        _status == null ||
        _status == SpeechResourceStatus.unsupported) {
      return;
    }
    final c = context.read<RecorderController>();
    if (!widget.enabled ||
        c.fileProcessingBusy ||
        c.recordingView(widget.reference).audioLocked ||
        c.speechProvider != SttProvider.apple) {
      return;
    }
    widget.onLanguageChanged(language);
    setState(() => _submitting = true);
    try {
      await widget.onSubmit(
        language,
        _status == SpeechResourceStatus.needsDownload,
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        if (!widget.retranscribing) await _checkLanguage();
      }
    }
  }

  @override
  void dispose() {
    _requestRevision++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final languages = c.appleCapabilities.speechLanguages;
    final selected = _supportedLanguage(_language);
    final enabled =
        widget.enabled &&
        !c.fileProcessingBusy &&
        !c.recordingView(widget.reference).audioLocked &&
        c.speechProvider == SttProvider.apple;
    final canSubmit =
        enabled &&
        selected != null &&
        !_checking &&
        !_submitting &&
        (_status == SpeechResourceStatus.ready ||
            _status == SpeechResourceStatus.needsDownload);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: ValueKey(
            'recording-language-${widget.retranscribing ? 'retranscribe' : 'transcribe'}',
          ),
          child: DropdownButtonFormField<String>(
            key: ValueKey(selected),
            initialValue: selected,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '录音语言'),
            hint: const Text('选择录音语言'),
            items: [
              for (final language in languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: enabled && !_submitting && languages.isNotEmpty
                ? (language) {
                    if (language != null) _selectLanguage(language);
                  }
                : null,
          ),
        ),
        if (_checking) ...[
          const SizedBox(height: 12),
          const Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '正在检查语言…',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ] else if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: AppColors.stopCrimson)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled ? _checkLanguage : null,
              child: const Text('重试'),
            ),
          ),
        ] else if (_status == SpeechResourceStatus.unsupported) ...[
          const SizedBox(height: 12),
          const Text(
            '不支持此录音语言，请选择其他语言',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ] else if (languages.isEmpty) ...[
          const SizedBox(height: 12),
          Text(
            c.appleCapabilitiesLoading
                ? '正在获取支持的语言…'
                : c.appleSetupError ?? '当前无法使用 Apple 设备端转写',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          if (!c.appleCapabilitiesLoading)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: enabled ? c.refreshAppleCapabilities : null,
                child: const Text('重新检查'),
              ),
            ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          key: ValueKey(
            'apple-${widget.retranscribing ? 'retranscribe' : 'transcribe'}',
          ),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: canSubmit ? _submit : null,
          icon: Icon(
            _status == SpeechResourceStatus.needsDownload
                ? Icons.download_rounded
                : Icons.subtitles_outlined,
          ),
          label: Text(
            _submitting
                ? '处理中…'
                : _status == SpeechResourceStatus.needsDownload
                ? '下载语言并转写'
                : widget.retranscribing
                ? '重新转写'
                : '转写录音',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _DeviceDownload extends StatelessWidget {
  const _DeviceDownload({required this.recording});
  final RecordingViewData recording;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final id = recording.reference.fileId;
    if (id == null) return const SizedBox.shrink();
    final file = c.files.where((file) => file.fileId == id).firstOrNull;
    final downloading = c.activeBleDownloadFileId == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        children: [
          FilledButton.icon(
            onPressed: c.connected
                ? (file != null && c.canDownloadOverBle && !downloading
                      ? () => c.downloadFileOverBle(file)
                      : null)
                : () => showScanDevicesSheet(context),
            icon: Icon(
              c.connected ? Icons.download_rounded : Icons.radar_rounded,
            ),
            label: Text(
              !c.connected
                  ? '连接设备'
                  : downloading
                  ? '下载中…'
                  : '下载录音',
            ),
          ),
          if (downloading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 3),
          ],
        ],
      ),
    );
  }
}

class _ProcessingStatus extends StatelessWidget {
  const _ProcessingStatus({this.progress});
  final SttFileProgress? progress;
  @override
  Widget build(BuildContext context) {
    final stage = progress?.stage;
    final label = switch (stage) {
      SttFileStage.preparing => '正在准备音频…',
      SttFileStage.uploading => '正在上传…',
      SttFileStage.queued => '等待处理…',
      SttFileStage.fetching => '正在获取结果…',
      _ => '正在处理…',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: progress?.fraction, minHeight: 3),
        ],
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.initialName,
    required this.maxLength,
    required this.validate,
    this.inputKey,
  });
  final String title;
  final String label;
  final String initialName;
  final int maxLength;
  final String Function(String) validate;
  final Key? inputKey;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _input = TextEditingController(text: widget.initialName);
  String? _error;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      Navigator.pop(context, widget.validate(_input.text));
    } on ArgumentError catch (error) {
      setState(() => _error = error.message?.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: widget.inputKey,
      controller: _input,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: _error,
        counterText: '',
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('保存')),
    ],
  );
}

class _TranslationDialog extends StatefulWidget {
  const _TranslationDialog({
    required this.languages,
    required this.source,
    required this.target,
    this.preparedSource,
    this.preparedTarget,
  });
  final List<SpeechLanguage> languages;
  final String source;
  final String target;
  final String? preparedSource;
  final String? preparedTarget;
  @override
  State<_TranslationDialog> createState() => _TranslationDialogState();
}

class _TranslationDialogState extends State<_TranslationDialog> {
  String? _source;
  String? _target;
  @override
  void initState() {
    super.initState();
    _source = _supported(widget.source);
    _target = _supported(widget.target);
  }

  String? _supported(String? code) {
    if (code == null) return null;
    final normalized = code.toLowerCase();
    final exact = widget.languages
        .where((language) => language.code.toLowerCase() == normalized)
        .firstOrNull;
    if (exact != null) return exact.code;
    // A bare language may suggest a region; explicit scripts/regions must not
    // silently switch to a different dialect or writing system.
    if (normalized.contains('-')) return null;
    final candidates = widget.languages
        .where(
          (language) =>
              language.code.toLowerCase().split('-').first == normalized,
        )
        .toList();
    return candidates.length == 1 ? candidates.single.code : null;
  }

  bool get _needsPreparation =>
      _source != _supported(widget.preparedSource) ||
      _target != _supported(widget.preparedTarget);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('翻译录音文本'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _source,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '原文语言'),
            items: [
              for (final language in widget.languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _source = value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _target,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '目标语言'),
            items: [
              for (final language in widget.languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _target = value),
          ),
          const SizedBox(height: 12),
          Text(
            _needsPreparation ? '下载所选语言后，在设备端翻译。' : '使用已下载的语言在设备端翻译。',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _source != null && _target != null && _source != _target
            ? () => Navigator.pop(context, (
                _source!,
                _target!,
                _needsPreparation,
              ))
            : null,
        child: Text(_needsPreparation ? '下载并翻译' : '翻译'),
      ),
    ],
  );
}
