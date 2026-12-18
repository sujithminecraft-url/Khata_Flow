import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class UpdateNotificationService {
  static const channelId = 'kathabook_updates';
  static const _channelName = 'KhataFlow updates';
  static const _channelDescription = 'Notifications about KhataFlow updates.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _updateTapped =
      StreamController<String>.broadcast();
  Future<void>? _initialization;

  Stream<String> get updateTapped => _updateTapped.stream;

  Future<void> initialize() {
    if (!Platform.isAndroid) return Future<void>.value();
    return _initialization ??= _initializeAndroid();
  }

  Future<void> _initializeAndroid() async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == 'update') {
          _updateTapped.add(response.payload!);
        }
      },
    );

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      ),
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      _updateTapped.add('update');
    }
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final enabled = await android?.areNotificationsEnabled();
    if (enabled == true) return true;
    final granted = await android?.requestNotificationsPermission();
    return granted ?? await android?.areNotificationsEnabled() ?? false;
  }

  Future<void> showUpdateAvailable({
    required String versionName,
    required int versionCode,
  }) async {
    if (!Platform.isAndroid) return;
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (await android?.areNotificationsEnabled() != true) return;

    await _plugin.show(
      1,
      'KhataFlow update available',
      'Version $versionName (build $versionCode) is ready to install.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: 'update',
    );
  }

  Future<void> dispose() => _updateTapped.close();
}
