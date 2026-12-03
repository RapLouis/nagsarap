import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_endpoints.dart';
import 'api_service.dart';
import 'offline_storage_service.dart';

class AuthResult {
  final bool success;
  final String message;

  final Map<String, dynamic>? user;
  final Map<String, dynamic>? student;

  final bool offline;

  /// Compatibility getter for UI widgets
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

  // ===========================================================================
  // LOGIN
  // ===========================================================================

  Future<AuthResult> login({
    required String studentNumber,
    required String password,
  }) async {
    try {
      final response = await _api.dio.post(
        ApiEndpoints.login,
        data: {'student_number': studentNumber.trim(), 'password': password},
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

      await _saveOfflineSession(user: user, student: student);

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

  // ===========================================================================
  // CURRENT USER / SESSION RESTORE
  // ===========================================================================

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

      await _saveOfflineSession(user: user, student: student);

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

  // ===========================================================================
  // DELETE ACCOUNT
  // ===========================================================================

  Future<AuthResult> deleteAccount({required String password}) async {
    try {
      final response = await _api.dio.post(
        '/api/v1/account/delete',
        data: {'password': password},
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      final root = _asMap(response.data);

      if (response.statusCode == 200 && root?['success'] == true) {
        await _clearLocalSession();
        await OfflineStorageService.instance.clearAll();

        return AuthResult(
          success: true,
          message:
              root?['message']?.toString() ??
              'Your account has been permanently deleted.',
        );
      }

      if (root != null) {
        if (root['errors'] is Map) {
          final errors = Map<String, dynamic>.from(root['errors'] as Map);
          if (errors.isNotEmpty) {
            final first = errors.values.first;
            final msg = (first is List && first.isNotEmpty)
                ? first.first.toString()
                : first.toString();
            return AuthResult(success: false, message: msg);
          }
        }

        if (root['message'] != null &&
            root['message'].toString().trim().isNotEmpty) {
          return AuthResult(
            success: false,
            message: root['message'].toString(),
          );
        }
      }

      return const AuthResult(
        success: false,
        message: 'Unable to delete account. Please verify your password.',
      );
    } on DioException catch (e) {
      if (e.response == null) {
        return const AuthResult(
          success: false,
          message: 'Internet connection is required to delete your account.',
        );
      }
      return AuthResult(success: false, message: _extractErrorMessage(e));
    } catch (_) {
      return const AuthResult(
        success: false,
        message: 'Unable to delete account. Please try again.',
      );
    }
  }

  // ===========================================================================
  // RESTORE OFFLINE SESSION
  // ===========================================================================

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

  // ===========================================================================
  // SAVE SERVER-VERIFIED SESSION
  // ===========================================================================

  Future<void> _saveOfflineSession({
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

  // ===========================================================================
  // LOGOUT
  // ===========================================================================

  Future<void> logout() async {
    try {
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

  Future<void> _clearLocalSession() async {
    await _api.removeToken();
    await _storage.delete(key: _cachedUserKey);
    await _storage.delete(key: _cachedStudentKey);
    await _storage.delete(key: _cachedSessionKey);
  }

  // ===========================================================================
  // SESSION STATE
  // ===========================================================================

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

  // ===========================================================================
  // RESPONSE PARSING
  // ===========================================================================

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

  // ===========================================================================
  // ERROR PARSING
  // ===========================================================================

  String _extractErrorMessage(DioException exception) {
    final response = exception.response;

    if (response == null) {
      return 'Unable to connect to the server.';
    }

    if (response.data is Map) {
      final data = Map<String, dynamic>.from(response.data as Map);

      if (data['message'] != null) {
        return data['message'].toString();
      }

      if (data['error'] != null) {
        return data['error'].toString();
      }

      if (data['errors'] is Map) {
        final errors = Map<String, dynamic>.from(data['errors'] as Map);

        if (errors.isNotEmpty) {
          final first = errors.values.first;

          if (first is List && first.isNotEmpty) {
            return first.first.toString();
          }

          return first.toString();
        }
      }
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