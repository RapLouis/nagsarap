import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_endpoints.dart';
import '../widgets/main_app_header.dart';
import '../widgets/main_bottom_navigation.dart';
import 'api_service.dart';
import 'push_notification_service.dart';

class AuthResult {
  final bool success;
  final String message;

  final Map<String, dynamic>? user;
  final Map<String, dynamic>? student;

  final bool offline;

  bool get isOffline => offline;

  const AuthResult({
    required this.success,
    required this.message,
    this.user,
    this.student,
    this.offline = false,
  });
}

class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  final ApiService _api = ApiService.instance;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static const String _cachedUserKey = 'ccis_cached_user';
  static const String _cachedStudentKey = 'ccis_cached_student';
  static const String _cachedSessionKey = 'ccis_offline_session_enabled';

  String get _deleteAccountEndpoint {
    final logoutPath = ApiEndpoints.logout;
    if (logoutPath.endsWith('/auth/logout')) {
      final prefix = logoutPath.substring(
        0,
        logoutPath.length - '/auth/logout'.length,
      );
      return '$prefix/account/delete';
    }
    return '/api/v1/account/delete';
  }

  Future<AuthResult> login({
    required String studentNumber,
    required String password,
  }) async {
    try {
      final response = await _api.dio.post(
        ApiEndpoints.login,
        data: <String, dynamic>{
          'student_number': studentNumber.trim(),
          'password': password,
        },
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      final root = _asMap(response.data);

      if (root == null) {
        return const AuthResult(
          success: false,
          message: 'Invalid response from server.',
        );
      }

      if (root['success'] == false) {
        return AuthResult(
          success: false,
          message: root['message']?.toString() ?? 'Login failed.',
        );
      }

      final payload = _payload(root);

      final token =
          payload['token'] ??
          payload['access_token'] ??
          root['token'] ??
          root['access_token'];

      if (token == null || token.toString().trim().isEmpty) {
        return AuthResult(
          success: false,
          message:
              root['message']?.toString() ??
              'Login failed. No authentication token was returned.',
        );
      }

      await _api.saveToken(token.toString());

      final parsed = _extractUserAndStudent(root);
      final user = parsed.$1;
      final student = parsed.$2;

      await saveOfflineSession(user: user, student: student);
      unawaited(PushNotificationService.instance.syncDeviceToken());

      return AuthResult(
        success: true,
        message: root['message']?.toString() ?? 'Login successful.',
        user: user,
        student: student,
        offline: false,
      );
    } on DioException catch (e) {
      if (e.response == null) {
        final offlineSession = await restoreOfflineSession();
        if (offlineSession.success) {
          return AuthResult(
            success: true,
            message: 'Logged in using cached offline session.',
            user: offlineSession.user,
            student: offlineSession.student,
            offline: true,
          );
        }

        return const AuthResult(
          success: false,
          message:
              'Network unavailable. An initial online login is required before going offline.',
        );
      }

      return AuthResult(success: false, message: _extractErrorMessage(e));
    } catch (_) {
      final offlineSession = await restoreOfflineSession();
      if (offlineSession.success) {
        return AuthResult(
          success: true,
          message: 'Logged in using cached offline session.',
          user: offlineSession.user,
          student: offlineSession.student,
          offline: true,
        );
      }

      return const AuthResult(
        success: false,
        message: 'Unable to log in. Please check your connection.',
      );
    }
  }

  Future<AuthResult> me() async {
    final token = await _api.getToken();

    if (token == null || token.isEmpty) {
      return const AuthResult(
        success: false,
        message: 'No saved login session.',
      );
    }

    try {
      final response = await _api.dio.get(
        ApiEndpoints.me,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 401) {
        await _clearLocalSession();

        return const AuthResult(
          success: false,
          message: 'Your login session has expired.',
        );
      }

      final root = _asMap(response.data);

      if (root == null) {
        return const AuthResult(
          success: false,
          message: 'Invalid response from server.',
        );
      }

      if (root['success'] == false) {
        return AuthResult(
          success: false,
          message: root['message']?.toString() ?? 'Unable to restore session.',
        );
      }

      final parsed = _extractUserAndStudent(root);
      final user = parsed.$1;
      final student = parsed.$2;

      await saveOfflineSession(user: user, student: student);
      unawaited(PushNotificationService.instance.syncDeviceToken());

      return AuthResult(
        success: true,
        message: root['message']?.toString() ?? 'Authenticated.',
        user: user,
        student: student,
        offline: false,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await _clearLocalSession();

        return const AuthResult(
          success: false,
          message: 'Your login session has expired.',
        );
      }

      if (e.response == null) {
        final cached = await restoreOfflineSession();
        if (cached.success) {
          return cached;
        }
      }

      return AuthResult(success: false, message: _extractErrorMessage(e));
    } catch (_) {
      final cached = await restoreOfflineSession();
      if (cached.success) {
        return cached;
      }

      return const AuthResult(
        success: false,
        message: 'Unable to restore your login session.',
      );
    }
  }

  Future<AuthResult> restoreOfflineSession() async {
    try {
      final token = await _api.getToken();

      if (token == null || token.isEmpty) {
        return const AuthResult(
          success: false,
          message: 'No saved login session.',
        );
      }

      final enabled = await _storage.read(key: _cachedSessionKey);

      if (enabled != 'true') {
        return const AuthResult(
          success: false,
          message: 'Offline login has not been initialized on this device.',
        );
      }

      final userJson = await _storage.read(key: _cachedUserKey);
      final studentJson = await _storage.read(key: _cachedStudentKey);

      if ((userJson == null || userJson.isEmpty) &&
          (studentJson == null || studentJson.isEmpty)) {
        return const AuthResult(
          success: false,
          message: 'No cached student session is available.',
        );
      }

      Map<String, dynamic>? user;
      Map<String, dynamic>? student;

      if (userJson != null && userJson.isNotEmpty) {
        final decoded = jsonDecode(userJson);
        if (decoded is Map) {
          user = Map<String, dynamic>.from(decoded);
        }
      }

      if (studentJson != null && studentJson.isNotEmpty) {
        final decoded = jsonDecode(studentJson);
        if (decoded is Map) {
          student = Map<String, dynamic>.from(decoded);
        }
      }

      if (user == null && student == null) {
        return const AuthResult(
          success: false,
          message: 'Saved offline session is invalid.',
        );
      }

      return AuthResult(
        success: true,
        message: 'Offline session restored.',
        user: user,
        student: student,
        offline: true,
      );
    } catch (_) {
      return const AuthResult(
        success: false,
        message: 'Unable to restore the offline session.',
      );
    }
  }

  Future<void> saveOfflineSession({
    required Map<String, dynamic>? user,
    required Map<String, dynamic>? student,
  }) async {
    if (user != null) {
      await _storage.write(key: _cachedUserKey, value: jsonEncode(user));
    }

    if (student != null) {
      await _storage.write(key: _cachedStudentKey, value: jsonEncode(student));
    }

    if (user != null || student != null) {
      await _storage.write(key: _cachedSessionKey, value: 'true');
    }
  }

  Future<void> logout() async {
    try {
      await PushNotificationService.instance.clearDeviceToken();
      await _api.dio.post(
        ApiEndpoints.logout,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
    } catch (_) {
      // Local logout must complete even while offline.
    } finally {
      await _clearLocalSession();
    }
  }

  Future<AuthResult> deleteAccount({required String password}) async {
    try {
      await PushNotificationService.instance.clearDeviceToken();

      final response = await _api.dio.post(
        _deleteAccountEndpoint,
        data: <String, dynamic>{'password': password},
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      final statusCode = response.statusCode ?? 500;
      final root = _asMap(response.data);

      if (statusCode == 401) {
        await _clearLocalSession();
        return AuthResult(
          success: false,
          message:
              _extractMapErrorMessage(root) ??
              'Your login session has expired. Please log in again.',
        );
      }

      if (statusCode >= 200 && statusCode < 300) {
        if (root != null && root['success'] == false) {
          return AuthResult(
            success: false,
            message:
                _extractMapErrorMessage(root) ??
                'Unable to delete your account.',
          );
        }

        await _clearLocalSession();

        return AuthResult(
          success: true,
          message:
              root?['message']?.toString() ??
              'Your account has been permanently deleted.',
        );
      }

      return AuthResult(
        success: false,
        message:
            _extractMapErrorMessage(root) ??
            (statusCode == 422
                ? 'Incorrect password. Please try again.'
                : 'Unable to delete your account.'),
      );
    } on DioException catch (e) {
      if (e.response == null) {
        return const AuthResult(
          success: false,
          message: 'An internet connection is required to delete your account.',
        );
      }

      return AuthResult(success: false, message: _extractErrorMessage(e));
    } catch (_) {
      return const AuthResult(
        success: false,
        message: 'Unable to delete your account. Please try again.',
      );
    }
  }

  Future<void> _clearLocalSession() async {
    await _api.removeToken();
    await _storage.delete(key: _cachedUserKey);
    await _storage.delete(key: _cachedStudentKey);
    await _storage.delete(key: _cachedSessionKey);
    MainAppHeader.clearCache();
    MainBottomNavigation.updateUnreadCount(0);
  }

  Future<bool> hasSavedSession() {
    return _api.hasToken();
  }

  Future<bool> hasOfflineSession() async {
    final token = await _api.getToken();

    if (token == null || token.isEmpty) {
      return false;
    }

    final enabled = await _storage.read(key: _cachedSessionKey);

    return enabled == 'true';
  }

  Map<String, dynamic> _payload(Map<String, dynamic> root) {
    if (root['data'] is Map) {
      return Map<String, dynamic>.from(root['data'] as Map);
    }

    return root;
  }

  (Map<String, dynamic>?, Map<String, dynamic>?) _extractUserAndStudent(
    Map<String, dynamic> root,
  ) {
    final payload = _payload(root);

    Map<String, dynamic>? user;
    Map<String, dynamic>? student;

    if (payload['user'] is Map) {
      user = Map<String, dynamic>.from(payload['user'] as Map);
    }

    if (payload['student'] is Map) {
      student = Map<String, dynamic>.from(payload['student'] as Map);
    }

    if (student == null && user != null && user['student'] is Map) {
      student = Map<String, dynamic>.from(user['student'] as Map);
    }

    if (user == null &&
        (payload.containsKey('id') ||
            payload.containsKey('email') ||
            payload.containsKey('name'))) {
      user = Map<String, dynamic>.from(payload);
    }

    return (user, student);
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    return null;
  }

  String? _extractMapErrorMessage(Map<String, dynamic>? data) {
    if (data == null) return null;

    if (data['errors'] is Map) {
      final errors = Map<String, dynamic>.from(data['errors'] as Map);
      if (errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) {
          final msg = first.first?.toString().trim();
          if (msg != null && msg.isNotEmpty) return msg;
        }
        final msg = first?.toString().trim();
        if (msg != null && msg.isNotEmpty) return msg;
      }
    }

    if (data['message'] != null) {
      final msg = data['message'].toString().trim();
      if (msg.isNotEmpty) return msg;
    }

    if (data['error'] != null) {
      final msg = data['error'].toString().trim();
      if (msg.isNotEmpty) return msg;
    }

    return null;
  }

  String _extractErrorMessage(DioException exception) {
    final response = exception.response;

    if (response == null) {
      return 'Unable to connect to the server.';
    }

    final mapMessage = _extractMapErrorMessage(_asMap(response.data));
    if (mapMessage != null) {
      return mapMessage;
    }

    switch (response.statusCode) {
      case 401:
        return 'Your login session has expired.';

      case 403:
        return 'Your account is not authorized.';

      case 422:
        return 'Please check the information you entered.';

      case 429:
        return 'Too many requests. Please wait.';

      case 500:
        return 'The server encountered an error.';

      default:
        return 'Unable to complete the request.';
    }
  }
}