import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../models/notification_item.dart';
import 'api_service.dart';

class NotificationResult {
  final bool success;
  final String message;
  final List<NotificationItem> notifications;
  final int unreadCount;

  const NotificationResult({
    required this.success,
    required this.message,
    required this.notifications,
    required this.unreadCount,
  });
}

class NotificationActionResult {
  final bool success;
  final String message;

  const NotificationActionResult({
    required this.success,
    required this.message,
  });
}

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final ApiService _api = ApiService.instance;

  static final Set<int> _localReadIds = <int>{};
  static final Map<String, DateTime> _registeredAtByAccount =
      <String, DateTime>{};
  static bool _cacheLoaded = false;

  File get _cacheFile =>
      File('${Directory.systemTemp.path}/4ttnd_notification_state.json');

  Future<void> _ensureCacheLoaded() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;

    try {
      final file = _cacheFile;
      if (!await file.exists()) return;

      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final readList = decoded['read_ids'];
        if (readList is List) {
          for (final item in readList) {
            final id = _intValue(item);
            if (id != 0) _localReadIds.add(id);
          }
        }

        final accountsMap = decoded['registered_at'];
        if (accountsMap is Map) {
          accountsMap.forEach((key, value) {
            final parsed = _parseDateTime(value);
            if (key != null && parsed != null) {
              _registeredAtByAccount[key.toString()] = parsed.toUtc();
            }
          });
        }
      }
    } catch (e) {
      debugPrint('NOTIFICATION CACHE LOAD ERROR: $e');
    }
  }

  Future<void> _saveCache() async {
    try {
      final serializedAccounts = <String, String>{};
      _registeredAtByAccount.forEach((key, value) {
        serializedAccounts[key] = value.toUtc().toIso8601String();
      });

      await _cacheFile.writeAsString(
        jsonEncode({
          'read_ids': _localReadIds.toList(),
          'registered_at': serializedAccounts,
        }),
      );
    } catch (e) {
      debugPrint('NOTIFICATION CACHE SAVE ERROR: $e');
    }
  }

  /// Resolves the current account's registration timestamp (`created_at`) so
  /// events created before the student registered do not generate notifications.
  Future<DateTime> _resolveAccountRegisteredAt() async {
    await _ensureCacheLoaded();

    String accountKey = 'default';
    DateTime? apiCreatedAt;

    const profileEndpoints = [
      '/api/v1/user',
      '/api/v1/me',
      '/api/v1/profile',
      '/api/v1/student/profile',
    ];

    for (final endpoint in profileEndpoints) {
      try {
        final response = await _api.dio.get(endpoint);
        final raw = response.data;
        if (raw is! Map) continue;

        final body = Map<String, dynamic>.from(raw);
        final data = body['data'] is Map
            ? Map<String, dynamic>.from(body['data'] as Map)
            : body;
        final student = data['student'] is Map
            ? Map<String, dynamic>.from(data['student'] as Map)
            : null;

        final idCandidate = student?['student_id'] ??
            data['student_id'] ??
            data['id'] ??
            data['email'];
        if (idCandidate != null && idCandidate.toString().trim().isNotEmpty) {
          accountKey = idCandidate.toString().trim();
        }

        apiCreatedAt = _parseDateTime(data['created_at']) ??
            _parseDateTime(student?['created_at']);
        break;
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 || e.response?.statusCode == 405) {
          continue;
        }
        break;
      } catch (_) {
        continue;
      }
    }

    if (apiCreatedAt != null) {
      final utc = apiCreatedAt.toUtc();
      if (_registeredAtByAccount[accountKey] != utc) {
        _registeredAtByAccount[accountKey] = utc;
        await _saveCache();
      }
      return utc;
    }

    final cached = _registeredAtByAccount[accountKey];
    if (cached != null) {
      return cached;
    }

    final baseline = DateTime.now().toUtc();
    _registeredAtByAccount[accountKey] = baseline;
    await _saveCache();
    return baseline;
  }

  Future<NotificationResult> getNotifications() async {
    await _ensureCacheLoaded();

    try {
      final registeredAt = await _resolveAccountRegisteredAt();

      final responses = await Future.wait([
        _fetchServerNotifications(registeredAt),
        _fetchEventNotifications(registeredAt),
      ]);

      final serverResult = responses[0];
      final eventNotifications = responses[1].notifications;

      if (!serverResult.success && eventNotifications.isEmpty) {
        return serverResult;
      }

      final combined = <NotificationItem>[
        ...serverResult.notifications,
        ...eventNotifications,
      ];

      combined.sort((a, b) {
        final first = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final second = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return second.compareTo(first);
      });

      final unreadCount = combined.where((n) => !n.isRead).length;

      return NotificationResult(
        success: true,
        message: serverResult.message,
        notifications: combined,
        unreadCount: unreadCount,
      );
    } catch (e) {
      debugPrint('NOTIFICATION ERROR: $e');
      return const NotificationResult(
        success: false,
        message: 'Unable to load notifications.',
        notifications: [],
        unreadCount: 0,
      );
    }
  }

  Future<NotificationResult> _fetchServerNotifications(
    DateTime registeredAt,
  ) async {
    try {
      final response = await _api.dio.get('/api/v1/notifications');
      final raw = response.data;

      if (raw is! Map) {
        return const NotificationResult(
          success: false,
          message: 'Invalid notification response from server.',
          notifications: [],
          unreadCount: 0,
        );
      }

      final body = Map<String, dynamic>.from(raw);
      if (body['success'] == false) {
        return NotificationResult(
          success: false,
          message:
              body['message']?.toString() ?? 'Unable to load notifications.',
          notifications: const [],
          unreadCount: 0,
        );
      }

      final notifications = <NotificationItem>[];
      final rawData = body['data'];
      if (rawData is List) {
        for (final item in rawData) {
          if (item is Map) {
            final parsed =
                NotificationItem.fromJson(Map<String, dynamic>.from(item));
            final created = parsed.createdAt?.toUtc();
            if (created != null && created.isBefore(registeredAt)) {
              continue;
            }
            notifications.add(parsed);
          }
        }
      }

      final unreadCount = notifications.where((n) => !n.isRead).length;

      return NotificationResult(
        success: true,
        message: body['message']?.toString() ?? 'Notifications loaded.',
        notifications: notifications,
        unreadCount: unreadCount,
      );
    } on DioException catch (e) {
      debugPrint('NOTIFICATION API ERROR: ${_errorMessage(e)}');
      return NotificationResult(
        success: false,
        message: _errorMessage(e),
        notifications: const [],
        unreadCount: 0,
      );
    } catch (e) {
      debugPrint('SERVER NOTIFICATION PARSE ERROR: $e');
      return const NotificationResult(
        success: false,
        message: 'Unable to load notifications.',
        notifications: [],
        unreadCount: 0,
      );
    }
  }

  Future<NotificationResult> _fetchEventNotifications(
    DateTime registeredAt,
  ) async {
    try {
      final response = await _api.dio.get('/api/v1/events');
      final raw = response.data;

      if (raw is! Map) {
        return const NotificationResult(
          success: false,
          message: '',
          notifications: [],
          unreadCount: 0,
        );
      }

      final body = Map<String, dynamic>.from(raw);
      final rawData = body['data'];
      if (rawData is! List) {
        return const NotificationResult(
          success: true,
          message: '',
          notifications: [],
          unreadCount: 0,
        );
      }

      final derived = <NotificationItem>[];

      for (final item in rawData) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);

        final eventId = _intValue(map['event_id'] ?? map['id']);
        if (eventId <= 0) continue;

        final title = (map['title'] ?? map['name'] ?? 'Scheduled Event')
            .toString()
            .trim();
        final venue = (map['location'] ?? map['venue'] ?? '').toString().trim();
        final rawDate = (map['event_date'] ?? map['date'] ?? '').toString();

        DateTime? eventDate;
        if (rawDate.isNotEmpty) {
          eventDate = DateTime.tryParse(rawDate);
        }

        final dateLabel = eventDate != null
            ? DateFormat('MMM d, yyyy').format(eventDate)
            : '';

        final createdAt = _parseDateTime(map['created_at'])?.toUtc();
        final updatedAt = _parseDateTime(map['updated_at'])?.toUtc();

        // Only notify about events created on or after the account was created
        if (createdAt != null && !createdAt.isBefore(registeredAt)) {
          final createdNotifId = -((eventId * 100000) + 1);
          final isRead = _localReadIds.contains(createdNotifId);

          final buffer = StringBuffer('A new event has been scheduled');
          if (dateLabel.isNotEmpty) buffer.write(' on $dateLabel');
          if (venue.isNotEmpty) buffer.write(' at $venue');
          buffer.write('.');

          derived.add(
            NotificationItem.fromJson({
              'id': createdNotifId,
              'notification_id': createdNotifId,
              'event_id': eventId,
              'type': 'event_created',
              'title': 'New Event: $title',
              'message': buffer.toString(),
              'body': buffer.toString(),
              'is_read': isRead,
              'read_at': isRead ? DateTime.now().toUtc().toIso8601String() : null,
              'created_at': createdAt.toIso8601String(),
              'updated_at': createdAt.toIso8601String(),
            }),
          );
        }

        // Only notify about event updates that happened on or after registration
        if (createdAt != null &&
            updatedAt != null &&
            !updatedAt.isBefore(registeredAt) &&
            updatedAt.difference(createdAt).inMinutes >= 1) {
          final versionBucket =
              (updatedAt.millisecondsSinceEpoch ~/ 60000) % 99990;
          final updatedNotifId = -((eventId * 100000) + 2 + versionBucket);
          final isRead = _localReadIds.contains(updatedNotifId);

          final details = <String>[
            if (dateLabel.isNotEmpty) dateLabel,
            if (venue.isNotEmpty) venue,
          ].join(' • ');

          final msg = details.isNotEmpty
              ? 'Details for "$title" have been updated ($details).'
              : 'Details for "$title" have been updated.';

          derived.add(
            NotificationItem.fromJson({
              'id': updatedNotifId,
              'notification_id': updatedNotifId,
              'event_id': eventId,
              'type': 'event_updated',
              'title': 'Event Updated: $title',
              'message': msg,
              'body': msg,
              'is_read': isRead,
              'read_at': isRead ? DateTime.now().toUtc().toIso8601String() : null,
              'created_at': updatedAt.toIso8601String(),
              'updated_at': updatedAt.toIso8601String(),
            }),
          );
        }
      }

      return NotificationResult(
        success: true,
        message: 'Event updates loaded.',
        notifications: derived,
        unreadCount: derived.where((n) => !n.isRead).length,
      );
    } catch (e) {
      debugPrint('EVENT NOTIFICATION SYNC ERROR: $e');
      return const NotificationResult(
        success: false,
        message: '',
        notifications: [],
        unreadCount: 0,
      );
    }
  }

  Future<NotificationActionResult> markAsRead(int notificationId) async {
    await _ensureCacheLoaded();

    if (notificationId < 0) {
      _localReadIds.add(notificationId);
      await _saveCache();
      return const NotificationActionResult(
        success: true,
        message: 'Notification marked as read.',
      );
    }

    try {
      final response = await _api.dio.patch(
        '/api/v1/notifications/$notificationId/read',
      );

      final raw = response.data;
      if (raw is Map) {
        final body = Map<String, dynamic>.from(raw);
        return NotificationActionResult(
          success: body['success'] == true,
          message: body['message']?.toString() ?? 'Notification updated.',
        );
      }

      return const NotificationActionResult(
        success: true,
        message: 'Notification marked as read.',
      );
    } on DioException catch (e) {
      return NotificationActionResult(
        success: false,
        message: _errorMessage(e),
      );
    } catch (e) {
      debugPrint('MARK NOTIFICATION READ ERROR: $e');
      return const NotificationActionResult(
        success: false,
        message: 'Unable to update notification.',
      );
    }
  }

  Future<NotificationActionResult> markAllAsRead() async {
    await _ensureCacheLoaded();

    try {
      final current = await getNotifications();
      for (final item in current.notifications) {
        if (item.id < 0) {
          _localReadIds.add(item.id);
        }
      }
      await _saveCache();
    } catch (_) {}

    try {
      final response = await _api.dio.patch('/api/v1/notifications/read-all');

      final raw = response.data;
      if (raw is Map) {
        final body = Map<String, dynamic>.from(raw);
        return NotificationActionResult(
          success: body['success'] == true,
          message: body['message']?.toString() ?? 'Notifications updated.',
        );
      }

      return const NotificationActionResult(
        success: true,
        message: 'All notifications marked as read.',
      );
    } on DioException catch (e) {
      return NotificationActionResult(
        success: false,
        message: _errorMessage(e),
      );
    } catch (e) {
      debugPrint('MARK ALL NOTIFICATIONS ERROR: $e');
      return const NotificationActionResult(
        success: false,
        message: 'Unable to update notifications.',
      );
    }
  }

  DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    final str = value.toString().trim();
    if (str.isEmpty) return null;
    return DateTime.tryParse(str);
  }

  int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _errorMessage(DioException exception) {
    final response = exception.response;
    if (response == null) {
      return 'Unable to connect to the server.';
    }

    final raw = response.data;
    if (raw is Map) {
      final body = Map<String, dynamic>.from(raw);
      final message = body['message']?.toString();
      if (message != null && message.trim().isNotEmpty) {
        return message;
      }
    }

    if (response.statusCode == 401) {
      return 'Your session has expired. Please log in again.';
    }

    return 'Unable to process the notification request.';
  }
}