import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';

typedef JsonMap = Map<String, dynamic>;

class PendingAttendanceRecord {
  const PendingAttendanceRecord({
    required this.uuid,
    required this.eventId,
    required this.attendanceTime,
    required this.latitude,
    required this.longitude,
    required this.locationAccuracy,
    required this.centerFramePath,
    required this.turnedFramePath,
    required this.flashFramePaths,
    required this.livenessDirection,
    this.sessionType = 'time_in',
    this.slotIndex,
    this.checkpointKey,
  });

  final String uuid;
  final int eventId;
  final String attendanceTime;

  final double latitude;
  final double longitude;
  final double locationAccuracy;

  final String centerFramePath;
  final String turnedFramePath;
  final List<String> flashFramePaths;
  final String livenessDirection;
  final String sessionType;
  final int? slotIndex;
  final String? checkpointKey;

  factory PendingAttendanceRecord.fromJson(JsonMap json) {
    List<String> flashes = [];
    if (json['flash_frame_paths'] is List) {
      flashes = List<String>.from(json['flash_frame_paths']);
    }

    final rawSlotIndex = json['slot_index'];
    final parsedSlotIndex = rawSlotIndex is int
        ? rawSlotIndex
        : (rawSlotIndex is num
            ? rawSlotIndex.toInt()
            : int.tryParse(rawSlotIndex?.toString() ?? ''));

    final rawCheckpointKey = json['checkpoint_key']?.toString().trim();

    return PendingAttendanceRecord(
      uuid: json['uuid'].toString(),
      eventId: _readInt(json['event_id']),
      attendanceTime: json['attendance_time'].toString(),
      latitude: _readDouble(json['latitude']),
      longitude: _readDouble(json['longitude']),
      locationAccuracy: _readDouble(json['location_accuracy']),
      centerFramePath: json['center_frame_path']?.toString() ?? '',
      turnedFramePath: json['turned_frame_path']?.toString() ?? '',
      flashFramePaths: flashes,
      livenessDirection: json['liveness_direction']?.toString() == 'right'
          ? 'right'
          : 'left',
      sessionType: json['session_type']?.toString() == 'time_out'
          ? 'time_out'
          : 'time_in',
      slotIndex: parsedSlotIndex,
      checkpointKey: (rawCheckpointKey != null && rawCheckpointKey.isNotEmpty)
          ? rawCheckpointKey
          : null,
    );
  }

  JsonMap toJson() {
    return {
      'uuid': uuid,
      'event_id': eventId,
      'attendance_time': attendanceTime,
      'latitude': latitude,
      'longitude': longitude,
      'location_accuracy': locationAccuracy,
      'center_frame_path': centerFramePath,
      'turned_frame_path': turnedFramePath,
      'flash_frame_paths': flashFramePaths,
      'liveness_direction': livenessDirection,
      'session_type': sessionType,
      if (slotIndex != null) 'slot_index': slotIndex,
      if (checkpointKey != null) 'checkpoint_key': checkpointKey,
    };
  }

  bool get allFilesExist {
    if (centerFramePath.isEmpty || turnedFramePath.isEmpty) {
      return false;
    }

    if (!File(centerFramePath).existsSync() ||
        !File(turnedFramePath).existsSync()) {
      return false;
    }

    for (final path in flashFramePaths) {
      if (!File(path).existsSync()) {
        return false;
      }
    }

    return true;
  }

  static int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  static double _readDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0;
  }
}

class OfflineStorageService {
  OfflineStorageService._();

  static final OfflineStorageService instance = OfflineStorageService._();

  static const String _rootFolderName = 'ccis_attendance_offline';
  static const String _pendingFolderName = 'pending';
  static const String _eventsFileName = 'events.json';
  static const String _historyFileName = 'history.json';

  Future<Directory> _rootDirectory() async {
    final documents = await getApplicationDocumentsDirectory();
    final root = Directory('${documents.path}/$_rootFolderName');

    if (!await root.exists()) {
      await root.create(recursive: true);
    }

    return root;
  }

  Future<Directory> _pendingDirectory() async {
    final root = await _rootDirectory();
    final pending = Directory('${root.path}/$_pendingFolderName');

    if (!await pending.exists()) {
      await pending.create(recursive: true);
    }

    return pending;
  }

  Future<void> cacheEvents(List<JsonMap> events) async {
    final root = await _rootDirectory();
    final file = File('${root.path}/$_eventsFileName');

    final payload = {
      'cached_at': DateTime.now().toUtc().toIso8601String(),
      'events': events,
    };

    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  Future<List<JsonMap>> loadCachedEvents() async {
    try {
      final root = await _rootDirectory();
      final file = File('${root.path}/$_eventsFileName');

      if (!await file.exists()) {
        return [];
      }

      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return [];
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return [];
      }

      final rawEvents = Map<String, dynamic>.from(decoded)['events'];
      if (rawEvents is! List) {
        return [];
      }

      return rawEvents
          .whereType()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> cacheHistory(List<JsonMap> history) async {
    final root = await _rootDirectory();
    final file = File('${root.path}/$_historyFileName');

    final payload = {
      'cached_at': DateTime.now().toUtc().toIso8601String(),
      'history': history,
    };

    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  Future<List<JsonMap>> loadCachedHistory() async {
    try {
      final root = await _rootDirectory();
      final file = File('${root.path}/$_historyFileName');

      if (!await file.exists()) {
        return [];
      }

      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return [];
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return [];
      }

      final rawHistory = Map<String, dynamic>.from(decoded)['history'];
      if (rawHistory is! List) {
        return [];
      }

      return rawHistory
          .whereType()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> hasPendingForEvent(int eventId) async {
    final records = await getPendingAttendances();
    return records.any((record) => record.eventId == eventId);
  }

  Future<bool> hasPendingForCheckpoint({
    required int eventId,
    int? slotIndex,
    String? checkpointKey,
    String? sessionType,
  }) async {
    final records = await getPendingAttendances();
    return records.any((record) {
      if (record.eventId != eventId) return false;
      if (checkpointKey != null && record.checkpointKey != null) {
        return (record.slotIndex ?? 0) == (slotIndex ?? 0) &&
            record.checkpointKey == checkpointKey;
      }
      if (sessionType != null) {
        return record.sessionType == sessionType;
      }
      return true;
    });
  }

  Future<PendingAttendanceRecord> queueAttendance({
    required int eventId,
    required double latitude,
    required double longitude,
    required double locationAccuracy,
    required DateTime attendanceTime,
    required XFile centerFrame,
    required XFile turnedFrame,
    required List<XFile> flashFrames,
    required String livenessDirection,
    String sessionType = 'time_in',
    int? slotIndex,
    String? checkpointKey,
  }) async {
    final pending = await _pendingDirectory();
    final uuid = _generateUuidV4();
    final recordDirectory = Directory('${pending.path}/$uuid');

    await recordDirectory.create(recursive: true);

    try {
      final centerDirectory = Directory('${recordDirectory.path}/center');
      final turnDirectory = Directory('${recordDirectory.path}/turn');
      final flashDirectory = Directory('${recordDirectory.path}/flash');

      await centerDirectory.create(recursive: true);
      await turnDirectory.create(recursive: true);
      await flashDirectory.create(recursive: true);

      final centerPath = '${centerDirectory.path}/center.jpg';
      final turnPath = '${turnDirectory.path}/turned.jpg';

      await File(centerFrame.path).copy(centerPath);
      await File(turnedFrame.path).copy(turnPath);

      final List<String> flashPaths = [];
      for (int i = 0; i < flashFrames.length; i++) {
        final fPath = '${flashDirectory.path}/flash_$i.jpg';
        await File(flashFrames[i].path).copy(fPath);
        flashPaths.add(fPath);
      }

      final record = PendingAttendanceRecord(
        uuid: uuid,
        eventId: eventId,
        attendanceTime: attendanceTime.toUtc().toIso8601String(),
        latitude: latitude,
        longitude: longitude,
        locationAccuracy: locationAccuracy,
        centerFramePath: centerPath,
        turnedFramePath: turnPath,
        flashFramePaths: flashPaths,
        livenessDirection: livenessDirection == 'right' ? 'right' : 'left',
        sessionType: sessionType,
        slotIndex: slotIndex,
        checkpointKey: checkpointKey,
      );

      final metadata = File('${recordDirectory.path}/metadata.json');
      await metadata.writeAsString(jsonEncode(record.toJson()), flush: true);

      return record;
    } catch (_) {
      if (await recordDirectory.exists()) {
        await recordDirectory.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<List<PendingAttendanceRecord>> getPendingAttendances() async {
    final pending = await _pendingDirectory();
    final records = <PendingAttendanceRecord>[];

    await for (final entity in pending.list(followLinks: false)) {
      if (entity is! Directory) continue;

      try {
        final metadata = File('${entity.path}/metadata.json');
        if (!await metadata.exists()) continue;

        final decoded = jsonDecode(await metadata.readAsString());
        if (decoded is! Map) continue;

        final record = PendingAttendanceRecord.fromJson(
          Map<String, dynamic>.from(decoded),
        );

        records.add(record);
      } catch (_) {
        continue;
      }
    }

    records.sort((a, b) => a.attendanceTime.compareTo(b.attendanceTime));
    return records;
  }

  Future<int> pendingCount() async {
    return (await getPendingAttendances()).length;
  }

  Future<void> deletePendingByUuid(String uuid) async {
    final pending = await _pendingDirectory();
    final directory = Directory('${pending.path}/$uuid');

    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  Future<void> deletePending(PendingAttendanceRecord record) {
    return deletePendingByUuid(record.uuid);
  }

  Future<void> clearAll() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      final root = Directory('${documents.path}/$_rootFolderName');
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    } catch (_) {}
  }

  String _generateUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));

    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    String hex(int value) => value.toRadixString(16).padLeft(2, '0');

    final value = bytes.map(hex).join();

    return '${value.substring(0, 8)}-'
        '${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-'
        '${value.substring(16, 20)}-'
        '${value.substring(20, 32)}';
  }
}