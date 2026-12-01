import 'package:flutter/material.dart';

import '../state/recording.dart';
import 'screens/device_screen.dart';
import 'screens/recording_detail_screen.dart';

/// The shell owns navigation so recording shortcuts, device management, and
/// row taps share the nested route stack.
class RecordingNavigation extends InheritedWidget {
  const RecordingNavigation({
    super.key,
    required this.onOpen,
    this.onOpenDevice,
    this.tabIndex = 0,
    required super.child,
  });

  final ValueChanged<RecordingReference> onOpen;
  final VoidCallback? onOpenDevice;
  final int tabIndex;

  static void open(BuildContext context, RecordingReference reference) {
    final navigation = context
        .dependOnInheritedWidgetOfExactType<RecordingNavigation>();
    if (navigation != null) {
      navigation.onOpen(reference);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecordingDetailScreen(reference: reference),
        ),
      );
    }
  }

  static void openDevice(BuildContext context) {
    final navigation = context
        .dependOnInheritedWidgetOfExactType<RecordingNavigation>();
    if (navigation?.onOpenDevice != null) {
      navigation!.onOpenDevice!();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'device'),
          builder: (_) => const DeviceScreen(),
        ),
      );
    }
  }

  @override
  bool updateShouldNotify(RecordingNavigation oldWidget) =>
      onOpen != oldWidget.onOpen ||
      onOpenDevice != oldWidget.onOpenDevice ||
      tabIndex != oldWidget.tabIndex;
}
