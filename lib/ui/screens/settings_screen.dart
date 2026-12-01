import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../minutes/minutes_client.dart';
import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import '../recording_navigation.dart';
import '../widgets/widgets.dart';

/// Processing choices apply to the next recording.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.openUrl});

  final Future<bool> Function(Uri)? openUrl;

  Future<void> _openMinutesHome(BuildContext context) async {
    final uri = MinutesClient.baseUri;
    try {
      final opened =
          await (openUrl?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法打开 Minutes 网页，请稍后重试')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法打开 Minutes 网页，请稍后重试')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();

    return GradientScaffold(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 108),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '设置',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: Colors.white.withValues(alpha: 0.94),
                  shape: const StadiumBorder(
                    side: BorderSide(color: AppColors.border),
                  ),
                  child: InkWell(
                    key: const ValueKey('open-device-management'),
                    customBorder: const StadiumBorder(),
                    onTap: () => RecordingNavigation.openDevice(context),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.devices_rounded,
                            size: 16,
                            color: AppColors.accent,
                          ),
                          SizedBox(width: 6),
                          Text(
                            '设备管理',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const SectionLabel('传输'),
            SurfaceCard(
              key: const ValueKey('settings-transfer-group'),
              borderRadius: 22,
              padding: const EdgeInsets.all(16),
              child: _SettingsSwitch(
                title: '自动传输',
                subtitle: c.bleTransferProgress?.isAuto == true
                    ? '正在自动传输 ${c.bleTransferProgress!.completedCount}/${c.bleTransferProgress!.totalCount}'
                        '${c.bleTransferProgress!.percent != null ? ' · ${c.bleTransferProgress!.percent}%' : ''}'
                    : c.autoTransferActive
                    ? '正在检查设备端未导出录音…'
                    : '自动下载设备上的历史录音',
                value: c.autoRealtime,
                onChanged: c.setAutoRealtime,
              ),
            ),
            const SizedBox(height: 18),
            const SectionLabel('语音与翻译'),
            SurfaceCard(
              key: const ValueKey('settings-stt-group'),
              borderRadius: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SettingsSwitch(
                    key: const ValueKey('auto-transcribe-switch'),
                    title: '自动转写',
                    subtitle: c.autoTranscribe
                        ? '已开启 · 录音下载完成后自动上传至 Minutes 转写'
                        : '开启后，录音下载完成将自动上传至 Minutes 进行转写',
                    value: c.autoTranscribe,
                    onChanged: c.setAutoTranscribe,
                  ),
                  if (c.minutesAutoUploadStatus != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      c.minutesAutoUploadStatus!,
                      style: const TextStyle(
                        color: AppColors.accent,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                  if (c.minutesAutoUploadError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      c.minutesAutoUploadError!,
                      style: const TextStyle(
                        color: AppColors.coral,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionLabel('Minutes 云端服务'),
            SurfaceCard(
              key: const ValueKey('settings-minutes-group'),
              borderRadius: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: AppColors.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.cloud_outlined,
                          size: 20,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Minutes 云端服务',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'minutes.deepshape.cn · 个人云端录音库',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      key: const ValueKey('open-minutes-browser'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.obsidian,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                      onPressed: () => _openMinutesHome(context),
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: const Text(
                        '在浏览器打开 Minutes ↗',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        Switch.adaptive(
          value: value,
          activeTrackColor: AppColors.accent.withValues(alpha: 0.45),
          activeThumbColor: AppColors.accent,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
