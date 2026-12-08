import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../widgets/main_bottom_navigation.dart';
import 'api_service.dart';
import 'notification_service.dart';

/// Top-level background entry point required by Firebase Messaging when the app is closed or backgrounded.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  static const String _channelId = 'attend_events_high';
  static const String _channelName = 'Event & Attendance Alerts';
  static const String _channelDescription =
      'Lock-screen alerts when events are created or updated.';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      await _localNotifications.initialize(
        const InitializationSettings(android: androidInit, iOS: iosInit),
      );

      const androidChannel = AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      );

      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(androidChannel);

      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _refreshBadge());

      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        _uploadTokenToServer(newToken);
      });
    } catch (e) {
      debugPrint('[PUSH INIT ERROR] $e');
    }
  }

  Future<void> syncDeviceToken() async {
    try {
      final messaging = FirebaseMessaging.instance;

      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        announcement: false,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
      );

      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _uploadTokenToServer(token);
      }
    } catch (e) {
      debugPrint('[PUSH TOKEN SYNC ERROR] $e');
    }
  }

  Future<void> clearDeviceToken() async {
    try {
      final authToken = await ApiService.instance.getToken();
      if (authToken != null && authToken.isNotEmpty) {
        await ApiService.instance.dio.delete('/api/v1/device-token');
      }
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('[PUSH TOKEN CLEAR ERROR] $e');
    }
  }

  Future<void> _uploadTokenToServer(String fcmToken) async {
    try {
      final authToken = await ApiService.instance.getToken();
      if (authToken == null || authToken.isEmpty) return;

      await ApiService.instance.dio.post(
        '/api/v1/device-token',
        data: <String, dynamic>{'fcm_token': fcmToken},
      );
    } catch (e) {
      debugPrint('[PUSH TOKEN UPLOAD ERROR] $e');
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    await _localNotifications.show(
      notification.hashCode,
      notification.title ?? 'Attend',
      notification.body ?? '',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.max,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          icon: '@mipmap/launcher_icon',
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );

    await _refreshBadge();
  }

  Future<void> _refreshBadge() async {
    final result = await NotificationService.instance.getNotifications();
    if (result.success) {
      MainBottomNavigation.updateUnreadCount(result.unreadCount);
    }
  }
}