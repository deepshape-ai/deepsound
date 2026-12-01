import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import '../recording_navigation.dart';
import '../widgets/scan_sheet.dart';
import '../widgets/widgets.dart';
import 'files_screen.dart';

/// Home workspace: top brand bar + device management pill, Misty-Plum hero
/// device banner, and the dual-segmented local/device recording library.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loadedFiles = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedFiles) return;
    _loadedFiles = true;
    final c = context.read<RecorderController>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      c.refreshFilesOnTabEnter();
    });
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TopBrandHeader(
            onOpenDevice: () => RecordingNavigation.openDevice(context),
          ),
          _HeroDeviceBanner(
            onOpenDevice: () => RecordingNavigation.openDevice(context),
            onScan: () => showScanDevicesSheet(context),
          ),
          const Expanded(
            child: FilesBody(
              key: ValueKey('files'),
              padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBrandHeader extends StatelessWidget {
  const _TopBrandHeader({required this.onOpenDevice});

  final VoidCallback onOpenDevice;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Row(
          children: [
            const DeepsoundBrandIcon(size: 36),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'deepsound',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: Colors.white.withValues(alpha: 0.94),
              shape: StadiumBorder(
                side: const BorderSide(color: AppColors.border),
              ),
              child: InkWell(
                key: const ValueKey('open-device-management'),
                customBorder: const StadiumBorder(),
                onTap: onOpenDevice,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
      ),
    );
  }
}

class _HeroDeviceBanner extends StatelessWidget {
  const _HeroDeviceBanner({
    required this.onOpenDevice,
    required this.onScan,
  });

  final VoidCallback onOpenDevice;
  final VoidCallback onScan;

  static String _connectedSubtitle(RecorderController c) {
    final transfer = c.bleTransferProgress;
    if (transfer != null) {
      final prefix = transfer.isAuto
          ? '自动传输 ${transfer.completedCount}/${transfer.totalCount}'
          : '正在下载';
      final stage = transfer.stage == BleTransferStage.converting
          ? ' · 保存中'
          : (transfer.percent != null ? ' · ${transfer.percent}%' : '');
      return '$prefix$stage · ${transfer.title}';
    }
    final info = c.info;
    final mic = info?.battery;
    final box = info?.boxBattery;
    if (mic != null && box != null) {
      return '麦克风 $mic% · 充电盒 $box% · 点击管理设备';
    }
    if (mic != null) {
      return '麦克风 $mic% · 点击管理设备';
    }
    final status = c.statusMessage;
    if (status != null &&
        status.isNotEmpty &&
        !status.startsWith('正在播放') &&
        !status.startsWith('正在准备播放')) {
      return '$status · 点击管理设备';
    }
    return '点击管理设备';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final online = c.connected;
    final name = c.displayDeviceName;
    final title = online
        ? '$name 已连接'
        : (c.displayDevice != null ? name : '未连接设备');
    final subtitle = online ? _connectedSubtitle(c) : '点击扫描或管理设备';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          key: const ValueKey('hero-device-banner'),
          onTap: onOpenDevice,
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              gradient: AppColors.bannerGradient,
              borderRadius: BorderRadius.circular(22),
              boxShadow: AppColors.floatShadow,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: online
                        ? Padding(
                            padding: const EdgeInsets.all(6),
                            child: Image.asset(
                              'assets/product/d3200_device_white.webp',
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.mic_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          )
                        : const Icon(
                            Icons.link_off_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.84),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (!online)
                    Tooltip(
                      message: '扫描',
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.16),
                        shape: CircleBorder(
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.32),
                          ),
                        ),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onScan,
                          child: const SizedBox(
                            width: 36,
                            height: 36,
                            child: Icon(
                              Icons.radar_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                      ),
                      child: const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
