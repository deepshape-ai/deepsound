import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Keeps the Android process eligible to finish an active recorder sync after
/// the UI moves to the background. Apple platforms use Core Bluetooth's
/// background mode and state restoration instead.
class BackgroundSyncService {
  static const _channel = MethodChannel(
    'com.anker.anker_recorder/background_sync',
  );

  static bool _running = false;
  static bool _notificationPermissionRequested = false;

  static Future<void> _ensureNotificationPermission() async {
    if (!Platform.isAndroid || _notificationPermissionRequested) return;
    _notificationPermissionRequested = true;
    try {
      final status = await Permission.notification.status;
      if (!status.isGranted && !status.isPermanentlyDenied) {
        await Permission.notification.request();
      }
    } catch (_) {
      // Never block foreground keep-alive if notification permission fails.
    }
  }

  static Future<void> start({String? title, String? text}) async {
    if (!Platform.isAndroid) return;
    await _ensureNotificationPermission();
    try {
      await _channel.invokeMethod<void>('start', <String, String>{
        if (title != null && title.isNotEmpty) 'title': title,
        if (text != null && text.isNotEmpty) 'text': text,
      });
      _running = true;
    } on PlatformException catch (error) {
      debugPrint('[BackgroundSync] Could not start: $error');
    } on MissingPluginException catch (error) {
      debugPrint('[BackgroundSync] Native bridge unavailable: $error');
    }
  }

  static Future<void> update({
    required String title,
    required String text,
  }) async {
    if (!Platform.isAndroid) return;
    if (!_running) {
      await start(title: title, text: text);
      return;
    }
    try {
      await _channel.invokeMethod<void>('update', <String, String>{
        'title': title,
        'text': text,
      });
    } on PlatformException catch (error) {
      debugPrint('[BackgroundSync] Could not update: $error');
    } on MissingPluginException catch (error) {
      debugPrint('[BackgroundSync] Native bridge unavailable: $error');
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException catch (error) {
      debugPrint('[BackgroundSync] Could not stop: $error');
    } on MissingPluginException catch (error) {
      debugPrint('[BackgroundSync] Native bridge unavailable: $error');
    } finally {
      _running = false;
    }
  }
}
