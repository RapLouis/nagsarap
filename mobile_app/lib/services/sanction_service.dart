import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/sanction_item.dart';
import 'api_service.dart';

class SanctionResult {
  final bool success;
  final String message;
  final List<SanctionItem> sanctions;
  final SanctionSummary summary;

  const SanctionResult({
    required this.success,
    required this.message,
    required this.sanctions,
    this.summary = const SanctionSummary(),
  });
}

class SanctionService {
  SanctionService._();

  static final SanctionService instance = SanctionService._();

  final ApiService _api = ApiService.instance;

  Future<SanctionResult> getSanctions() async {
    try {
      final response = await _api.dio.get<dynamic>('/api/v1/sanctions');
      final raw = response.data;

      if (raw is! Map) {
        return const SanctionResult(
          success: false,
          message: 'Invalid response from server.',
          sanctions: [],
        );
      }

      final map = Map<String, dynamic>.from(raw);
      if (map['success'] == false) {
        return SanctionResult(
          success: false,
          message: map['message']?.toString() ?? 'Unable to load sanctions.',
          sanctions: const [],
        );
      }

      final sanctions = <SanctionItem>[];
      final rawData = map['data'];
      if (rawData is List) {
        for (final item in rawData) {
          if (item is Map) {
            sanctions.add(
              SanctionItem.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      }

      sanctions.sort((a, b) {
        final first = a.eventDate ??
            a.issuedAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final second = b.eventDate ??
            b.issuedAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return second.compareTo(first);
      });

      final rawSummary = map['summary'];
      final summary = rawSummary is Map
          ? SanctionSummary.fromJson(Map<String, dynamic>.from(rawSummary))
          : SanctionSummary(
              activeCount: sanctions.where((s) => !s.isResolved).length,
              isCleared: sanctions.every((s) => s.isResolved),
            );

      return SanctionResult(
        success: true,
        message: map['message']?.toString() ?? 'Sanctions loaded successfully.',
        sanctions: sanctions,
        summary: summary,
      );
    } on DioException catch (e) {
      debugPrint('SERVER SANCTIONS DIO ERROR: ${e.message}');
      final raw = e.response?.data;
      final msg = raw is Map && raw['message'] != null
          ? raw['message'].toString()
          : 'Unable to load sanctions.';
      return SanctionResult(
        success: false,
        message: msg,
        sanctions: const [],
      );
    } catch (error) {
      debugPrint('SERVER SANCTIONS ERROR: $error');
      return const SanctionResult(
        success: false,
        message: 'Unable to load sanctions.',
        sanctions: [],
      );
    }
  }
}