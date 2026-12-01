import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../audio/recording_highlights.dart';
import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import 'widgets.dart';

/// Pure Misty-Purple playback bar for a **local** exported file.
class InlinePlayer extends StatefulWidget {
  const InlinePlayer({super.key, required this.path, this.fileId});

  final String path;
  final int? fileId;

  @override
  State<InlinePlayer> createState() => _InlinePlayerState();
}

class _InlinePlayerState extends State<InlinePlayer> {
  Future<List<int>>? _highlights;

  @override
  void initState() {
    super.initState();
    _loadHighlights();
  }

  @override
  void didUpdateWidget(covariant InlinePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.fileId != widget.fileId) {
      _loadHighlights();
    }
  }

  void _loadHighlights() {
    final fileId = widget.fileId;
    _highlights = fileId == null
        ? null
        : readRecordingHighlights(widget.path, fileId);
  }

  static String _fmt(Duration d) {
    final total = d.inSeconds.abs();
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String _speedLabel(double s) {
    if (s == s.roundToDouble()) return '${s.toInt()}×';
    return '$s×';
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final fileId = widget.fileId;
    final c = context.watch<RecorderController>();
    final loaded = c.playingPath == path;
    final playing = loaded && c.isPlaying;
    final canSeek =
        loaded && (c.duration > Duration.zero || c.position > Duration.zero);
    final progress = loaded ? c.playbackProgress : 0.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_highlights != null)
          FutureBuilder<List<int>>(
            future: _highlights,
            builder: (context, snapshot) {
              final marks = snapshot.data;
              if (snapshot.connectionState != ConnectionState.done ||
                  marks == null ||
                  marks.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text(
                        '重点标记',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final offset in marks) ...[
                        Material(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: canSeek
                                ? () => c.seekTo(Duration(milliseconds: offset))
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                '${_fmt(Duration(milliseconds: offset))}.'
                                '${(offset % 1000 ~/ 10).toString().padLeft(2, '0')}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.accent,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        Center(
          child: Text(
            loaded ? '${_fmt(c.position)} / ${_fmt(c.duration)}' : '00:00',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: NeedleWaveform(
            barCount: 44,
            height: 36,
            progress: progress,
            activeColor: AppColors.accent,
            inactiveColor: AppColors.border,
            playheadColor: AppColors.highlightPurple,
            onSeek: canSeek
                ? (v) {
                    final totalMs = c.duration.inMilliseconds > 0
                        ? c.duration.inMilliseconds
                        : 1;
                    c.seekTo(Duration(milliseconds: (v * totalMs).round()));
                  }
                : null,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            _StepSeekPill(
              label: '-5s',
              tooltip: '后退 5 秒',
              onPressed: canSeek
                  ? () => c.seekBy(const Duration(seconds: -5))
                  : null,
            ),
            Material(
              color: AppColors.obsidian,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => c.playExported(path, fileId: fileId),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: AppColors.floatShadow,
                  ),
                  child: Tooltip(
                    message: playing ? '暂停播放' : '播放录音',
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
            _StepSeekPill(
              label: '+5s',
              tooltip: '前进 5 秒',
              onPressed: canSeek
                  ? () => c.seekBy(const Duration(seconds: 5))
                  : null,
            ),
            PopupMenuButton<double>(
              tooltip: '播放速度',
              initialValue: c.playbackSpeed,
              onSelected: c.setPlaybackSpeed,
              itemBuilder: (_) => [
                for (final speed in RecorderController.playbackSpeeds)
                  PopupMenuItem(value: speed, child: Text(_speedLabel(speed))),
              ],
              child: Container(
                constraints: const BoxConstraints(minWidth: 64, minHeight: 38),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _speedLabel(c.playbackSpeed),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: AppColors.accent,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.expand_more_rounded,
                      size: 16,
                      color: AppColors.accent,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepSeekPill extends StatelessWidget {
  const _StepSeekPill({
    required this.label,
    required this.tooltip,
    this.onPressed,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: enabled ? 0.94 : 0.65),
        shape: StadiumBorder(
          side: BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: enabled ? AppColors.textPrimary : AppColors.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
