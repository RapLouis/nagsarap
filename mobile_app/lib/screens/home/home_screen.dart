import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../main.dart';
import '../../models/attendance_history_item.dart';
import '../../models/event_item.dart';
import '../../services/attendance_history_service.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/event_service.dart';
import '../../services/notification_service.dart';
import '../../services/profile_service.dart';
import '../../services/sanction_service.dart';
import '../../widgets/main_bottom_navigation.dart';

import '../attendance/attendance_face_verification_screen.dart';
import '../attendance/attendance_history_screen.dart';
import '../calendar/calendar_screen.dart';
import '../profile/profile_screen.dart';

class _EventCheckpointInfo {
  final int slotIndex;
  final String checkpointKey;
  final String label;
  final String shortLabel;
  final String windowText;
  final DateTime? start;
  final DateTime? end;
  final bool isRecorded;
  final AttendanceSessionType sessionType;

  const _EventCheckpointInfo({
    required this.slotIndex,
    required this.checkpointKey,
    required this.label,
    required this.shortLabel,
    required this.windowText,
    required this.start,
    required this.end,
    required this.isRecorded,
    required this.sessionType,
  });
}

class HomeScreen extends StatefulWidget {
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? student;
  final bool openScannerOnLoad;

  const HomeScreen({
    super.key,
    this.user,
    this.student,
    this.openScannerOnLoad = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);
  static const Color muted = Color(0xFF64748B);

  bool _loading = true;
  bool _dashboardBusy = false;
  bool _syncingOffline = false;

  String? _error;

  List<EventItem> _events = const [];
  List<AttendanceHistoryItem> _historyRecords = const [];

  int _attendanceCount = 0;
  int _unreadCount = 0;
  int _pendingOfflineCount = 0;

  Uint8List? _profilePhoto;

  Map<String, dynamic>? _currentUser;
  Map<String, dynamic>? _currentStudent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final dashboardLoad = _loadDashboard();
    _restoreIdentity();
    _loadProfilePhoto();

    if (widget.openScannerOnLoad) {
      dashboardLoad.then((_) {
        if (!mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _openAttendanceScanner();
          }
        });
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _loadDashboard(showMainLoader: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String get _firstName {
    final value = _readStudent(['firstname', 'first_name']);
    if (value.isNotEmpty) {
      return _titleCase(value.split(RegExp(r'\s+')).first);
    }
    final userName =
        _currentUser?['name']?.toString().trim() ??
        widget.user?['name']?.toString().trim();

    if (userName != null && userName.isNotEmpty) {
      return _titleCase(userName.split(RegExp(r'\s+')).first);
    }
    return 'Student';
  }

  String get _studentNumber {
    return _readStudent(['student_number', 'student_no']);
  }

  String _readStudent(List<String> keys) {
    for (final key in keys) {
      final value =
          _currentStudent?[key]?.toString().trim() ??
          widget.student?[key]?.toString().trim();

      if (value != null && value.isNotEmpty && value.toLowerCase() != 'null') {
        return value;
      }
    }
    return '';
  }

  bool _readBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      return normalized == 'true' || normalized == '1';
    }
    return false;
  }

  Future<void> _restoreIdentity() async {
    try {
      final result = await AuthService.instance.me();
      if (!mounted || !result.success) return;

      setState(() {
        _currentUser = result.user ?? _currentUser;
        _currentStudent = result.student ?? _currentStudent;
      });
    } catch (e) {
      debugPrint('HOME IDENTITY RESTORE ERROR: $e');
    }
  }

  String _titleCase(String value) {
    return value
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .map(
          (part) => part.length == 1
              ? part.toUpperCase()
              : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  Future<void> _loadProfilePhoto() async {
    final photo = await ProfileService.instance.getProfilePhoto();
    if (!mounted) return;
    setState(() {
      _profilePhoto = photo;
    });
  }

  Future<void> _refreshSanctionsQuietly() async {
    try {
      await SanctionService.instance.getSanctions();
    } catch (_) {}
  }

  Widget _profileAvatar({double radius = 17}) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFE2E8F0),
      backgroundImage:
          _profilePhoto != null ? MemoryImage(_profilePhoto!) : null,
      child: _profilePhoto == null
          ? Icon(
              Icons.person_rounded,
              color: navy,
              size: radius * 1.15,
            )
          : null,
    );
  }

  Future<void> _reloadPage() async {
    HapticFeedback.lightImpact();
    await Future.wait([
      _loadDashboard(showMainLoader: true),
      _restoreIdentity(),
      _loadProfilePhoto(),
    ]);
  }

  Future<void> _loadDashboard({bool showMainLoader = true}) async {
    if (_dashboardBusy) return;
    _dashboardBusy = true;

    if (mounted && showMainLoader) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final pendingBefore =
          await AttendanceService.instance.pendingOfflineCount();

      if (mounted) {
        setState(() {
          _pendingOfflineCount = pendingBefore;
        });
      }

      final eventResult = await EventService.instance.getEvents();
      if (!mounted) return;

      if (pendingBefore > 0) {
        setState(() {
          _syncingOffline = true;
        });

        try {
          final syncResult =
              await AttendanceService.instance.syncPendingAttendances();
          if (mounted) {
            setState(() {
              _pendingOfflineCount = syncResult.remaining;
            });
          }
        } catch (e) {
          debugPrint('HOME OFFLINE SYNC ERROR: $e');
          final remaining =
              await AttendanceService.instance.pendingOfflineCount();
          if (mounted) {
            setState(() {
              _pendingOfflineCount = remaining;
            });
          }
        } finally {
          if (mounted) {
            setState(() {
              _syncingOffline = false;
            });
          }
        }
      }

      final historyResult =
          await AttendanceHistoryService.instance.getHistory();
      final notificationResult =
          await NotificationService.instance.getNotifications();
      _refreshSanctionsQuietly();

      final pendingAfter =
          await AttendanceService.instance.pendingOfflineCount();

      if (!mounted) return;

      setState(() {
        _pendingOfflineCount = pendingAfter;

        if (eventResult.success) {
          _events = eventResult.events;
          _error = null;
        } else {
          _events = const [];
          _error = eventResult.message;
        }

        if (historyResult.success) {
          _historyRecords = historyResult.records;
          _attendanceCount =
              historyResult.records.where((r) => r.isRecorded).length;
        } else {
          _historyRecords = const [];
          _attendanceCount = 0;
        }

        if (notificationResult.success) {
          _unreadCount = notificationResult.unreadCount;
        } else {
          _unreadCount = 0;
        }

        _loading = false;
      });
    } catch (e) {
      debugPrint('HOME DASHBOARD ERROR: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load the dashboard.';
      });
    } finally {
      _dashboardBusy = false;
    }
  }

  List<EventItem> get _todayEvents =>
      _events.where((event) => event.isToday).toList();

  List<EventItem> get _upcomingEvents =>
      _events.where((event) => event.isUpcoming).toList();

  // --------------------------------------------------------------------------
  // 4-CHECKPOINT + LEGACY 2-CHECKPOINT SCHEDULE & STATUS EVALUATION
  // --------------------------------------------------------------------------

  Map<String, dynamic>? _resolveActiveDayMap(EventItem event) {
    final rawDays = event.raw['days'];
    if (rawDays is! List || rawDays.isEmpty) return null;

    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    for (final entry in rawDays) {
      if (entry is Map) {
        final dateVal = entry['date']?.toString().trim() ??
            entry['event_date']?.toString().trim();
        if (dateVal != null && dateVal.startsWith(todayStr)) {
          return Map<String, dynamic>.from(entry);
        }
      }
    }

    final first = rawDays.first;
    return first is Map ? Map<String, dynamic>.from(first) : null;
  }

  bool _isCheckpointRecordedInHistory(
    EventItem event, {
    required int slotIndex,
    required String checkpointKey,
    required AttendanceSessionType sessionType,
  }) {
    final recordedHistory = _historyRecords.where((r) {
      if (!r.isRecorded) return false;
      if (event.id != null && r.eventId != null) {
        return r.eventId == event.id;
      }
      return r.eventName.trim().toLowerCase() ==
          event.name.trim().toLowerCase();
    });

    final expectedBase =
        sessionType == AttendanceSessionType.timeOut ? 'time_out' : 'time_in';

    for (final record in recordedHistory) {
      final raw = record.raw;
      final recCheckpoint =
          raw['checkpoint_key']?.toString().trim().toLowerCase();
      if (recCheckpoint != null && recCheckpoint.isNotEmpty) {
        if (recCheckpoint == checkpointKey) return true;
        continue;
      }

      final rawSlot = raw['slot_index'] ?? raw['slotIndex'];
      final recSlot = rawSlot != null ? int.tryParse(rawSlot.toString()) : null;
      final rawType = (raw['session_type'] ??
              raw['attendance_type'] ??
              raw['type'] ??
              raw['session'] ??
              '')
          .toString()
          .trim()
          .toLowerCase();

      final isOut = rawType.contains('out');
      final recBase = isOut ? 'time_out' : 'time_in';

      if (recSlot != null) {
        if (recSlot == slotIndex && recBase == expectedBase) return true;
      } else if (slotIndex == 0 && recBase == expectedBase) {
        return true;
      }
    }

    return false;
  }

  List<_EventCheckpointInfo> _getEventCheckpoints(EventItem event) {
    final raw = event.raw;

    // 0. Primary parser from EventItem (`days[].slots[]` with morning_* / afternoon_*)
    final modelCheckpoints = event.todayCheckpoints;
    if (modelCheckpoints.isNotEmpty) {
      return modelCheckpoints.map((cp) {
        final sessionType = cp.isTimeOut
            ? AttendanceSessionType.timeOut
            : AttendanceSessionType.timeIn;
        final isAfternoon = cp.checkpointKey.startsWith('afternoon');
        final shortLabel =
            '${isAfternoon ? 'PM' : 'AM'} ${cp.isTimeOut ? 'Out' : 'In'}';
        final recorded = event.isCheckpointRecorded(
              cp.slotIndex,
              cp.checkpointKey,
            ) ||
            _readBool(raw['has_${cp.checkpointKey}']) ||
            _isCheckpointRecordedInHistory(
              event,
              slotIndex: cp.slotIndex,
              checkpointKey: cp.checkpointKey,
              sessionType: sessionType,
            );

        return _EventCheckpointInfo(
          slotIndex: cp.slotIndex,
          checkpointKey: cp.checkpointKey,
          label: cp.label,
          shortLabel: shortLabel,
          windowText: _formatWindowPair(cp.startTime, cp.endTime),
          start: _parseTimeToDateTime(cp.startTime),
          end: _parseTimeToDateTime(cp.endTime),
          isRecorded: recorded,
          sessionType: sessionType,
        );
      }).toList();
    }

    final dayMap = _resolveActiveDayMap(event);
    final rawSlots = dayMap?['slots'];

    // 1. Multi-slot structure (`days[].slots[]`)
    if (rawSlots is List && rawSlots.isNotEmpty) {
      final list = <_EventCheckpointInfo>[];
      for (int i = 0; i < rawSlots.length; i++) {
        final slotObj = rawSlots[i];
        if (slotObj is! Map) continue;
        final slotMap = Map<String, dynamic>.from(slotObj);

        final slotIndex =
            int.tryParse(slotMap['slot_index']?.toString() ?? '') ?? i;

        final hasCombinedMorningAfternoon = _firstNonEmpty(slotMap, [
                  'morning_time_in_start',
                  'morning_time_out_start',
                ]) !=
                null ||
            _firstNonEmpty(slotMap, [
                  'afternoon_time_in_start',
                  'afternoon_time_out_start',
                ]) !=
                null;

        if (hasCombinedMorningAfternoon) {
          void addCombinedSession(
            String prefix,
            String labelPrefix,
            String shortPrefix,
            bool isTimeIn,
          ) {
            final suffix = isTimeIn ? 'time_in' : 'time_out';
            final key = '${prefix}_$suffix';
            final startRaw = _firstNonEmpty(slotMap, [
              '${key}_start',
              if (prefix == 'morning') '${suffix}_start',
            ]);
            final endRaw = _firstNonEmpty(slotMap, [
              '${key}_end',
              if (prefix == 'morning') '${suffix}_end',
            ]);
            if (startRaw == null && endRaw == null) return;

            final sessionType = isTimeIn
                ? AttendanceSessionType.timeIn
                : AttendanceSessionType.timeOut;
            final recorded = event.isCheckpointRecorded(slotIndex, key) ||
                _readBool(slotMap['has_$key'] ?? raw['has_$key']) ||
                _isCheckpointRecordedInHistory(
                  event,
                  slotIndex: slotIndex,
                  checkpointKey: key,
                  sessionType: sessionType,
                );

            list.add(
              _EventCheckpointInfo(
                slotIndex: slotIndex,
                checkpointKey: key,
                label: '$labelPrefix ${isTimeIn ? 'Time-In' : 'Time-Out'}',
                shortLabel: '$shortPrefix ${isTimeIn ? 'In' : 'Out'}',
                windowText: _formatWindowPair(startRaw, endRaw),
                start: startRaw != null ? _parseTimeToDateTime(startRaw) : null,
                end: endRaw != null ? _parseTimeToDateTime(endRaw) : null,
                isRecorded: recorded,
                sessionType: sessionType,
              ),
            );
          }

          if (slotMap['morning_enabled'] != false &&
              slotMap['has_morning'] != false) {
            addCombinedSession('morning', 'Morning', 'AM', true);
            addCombinedSession('morning', 'Morning', 'AM', false);
          }
          if (slotMap['afternoon_enabled'] != false &&
              slotMap['has_afternoon'] != false) {
            addCombinedSession('afternoon', 'Afternoon', 'PM', true);
            addCombinedSession('afternoon', 'Afternoon', 'PM', false);
          }
          continue;
        }

        final periodRaw =
            (slotMap['period'] ?? slotMap['session'] ?? slotMap['name'] ?? '')
                .toString()
                .trim()
                .toLowerCase();

        final bool isMorning = periodRaw == 'morning' || slotIndex == 0;
        final bool isAfternoon = periodRaw == 'afternoon' || slotIndex == 1;

        final String prefixKey = isMorning
            ? 'morning'
            : (isAfternoon ? 'afternoon' : 'slot_$slotIndex');
        final String prefixLabel = isMorning
            ? 'Morning'
            : (isAfternoon ? 'Afternoon' : 'Session ${slotIndex + 1}');
        final String shortPrefix = isMorning
            ? 'AM'
            : (isAfternoon ? 'PM' : 'S${slotIndex + 1}');

        final inStartRaw = _firstNonEmpty(slotMap, [
              'time_in_start',
              'time_in_start_time',
              'time_in_from',
              'start_time',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(slotMap, ['time_in', 'time_in_window']),
              first: true,
            );
        final inEndRaw = _firstNonEmpty(slotMap, [
              'time_in_end',
              'time_in_end_time',
              'time_in_to',
              'time_in_until',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(slotMap, ['time_in', 'time_in_window']),
              first: false,
            );

        final outStartRaw = _firstNonEmpty(slotMap, [
              'time_out_start',
              'time_out_start_time',
              'time_out_from',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(slotMap, ['time_out', 'time_out_window']),
              first: true,
            );
        final outEndRaw = _firstNonEmpty(slotMap, [
              'time_out_end',
              'time_out_end_time',
              'time_out_to',
              'time_out_until',
              'end_time',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(slotMap, ['time_out', 'time_out_window']),
              first: false,
            );

        final inKey = '${prefixKey}_time_in';
        final outKey = '${prefixKey}_time_out';

        final inRecorded = _readBool(
              slotMap['has_time_in'] ??
                  slotMap['time_in_recorded'] ??
                  raw['has_$inKey'],
            ) ||
            _isCheckpointRecordedInHistory(
              event,
              slotIndex: slotIndex,
              checkpointKey: inKey,
              sessionType: AttendanceSessionType.timeIn,
            );

        final outRecorded = _readBool(
              slotMap['has_time_out'] ??
                  slotMap['time_out_recorded'] ??
                  raw['has_$outKey'],
            ) ||
            _isCheckpointRecordedInHistory(
              event,
              slotIndex: slotIndex,
              checkpointKey: outKey,
              sessionType: AttendanceSessionType.timeOut,
            );

        final inStartDt =
            inStartRaw != null ? _parseTimeToDateTime(inStartRaw) : null;
        final inEndDt =
            inEndRaw != null ? _parseTimeToDateTime(inEndRaw) : null;
        final outStartDt =
            outStartRaw != null ? _parseTimeToDateTime(outStartRaw) : null;
        final outEndDt =
            outEndRaw != null ? _parseTimeToDateTime(outEndRaw) : null;

        list.add(
          _EventCheckpointInfo(
            slotIndex: slotIndex,
            checkpointKey: inKey,
            label: '$prefixLabel Time-In',
            shortLabel: '$shortPrefix In',
            windowText: _formatWindowPair(inStartRaw, inEndRaw),
            start: inStartDt,
            end: inEndDt,
            isRecorded: inRecorded,
            sessionType: AttendanceSessionType.timeIn,
          ),
        );

        list.add(
          _EventCheckpointInfo(
            slotIndex: slotIndex,
            checkpointKey: outKey,
            label: '$prefixLabel Time-Out',
            shortLabel: '$shortPrefix Out',
            windowText: _formatWindowPair(outStartRaw, outEndRaw),
            start: outStartDt,
            end: outEndDt,
            isRecorded: outRecorded,
            sessionType: AttendanceSessionType.timeOut,
          ),
        );
      }
      if (list.isNotEmpty) return list;
    }

    // 2. Top-level morning_* / afternoon_* keys
    final hasTopLevelMorning = _firstNonEmpty(raw, [
          'morning_time_in_start',
          'morning_time_in_end',
          'morning_time_in',
          'morning_time_out_start',
          'morning_time_out_end',
          'morning_time_out',
        ]) !=
        null;
    final hasTopLevelAfternoon = _firstNonEmpty(raw, [
          'afternoon_time_in_start',
          'afternoon_time_in_end',
          'afternoon_time_in',
          'afternoon_time_out_start',
          'afternoon_time_out_end',
          'afternoon_time_out',
        ]) !=
        null;

    if (hasTopLevelMorning || hasTopLevelAfternoon) {
      final list = <_EventCheckpointInfo>[];
      void addPrefixed(
        int slotIndex,
        String prefix,
        String labelPrefix,
        String shortPrefix,
        bool isTimeIn,
      ) {
        final suffix = isTimeIn ? 'time_in' : 'time_out';
        final key = '${prefix}_$suffix';
        final startRaw = _firstNonEmpty(raw, [
              '${key}_start',
              '${key}_start_time',
              '${key}_from',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(raw, [key, '${key}_window']),
              first: true,
            );
        final endRaw = _firstNonEmpty(raw, [
              '${key}_end',
              '${key}_end_time',
              '${key}_to',
            ]) ??
            _parseRangePart(
              _firstNonEmpty(raw, [key, '${key}_window']),
              first: false,
            );
        final sessionType = isTimeIn
            ? AttendanceSessionType.timeIn
            : AttendanceSessionType.timeOut;
        final recorded = _readBool(raw['has_$key']) ||
            _isCheckpointRecordedInHistory(
              event,
              slotIndex: slotIndex,
              checkpointKey: key,
              sessionType: sessionType,
            );

        list.add(
          _EventCheckpointInfo(
            slotIndex: slotIndex,
            checkpointKey: key,
            label: '$labelPrefix ${isTimeIn ? 'Time-In' : 'Time-Out'}',
            shortLabel: '$shortPrefix ${isTimeIn ? 'In' : 'Out'}',
            windowText: _formatWindowPair(startRaw, endRaw),
            start: startRaw != null ? _parseTimeToDateTime(startRaw) : null,
            end: endRaw != null ? _parseTimeToDateTime(endRaw) : null,
            isRecorded: recorded,
            sessionType: sessionType,
          ),
        );
      }

      if (hasTopLevelMorning) {
        addPrefixed(0, 'morning', 'Morning', 'AM', true);
        addPrefixed(0, 'morning', 'Morning', 'AM', false);
      }
      if (hasTopLevelAfternoon) {
        addPrefixed(1, 'afternoon', 'Afternoon', 'PM', true);
        addPrefixed(1, 'afternoon', 'Afternoon', 'PM', false);
      }
      return list;
    }

    return const [];
  }

  String? _firstNonEmpty(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final val = map[key];
      if (val == null) continue;
      final str = val.toString().trim();
      if (str.isNotEmpty && str.toLowerCase() != 'null') return str;
    }
    return null;
  }

  String? _parseRangePart(String? rangeStr, {required bool first}) {
    if (rangeStr == null || !rangeStr.contains(RegExp(r'[-–]'))) return null;
    final parts = rangeStr.split(RegExp(r'[-–]')).map((s) => s.trim()).toList();
    if (parts.length < 2) return null;
    return first ? parts.first : parts.last;
  }

  String _formatWindowPair(String? startRaw, String? endRaw) {
    final s = startRaw != null ? _formatTime12Hour(startRaw) : 'TBA';
    final e = endRaw != null ? _formatTime12Hour(endRaw) : 'TBA';
    return '$s – $e';
  }

  _EventCheckpointInfo? _getActiveCheckpointForEvent(EventItem event) {
    if (!event.isToday) return null;
    final checkpoints = _getEventCheckpoints(event);
    if (checkpoints.isEmpty) return null;

    final now = DateTime.now();
    for (final cp in checkpoints) {
      if (cp.isRecorded) continue;
      final start = cp.start;
      final end = cp.end;
      if (start == null || end == null) continue;

      var adjustedEnd = end;
      if (adjustedEnd.isBefore(start)) {
        adjustedEnd = adjustedEnd.add(const Duration(days: 1));
      }

      if ((now.isAfter(start) || now.isAtSameMomentAs(start)) &&
          (now.isBefore(adjustedEnd) || now.isAtSameMomentAs(adjustedEnd))) {
        return cp;
      }
    }

    return null;
  }

  _EventCheckpointInfo? _getNextUpcomingCheckpointForEvent(EventItem event) {
    if (!event.isToday) return null;
    final checkpoints = _getEventCheckpoints(event);
    if (checkpoints.isEmpty) return null;

    final now = DateTime.now();
    _EventCheckpointInfo? nextCp;
    for (final cp in checkpoints) {
      if (cp.isRecorded || cp.start == null) continue;
      if (cp.start!.isAfter(now)) {
        if (nextCp == null || cp.start!.isBefore(nextCp.start!)) {
          nextCp = cp;
        }
      }
    }
    return nextCp;
  }

  bool _hasRawTimeIn(EventItem event) {
    final raw = event.raw;
    return _readBool(
      raw['has_time_in'] ??
          raw['student_has_time_in'] ??
          raw['time_in_recorded'],
    );
  }

  bool _hasRawTimeOut(EventItem event) {
    final raw = event.raw;
    return _readBool(
      raw['has_time_out'] ??
          raw['student_has_time_out'] ??
          raw['time_out_recorded'],
    );
  }

  int _getAttendanceCountForEvent(EventItem event) {
    final checkpoints = _getEventCheckpoints(event);
    if (checkpoints.isNotEmpty) {
      return checkpoints.where((c) => c.isRecorded).length;
    }

    final recordedHistory = _historyRecords.where((r) => r.isRecorded);
    int historyCount = 0;
    if (event.id != null) {
      historyCount = recordedHistory.where((r) => r.eventId == event.id).length;
    } else {
      final cleanName = event.name.trim().toLowerCase();
      historyCount = recordedHistory
          .where((r) => r.eventName.trim().toLowerCase() == cleanName)
          .length;
    }

    int rawCount = 0;
    if (_hasRawTimeIn(event)) rawCount++;
    if (_hasRawTimeOut(event)) rawCount++;

    return historyCount > rawCount ? historyCount : rawCount;
  }

  int _getTotalCheckpointsForEvent(EventItem event) {
    final checkpoints = _getEventCheckpoints(event);
    return checkpoints.isNotEmpty ? checkpoints.length : 2;
  }

  bool _hasTimeInForEvent(EventItem event) =>
      _hasRawTimeIn(event) || _getAttendanceCountForEvent(event) >= 1;

  bool _hasTimeOutForEvent(EventItem event) =>
      _hasRawTimeOut(event) || _getAttendanceCountForEvent(event) >= 2;

  AttendanceSessionType? _getActiveSessionForEvent(EventItem event) {
    if (!event.isToday) return null;

    final checkpoints = _getEventCheckpoints(event);
    if (checkpoints.isNotEmpty) {
      return _getActiveCheckpointForEvent(event)?.sessionType;
    }

    final hasTimeIn = _hasTimeInForEvent(event);
    final hasTimeOut = _hasTimeOutForEvent(event);
    if (hasTimeIn && hasTimeOut) return null;

    final now = DateTime.now();

    bool isInsideWindow(String windowStr) {
      final parts =
          windowStr.split(RegExp(r'[-–]')).map((s) => s.trim()).toList();
      if (parts.length < 2) return false;

      final start = _parseTimeToDateTime(parts[0]);
      final end = _parseTimeToDateTime(parts[1]);
      if (start == null || end == null) return false;

      DateTime adjustedEnd = end;
      if (adjustedEnd.isBefore(start)) {
        adjustedEnd = adjustedEnd.add(const Duration(days: 1));
      }

      return (now.isAfter(start) || now.isAtSameMomentAs(start)) &&
          (now.isBefore(adjustedEnd) || now.isAtSameMomentAs(adjustedEnd));
    }

    if (!hasTimeOut && isInsideWindow(_getTimeOutWindow(event))) {
      return AttendanceSessionType.timeOut;
    }

    if (!hasTimeIn && isInsideWindow(_getTimeInWindow(event))) {
      return AttendanceSessionType.timeIn;
    }

    return null;
  }

  bool _isEventWindowActive(EventItem event) =>
      _getActiveSessionForEvent(event) != null;

  Future<void> _openHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AttendanceHistoryScreen()),
    );
    if (mounted) await _loadDashboard(showMainLoader: false);
  }

  Future<void> _openCalendar() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CalendarScreen()),
    );
    if (mounted) await _loadDashboard(showMainLoader: false);
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
    if (mounted) {
      await _loadProfilePhoto();
      await _loadDashboard(showMainLoader: false);
    }
  }

  Future<void> _openAttendanceScannerForEvent(EventItem event) async {
    final activeCheckpoint = _getActiveCheckpointForEvent(event);
    final hasTimeIn = activeCheckpoint != null
        ? (activeCheckpoint.sessionType == AttendanceSessionType.timeOut)
        : _hasTimeInForEvent(event);
    final hasTimeOut = activeCheckpoint != null
        ? activeCheckpoint.isRecorded
        : _hasTimeOutForEvent(event);

    final recorded = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AttendanceFaceVerificationScreen(
          event: event,
          studentName: _firstName,
          hasTimeIn: hasTimeIn,
          hasTimeOut: hasTimeOut,
          timeInWindow: activeCheckpoint != null &&
                  activeCheckpoint.sessionType == AttendanceSessionType.timeIn
              ? activeCheckpoint.windowText
              : _getTimeInWindow(event),
          timeOutWindow: activeCheckpoint != null &&
                  activeCheckpoint.sessionType == AttendanceSessionType.timeOut
              ? activeCheckpoint.windowText
              : _getTimeOutWindow(event),
          slotIndex: activeCheckpoint?.slotIndex,
          checkpointKey: activeCheckpoint?.checkpointKey,
          checkpointLabel: activeCheckpoint?.label,
        ),
      ),
    );

    if (recorded == true && mounted) {
      await _loadDashboard(showMainLoader: false);
    }
  }

  Future<void> _openAttendanceScanner() async {
    final today = _todayEvents;

    if (today.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.info_outline_rounded, color: gold, size: 18),
              SizedBox(width: 10),
              Text('No event is scheduled for today.'),
            ],
          ),
          backgroundColor: navy,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }

    if (today.length == 1) {
      final event = today.first;
      if (!_isEventWindowActive(event)) {
        _showEventDetailModal(event);
        return;
      }
      _openAttendanceScannerForEvent(event);
    } else {
      final selectedEvent = await showModalBottomSheet<EventItem>(
        context: context,
        backgroundColor: Theme.of(context).cardColor,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (BuildContext sheetContext) {
          final isDark = themeController.isDarkMode;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select Event',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: isDark ? Colors.white : navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Choose an active event to record attendance.',
                    style: TextStyle(color: muted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  for (final event in today) ...[
                    Builder(
                      builder: (ctx) {
                        final activeCheckpoint =
                            _getActiveCheckpointForEvent(event);
                        final activeSession = _getActiveSessionForEvent(event);
                        final isActive = activeSession != null;
                        final count = _getAttendanceCountForEvent(event);
                        final total = _getTotalCheckpointsForEvent(event);
                        final isCompleted = count >= total;

                        final subtitleText = isCompleted
                            ? 'Completed ($count/$total)'
                            : (activeCheckpoint != null
                                ? '${activeCheckpoint.label} open now'
                                : (activeSession ==
                                        AttendanceSessionType.timeOut
                                    ? 'Time-Out open now'
                                    : (activeSession ==
                                            AttendanceSessionType.timeIn
                                        ? 'Time-In open now'
                                        : 'Outside attendance window')));

                        return Opacity(
                          opacity: isActive ? 1.0 : 0.65,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isActive
                                    ? gold
                                    : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0)),
                                width: isActive ? 1.4 : 1.0,
                              ),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: (isActive
                                          ? const Color(0xFF10B981)
                                          : muted)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  isActive
                                      ? Icons.qr_code_scanner_rounded
                                      : Icons.lock_clock_rounded,
                                  color: isActive
                                      ? const Color(0xFF10B981)
                                      : muted,
                                  size: 19,
                                ),
                              ),
                              title: Text(
                                event.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: isDark ? Colors.white : navy,
                                ),
                              ),
                              subtitle: Text(
                                subtitleText,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isActive
                                      ? const Color(0xFF16A34A)
                                      : muted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              trailing: Icon(
                                isActive
                                    ? Icons.arrow_forward_ios_rounded
                                    : Icons.info_outline_rounded,
                                color: isActive ? navy : muted,
                                size: 15,
                              ),
                              onTap: isActive
                                  ? () => Navigator.pop(sheetContext, event)
                                  : () {
                                      Navigator.pop(sheetContext);
                                      _showEventDetailModal(event);
                                    },
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );

      if (selectedEvent != null && mounted) {
        _openAttendanceScannerForEvent(selectedEvent);
      }
    }
  }

  String _formatDate(EventItem event) {
    final parsed = event.date;
    if (parsed != null) {
      return DateFormat('EEE, MMM d, yyyy').format(parsed);
    }
    return event.eventDate.isNotEmpty ? event.eventDate : 'Date TBA';
  }

  void _showSummaryDetails(String category) {
    final isToday = category == 'Today';
    final items = isToday ? _todayEvents : _upcomingEvents;
    final isDark = themeController.isDarkMode;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF475569)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "$category's Events (${items.length})",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        color: isDark ? Colors.white : navy,
                      ),
                    ),
                    _closeSheetButton(ctx, isDark),
                  ],
                ),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        isToday
                            ? 'No events scheduled for today.'
                            : 'No upcoming events scheduled.',
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.45,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final evt = items[index];
                        final checkpoints = _getEventCheckpoints(evt);
                        final scheduleSnippet = checkpoints.isNotEmpty
                            ? checkpoints.first.windowText
                            : _getTimeInWindow(evt);
                        return ListTile(
                          tileColor: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          title: Text(
                            evt.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: isDark ? Colors.white : navy,
                            ),
                          ),
                          subtitle: Text(
                            '${_formatDate(evt)} • $scheduleSnippet',
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: muted,
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            _showEventDetailModal(evt);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _closeSheetButton(BuildContext ctx, bool isDark) {
    return InkWell(
      onTap: () => Navigator.pop(ctx),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.close_rounded,
          size: 18,
          color: isDark ? Colors.white70 : const Color(0xFF475569),
        ),
      ),
    );
  }

  void _showEventDetailModal(EventItem event) {
    final checkpoints = _getEventCheckpoints(event);
    final count = _getAttendanceCountForEvent(event);
    final total = _getTotalCheckpointsForEvent(event);
    final isCompleted = count >= total;
    final hasPartial = count > 0 && !isCompleted;

    final activeCheckpoint = _getActiveCheckpointForEvent(event);
    final activeSession = _getActiveSessionForEvent(event);
    final isWindowActive = activeSession != null;
    final nextCheckpoint =
        (!isWindowActive && !isCompleted) ? _getNextUpcomingCheckpointForEvent(event) : null;
    final isDark = themeController.isDarkMode;

    final morningCheckpoints = checkpoints
        .where((c) => c.checkpointKey.startsWith('morning'))
        .toList();
    final afternoonCheckpoints = checkpoints
        .where((c) => c.checkpointKey.startsWith('afternoon'))
        .toList();
    final hasSplitSessions =
        morningCheckpoints.isNotEmpty && afternoonCheckpoints.isNotEmpty;

    final venueLocation =
        event.venue.isNotEmpty ? event.venue : 'Main Campus';

    final surfaceSubtle =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderSubtle =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              event.name,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: isDark ? Colors.white : navy,
                              ),
                            ),
                            if (event.description.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                event.description,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.35,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _closeSheetButton(ctx, isDark),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: isCompleted
                              ? const Color(0xFFDCFCE7)
                              : (isWindowActive
                                  ? const Color(0xFFFEF3C7)
                                  : (hasPartial
                                      ? const Color(0xFFFEF3C7)
                                      : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFEEF2FF)))),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isCompleted
                              ? 'Completed ($count/$total)'
                              : (isWindowActive
                                  ? '${activeCheckpoint?.label ?? 'Check-In'} Open'
                                  : '$count of $total Checkpoints'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isCompleted
                                ? const Color(0xFF15803D)
                                : (isWindowActive || hasPartial
                                    ? const Color(0xFFB45309)
                                    : (isDark ? gold : navy)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Compact Date & Venue Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: surfaceSubtle,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 15,
                                color: isDark ? gold : navy,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formatDate(event),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 18,
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          color: borderSubtle,
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.place_outlined,
                                size: 16,
                                color: Color(0xFFD97706),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  venueLocation,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'ATTENDANCE WINDOWS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: isDark ? const Color(0xFF94A3B8) : muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (hasSplitSessions) ...[
                    _buildModalSessionCard(
                      title: 'Morning Session',
                      items: morningCheckpoints,
                      activeCheckpoint: activeCheckpoint,
                      isDark: isDark,
                      surfaceColor: surfaceSubtle,
                      borderColor: borderSubtle,
                    ),
                    const SizedBox(height: 10),
                    _buildModalSessionCard(
                      title: 'Afternoon Session',
                      items: afternoonCheckpoints,
                      activeCheckpoint: activeCheckpoint,
                      isDark: isDark,
                      surfaceColor: surfaceSubtle,
                      borderColor: borderSubtle,
                    ),
                  ] else if (checkpoints.isNotEmpty) ...[
                    _buildModalSessionCard(
                      title: 'Schedule',
                      items: checkpoints,
                      activeCheckpoint: activeCheckpoint,
                      isDark: isDark,
                      surfaceColor: surfaceSubtle,
                      borderColor: borderSubtle,
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: surfaceSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderSubtle),
                      ),
                      child: Column(
                        children: [
                          _buildModalFallbackRow(
                            label: 'Time-In',
                            window: _getTimeInWindow(event),
                            isRecorded: _hasTimeInForEvent(event),
                            isDark: isDark,
                          ),
                          Divider(height: 18, color: borderSubtle),
                          _buildModalFallbackRow(
                            label: 'Time-Out',
                            window: _getTimeOutWindow(event),
                            isRecorded: _hasTimeOutForEvent(event),
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (isWindowActive && !isCompleted)
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openAttendanceScannerForEvent(event);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark ? gold : navy,
                          foregroundColor: isDark ? navy : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        icon: const Icon(
                          Icons.face_retouching_natural_rounded,
                          size: 19,
                        ),
                        label: Text(
                          activeCheckpoint != null
                              ? 'Verify ${activeCheckpoint.label}'
                              : (activeSession == AttendanceSessionType.timeOut
                                  ? 'Verify Time-Out'
                                  : 'Verify Time-In'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 14,
                      ),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                            : surfaceSubtle,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isCompleted
                              ? const Color(0xFF16A34A).withValues(alpha: 0.3)
                              : borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isCompleted
                                ? Icons.check_circle_rounded
                                : (nextCheckpoint != null
                                    ? Icons.schedule_rounded
                                    : Icons.lock_outline_rounded),
                            size: 15,
                            color: isCompleted
                                ? const Color(0xFF16A34A)
                                : (nextCheckpoint != null
                                    ? (isDark ? gold : navy)
                                    : muted),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              isCompleted
                                  ? 'All checkpoints recorded for this event.'
                                  : (nextCheckpoint != null
                                      ? 'Next: ${nextCheckpoint.label} at ${_formatDateTime12Hour(nextCheckpoint.start!)}'
                                      : 'Attendance window is currently closed.'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: isCompleted
                                    ? const Color(0xFF16A34A)
                                    : (nextCheckpoint != null
                                        ? (isDark ? gold : navy)
                                        : (isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF475569))),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildModalSessionCard({
    required String title,
    required List<_EventCheckpointInfo> items,
    required _EventCheckpointInfo? activeCheckpoint,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFF94A3B8) : muted,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 16, color: borderColor),
            Builder(
              builder: (_) {
                final cp = items[i];
                final isOpen =
                    activeCheckpoint?.checkpointKey == cp.checkpointKey;
                final shortName =
                    cp.sessionType == AttendanceSessionType.timeIn
                        ? 'Time-In'
                        : 'Time-Out';

                final Color dotColor = cp.isRecorded
                    ? const Color(0xFF16A34A)
                    : (isOpen
                        ? const Color(0xFFD97706)
                        : (cp.sessionType == AttendanceSessionType.timeIn
                            ? const Color(0xFF10B981)
                            : const Color(0xFF64748B)));

                final String badgeText = cp.isRecorded
                    ? 'Recorded'
                    : (isOpen ? 'Open' : 'Closed');

                final Color badgeBg = cp.isRecorded
                    ? const Color(0xFFDCFCE7)
                    : (isOpen
                        ? const Color(0xFFFEF3C7)
                        : (isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE2E8F0).withValues(alpha: 0.7)));

                final Color badgeFg = cp.isRecorded
                    ? const Color(0xFF15803D)
                    : (isOpen
                        ? const Color(0xFFB45309)
                        : (isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF475569)));

                return Row(
                  children: [
                    Icon(
                      cp.isRecorded
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_checked_rounded,
                      size: 15,
                      color: dotColor,
                    ),
                    const SizedBox(width: 9),
                    SizedBox(
                      width: 66,
                      child: Text(
                        shortName,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFCBD5E1)
                              : const Color(0xFF475569),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        cp.windowText,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: badgeFg,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModalFallbackRow({
    required String label,
    required String window,
    required bool isRecorded,
    required bool isDark,
  }) {
    return Row(
      children: [
        Icon(
          isRecorded
              ? Icons.check_circle_rounded
              : Icons.radio_button_checked_rounded,
          size: 15,
          color: isRecorded ? const Color(0xFF16A34A) : muted,
        ),
        const SizedBox(width: 9),
        SizedBox(
          width: 66,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color:
                  isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
            ),
          ),
        ),
        Expanded(
          child: Text(
            window,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  String _formatTime12Hour(String timeStr) {
    final clean = timeStr.trim();
    if (clean.isEmpty || clean.toLowerCase() == 'tba') return 'TBA';

    final parsed = _parseTimeToDateTime(clean);
    if (parsed != null) {
      return DateFormat('h:mm a').format(parsed);
    }
    return clean;
  }

  DateTime? _parseTimeToDateTime(String timeStr) {
    final clean = timeStr.trim();
    if (clean.isEmpty || clean.toLowerCase() == 'tba') return null;
    final now = DateTime.now();

    final amPmMatch = RegExp(
      r'(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(AM|PM)',
      caseSensitive: false,
    ).firstMatch(clean);

    if (amPmMatch != null) {
      int hour = int.parse(amPmMatch.group(1)!);
      final minute = int.parse(amPmMatch.group(2)!);
      final second =
          amPmMatch.group(3) != null ? int.parse(amPmMatch.group(3)!) : 0;
      final period = amPmMatch.group(4)!.toUpperCase();

      if (period == 'PM' && hour < 12) hour += 12;
      if (period == 'AM' && hour == 12) hour = 0;

      return DateTime(now.year, now.month, now.day, hour, minute, second);
    }

    final h24Match = RegExp(
      r'\b([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?\b',
    ).firstMatch(clean);

    if (h24Match != null) {
      final hour = int.parse(h24Match.group(1)!);
      final minute = int.parse(h24Match.group(2)!);
      final second =
          h24Match.group(3) != null ? int.parse(h24Match.group(3)!) : 0;

      return DateTime(now.year, now.month, now.day, hour, minute, second);
    }

    final iso = DateTime.tryParse(clean);
    if (iso != null) {
      final local = iso.toLocal();
      return DateTime(
        now.year,
        now.month,
        now.day,
        local.hour,
        local.minute,
        local.second,
      );
    }

    return null;
  }

  String _formatDateTime12Hour(DateTime dt) {
    return DateFormat('h:mm a').format(dt);
  }

  String _getTimeInWindow(EventItem event) {
    final combinedWindow = _extractEventProperty(event, [
      'time_in_window',
      'timeInWindow',
      'time_in_range',
      'time_in_slot',
      'time_in_text',
      'timeInText',
    ]);

    if (combinedWindow != null && combinedWindow.contains(RegExp(r'[-–]'))) {
      final parts = combinedWindow.split(RegExp(r'[-–]'));
      if (parts.length >= 2) {
        final s = _formatTime12Hour(parts[0].trim());
        final e = _formatTime12Hour(parts[1].trim());
        if (s.isNotEmpty && e.isNotEmpty) return '$s – $e';
      }
    }

    final rawStart = _extractEventProperty(event, [
          'morning_time_in_start',
          'time_in_start',
          'timeInStart',
          'time_in_start_time',
          'timeInStartTime',
          'time_in_window_start',
          'timeInWindowStart',
          'time_in_from',
          'timeInFrom',
          'time_in_open',
          'timeInOpen',
          'timein_start',
          'in_start',
        ]) ??
        event.startTime;

    final rawEnd = _extractEventProperty(event, [
      'morning_time_in_end',
      'time_in_end',
      'timeInEnd',
      'time_in_end_time',
      'timeInEndTime',
      'time_in_window_end',
      'timeInWindowEnd',
      'time_in_to',
      'timeInTo',
      'time_in_close',
      'timeInClose',
      'timein_end',
      'in_end',
    ]);

    final startStr = _formatTime12Hour(rawStart);

    if (rawEnd != null && rawEnd.isNotEmpty) {
      final endStr = _formatTime12Hour(rawEnd);
      return '$startStr – $endStr';
    }

    final rawOutStart = _extractEventProperty(event, [
      'morning_time_out_start',
      'time_out_start',
      'timeOutStart',
      'time_out_start_time',
      'timeOutStartTime',
      'time_out_window_start',
      'timeOutWindowStart',
      'time_out_from',
      'timeOutFrom',
      'time_out_open',
      'timeOutOpen',
      'timeout_start',
      'out_start',
    ]);

    if (rawOutStart != null && rawOutStart.isNotEmpty) {
      final endStr = _formatTime12Hour(rawOutStart);
      return '$startStr – $endStr';
    }

    final dtStart = _parseTimeToDateTime(rawStart);
    final dtEnd = _parseTimeToDateTime(event.endTime);

    if (dtStart != null && dtEnd != null && dtEnd.isAfter(dtStart)) {
      final midDiff = dtEnd.difference(dtStart).inSeconds ~/ 2;
      final dtMid = dtStart.add(Duration(seconds: midDiff));
      return '$startStr – ${_formatDateTime12Hour(dtMid)}';
    }

    return '$startStr – ${_formatTime12Hour(event.endTime)}';
  }

  String _getTimeOutWindow(EventItem event) {
    final combinedWindow = _extractEventProperty(event, [
      'time_out_window',
      'timeOutWindow',
      'time_out_range',
      'time_out_slot',
      'time_out_text',
      'timeOutText',
    ]);

    if (combinedWindow != null && combinedWindow.contains(RegExp(r'[-–]'))) {
      final parts = combinedWindow.split(RegExp(r'[-–]'));
      if (parts.length >= 2) {
        final s = _formatTime12Hour(parts[0].trim());
        final e = _formatTime12Hour(parts[1].trim());
        if (s.isNotEmpty && e.isNotEmpty) return '$s – $e';
      }
    }

    final rawEnd = _extractEventProperty(event, [
          'morning_time_out_end',
          'time_out_end',
          'timeOutEnd',
          'time_out_end_time',
          'timeOutEndTime',
          'time_out_window_end',
          'timeOutWindowEnd',
          'time_out_to',
          'timeOutTo',
          'time_out_close',
          'timeOutClose',
          'timeout_end',
          'out_end',
        ]) ??
        event.endTime;

    final rawStart = _extractEventProperty(event, [
      'morning_time_out_start',
      'time_out_start',
      'timeOutStart',
      'time_out_start_time',
      'timeOutStartTime',
      'time_out_window_start',
      'timeOutWindowStart',
      'time_out_from',
      'timeOutFrom',
      'time_out_open',
      'timeOutOpen',
      'timeout_start',
      'out_start',
    ]);

    final endStr = _formatTime12Hour(rawEnd);

    if (rawStart != null && rawStart.isNotEmpty) {
      final startStr = _formatTime12Hour(rawStart);
      return '$startStr – $endStr';
    }

    final rawInEnd = _extractEventProperty(event, [
      'morning_time_in_end',
      'time_in_end',
      'timeInEnd',
      'time_in_end_time',
      'timeInEndTime',
      'time_in_window_end',
      'timeInWindowEnd',
      'time_in_to',
      'timeInTo',
      'time_in_close',
      'timeInClose',
      'timein_end',
      'in_end',
    ]);

    if (rawInEnd != null && rawInEnd.isNotEmpty) {
      final startStr = _formatTime12Hour(rawInEnd);
      return '$startStr – $endStr';
    }

    final dtStart = _parseTimeToDateTime(event.startTime);
    final dtEnd = _parseTimeToDateTime(rawEnd);

    if (dtStart != null && dtEnd != null && dtEnd.isAfter(dtStart)) {
      final midDiff = dtEnd.difference(dtStart).inSeconds ~/ 2;
      final dtMid = dtStart.add(Duration(seconds: midDiff));
      return '${_formatDateTime12Hour(dtMid)} – $endStr';
    }

    return '${_formatTime12Hour(event.startTime)} – $endStr';
  }

  String? _findInMap(Map map, List<String> targetKeys) {
    final cleanTargets =
        targetKeys.map((k) => k.toLowerCase().replaceAll('_', '')).toList();

    for (final entry in map.entries) {
      final keyStr = entry.key.toString().toLowerCase().replaceAll('_', '');
      if (cleanTargets.contains(keyStr) && entry.value != null) {
        final val = entry.value.toString().trim();
        if (val.isNotEmpty && val.toLowerCase() != 'null') {
          return val;
        }
      }
    }

    for (final value in map.values) {
      if (value is Map) {
        final found = _findInMap(value, targetKeys);
        if (found != null) return found;
      } else if (value is List) {
        for (final item in value) {
          if (item is Map) {
            final found = _findInMap(item, targetKeys);
            if (found != null) return found;
          }
        }
      }
    }

    return null;
  }

  String? _extractEventProperty(EventItem event, List<String> keys) {
    final foundInRaw = _findInMap(event.raw, keys);
    if (foundInRaw != null) return foundInRaw;

    final cleanTargets =
        keys.map((k) => k.toLowerCase().replaceAll('_', '')).toList();
    for (final entry in event.raw.entries) {
      final keyClean = entry.key.toString().toLowerCase().replaceAll('_', '');
      if (cleanTargets.contains(keyClean) && entry.value != null) {
        final val = entry.value.toString().trim();
        if (val.isNotEmpty && val.toLowerCase() != 'null') {
          return val;
        }
      }
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final isDark = themeController.isDarkMode;
        final dateString = DateFormat('EEE, MMM d').format(DateTime.now());

        return Scaffold(
          backgroundColor:
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF4F6FA),
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(66),
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : navy,
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : gold.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _dashboardBusy ? null : _reloadPage,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: gold.withValues(alpha: 0.8),
                                  width: 1.5,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Transform.scale(
                                scale: 1.45,
                                child: Image.asset(
                                  'lib/screens/images/logo.jpeg',
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Welcome, $_firstName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.1,
                            ),
                          ),
                          if (_studentNumber.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              _studentNumber,
                              style: const TextStyle(
                                color: gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(width: 10),
                      InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: _openProfile,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: gold, width: 1.6),
                          ),
                          child: _profileAvatar(radius: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: RefreshIndicator(
            color: gold,
            onRefresh: () => _loadDashboard(showMainLoader: false),
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: gold),
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                    children: [
                      if (_pendingOfflineCount > 0 || _syncingOffline) ...[
                        _buildPendingOfflineCard(),
                        const SizedBox(height: 16),
                      ],
                      _buildHeaderSection(dateString),
                      const SizedBox(height: 14),
                      _buildOverviewSection(),
                      const SizedBox(height: 22),
                      _buildEventsSectionHeader(),
                      const SizedBox(height: 10),
                      if (_error != null)
                        _buildErrorWidget()
                      else if (_todayEvents.isEmpty)
                        _buildEmptyEventsWidget()
                      else
                        ..._todayEvents.map(
                          (evt) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildEventCard(evt, today: true),
                          ),
                        ),
                      if (_upcomingEvents.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildUpcomingSection(),
                      ],
                    ],
                  ),
          ),
          bottomNavigationBar: MainBottomNavigation(
            currentIndex: 0,
            notificationBadge: _unreadCount,
            onHomeRefresh: () => _loadDashboard(showMainLoader: false),
            onScan: _openAttendanceScanner,
          ),
          floatingActionButton: MainBottomNavigation.scannerButton(
            context,
            currentIndex: 0,
            onPressed: _openAttendanceScanner,
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerDocked,
        );
      },
    );
  }

  BoxDecoration _cardDecoration(bool isDark, {Color? borderColor}) {
    return BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: borderColor ??
            (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      boxShadow: isDark
          ? null
          : [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.035),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
    );
  }

  Widget _buildHeaderSection(String dateString) {
    final isDark = themeController.isDarkMode;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Dashboard',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: isDark ? Colors.white : navy,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Your schedule and check-in summary',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? const Color(0xFF94A3B8) : muted,
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 13,
                color: isDark ? gold : navy,
              ),
              const SizedBox(width: 6),
              Text(
                dateString,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? gold : navy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewSection() {
    final isDark = themeController.isDarkMode;

    return Row(
      children: [
        Expanded(
          child: _statTile(
            value: '${_todayEvents.length}',
            label: 'Today',
            icon: Icons.today_rounded,
            accent: const Color(0xFF2563EB),
            isDark: isDark,
            onTap: () => _showSummaryDetails('Today'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            value: '${_upcomingEvents.length}',
            label: 'Upcoming',
            icon: Icons.event_repeat_rounded,
            accent: const Color(0xFFD97706),
            isDark: isDark,
            onTap: () => _showSummaryDetails('Upcoming'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            value: '$_attendanceCount',
            label: 'Records',
            icon: Icons.verified_outlined,
            accent: const Color(0xFF059669),
            isDark: isDark,
            onTap: _openHistory,
          ),
        ),
      ],
    );
  }

  Widget _statTile({
    required String value,
    required String label,
    required IconData icon,
    required Color accent,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: _cardDecoration(isDark),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 16, color: accent),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : navy,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF334155),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEventsSectionHeader() {
    final isDark = themeController.isDarkMode;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 16,
              decoration: BoxDecoration(
                color: gold,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              "Today's Events",
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : navy,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
        if (_todayEvents.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${_todayEvents.length} Scheduled',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF059669),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUpcomingSection() {
    final isDark = themeController.isDarkMode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(
                    color: isDark ? gold : navy,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Upcoming Events',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : navy,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: _openCalendar,
              style: TextButton.styleFrom(
                foregroundColor: isDark ? gold : navy,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(50, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.calendar_month_rounded, size: 15),
              label: const Text(
                'Calendar',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final event in _upcomingEvents.take(3)) ...[
          _buildEventCard(event),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildEventCard(EventItem event, {bool today = false}) {
    final isDark = themeController.isDarkMode;

    final checkpoints = _getEventCheckpoints(event);
    final morningCheckpoints = checkpoints
        .where((c) => c.checkpointKey.startsWith('morning'))
        .toList();
    final afternoonCheckpoints = checkpoints
        .where((c) => c.checkpointKey.startsWith('afternoon'))
        .toList();
    final hasSplitSessions =
        morningCheckpoints.isNotEmpty && afternoonCheckpoints.isNotEmpty;

    final count = _getAttendanceCountForEvent(event);
    final total = _getTotalCheckpointsForEvent(event);
    final isCompleted = count >= total;
    final hasPartial = count > 0 && !isCompleted;

    final activeCheckpoint =
        today ? _getActiveCheckpointForEvent(event) : null;
    final activeSession = today ? _getActiveSessionForEvent(event) : null;
    final isLiveNow = !isCompleted && activeSession != null;

    final String statusLabel = isCompleted
        ? 'Completed'
        : (activeCheckpoint != null
            ? '${activeCheckpoint.shortLabel} Open'
            : (activeSession == AttendanceSessionType.timeOut
                ? 'Time-Out Open'
                : (activeSession == AttendanceSessionType.timeIn
                    ? 'Time-In Open'
                    : (hasPartial ? '$count/$total Recorded' : '$count/$total'))));

    final Color statusBg = isCompleted
        ? (isDark ? const Color(0xFF064E3B) : const Color(0xFFDCFCE7))
        : (isLiveNow
            ? (isDark ? const Color(0xFF422006) : const Color(0xFFFEF3C7))
            : (hasPartial
                ? (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7))
                : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9))));

    final Color statusFg = isCompleted
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF15803D))
        : (isLiveNow
            ? (isDark ? gold : const Color(0xFFB45309))
            : (hasPartial
                ? (isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E))
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569))));

    final Color cardBorder = isCompleted
        ? (isDark ? const Color(0xFF065F46) : const Color(0xFF86EFAC))
        : (isLiveNow
            ? gold
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)));

    final bool hasVenue =
        event.venue.isNotEmpty && event.venue != 'Unspecified Venue';

    return Container(
      decoration: _cardDecoration(isDark, borderColor: cardBorder),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showEventDetailModal(event),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!today && event.date != null) ...[
                  _dateBadge(event.date!, isDark),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title, Venue subtitle, and Status Pill
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  event.name,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                    color: isDark ? Colors.white : navy,
                                  ),
                                ),
                                if (hasVenue) ...[
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.place_outlined,
                                        size: 13,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : muted,
                                      ),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          event.venue,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : muted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isLiveNow) ...[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF16A34A),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: statusFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Compact 2-Column Schedule Grid
                      if (hasSplitSessions)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildCardSessionBox(
                                title: 'MORNING',
                                items: morningCheckpoints,
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildCardSessionBox(
                                title: 'AFTERNOON',
                                items: afternoonCheckpoints,
                                isDark: isDark,
                              ),
                            ),
                          ],
                        )
                      else if (checkpoints.isNotEmpty)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (int i = 0; i < checkpoints.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Expanded(
                                child: _buildCardSingleCheckpointBox(
                                  title: checkpoints[i].sessionType ==
                                          AttendanceSessionType.timeIn
                                      ? 'TIME-IN'
                                      : 'TIME-OUT',
                                  windowText: checkpoints[i].windowText,
                                  isRecorded: checkpoints[i].isRecorded,
                                  isDark: isDark,
                                ),
                              ),
                            ],
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: _buildCardSingleCheckpointBox(
                                title: 'TIME-IN',
                                windowText: _getTimeInWindow(event),
                                isRecorded: _hasTimeInForEvent(event),
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildCardSingleCheckpointBox(
                                title: 'TIME-OUT',
                                windowText: _getTimeOutWindow(event),
                                isRecorded: _hasTimeOutForEvent(event),
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardSessionBox({
    required String title,
    required List<_EventCheckpointInfo> items,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: isDark ? const Color(0xFF94A3B8) : muted,
            ),
          ),
          const SizedBox(height: 6),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  items[i].isRecorded
                      ? Icons.check_circle_rounded
                      : Icons.circle,
                  size: items[i].isRecorded ? 12 : 6,
                  color: items[i].isRecorded
                      ? const Color(0xFF16A34A)
                      : (items[i].sessionType == AttendanceSessionType.timeIn
                          ? const Color(0xFF10B981)
                          : const Color(0xFF94A3B8)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    items[i].windowText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFF1E293B),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCardSingleCheckpointBox({
    required String title,
    required String windowText,
    required bool isRecorded,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: isDark ? const Color(0xFF94A3B8) : muted,
                ),
              ),
              if (isRecorded) ...[
                const Spacer(),
                const Icon(
                  Icons.check_circle_rounded,
                  size: 12,
                  color: Color(0xFF16A34A),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            windowText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color:
                  isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateBadge(DateTime date, bool isDark) {
    final month = DateFormat('MMM').format(date).toUpperCase();
    final day = DateFormat('d').format(date);

    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFDBEAFE),
        ),
      ),
      child: Column(
        children: [
          Text(
            month,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: isDark ? gold : const Color(0xFF2563EB),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            day,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingOfflineCard() {
    final syncing = _syncingOffline;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gold.withValues(alpha: 0.65)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(9),
            ),
            child: syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: navy,
                    ),
                  )
                : const Icon(
                    Icons.cloud_sync_rounded,
                    color: navy,
                    size: 20,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  syncing
                      ? 'Syncing offline attendance'
                      : 'Pending offline attendance',
                  style: const TextStyle(
                    color: navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  syncing
                      ? 'Uploading saved records to server...'
                      : '$_pendingOfflineCount record${_pendingOfflineCount == 1 ? '' : 's'} queued for upload.',
                  style: const TextStyle(
                    color: Color(0xFF786200),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          if (!syncing)
            IconButton(
              tooltip: 'Sync now',
              onPressed: () => _loadDashboard(showMainLoader: false),
              icon: const Icon(Icons.sync_rounded, color: navy, size: 20),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyEventsWidget() {
    final isDark = themeController.isDarkMode;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: _cardDecoration(isDark),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: (isDark ? gold : navy).withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.event_available_rounded,
              size: 24,
              color: isDark ? gold : navy,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No events scheduled for today.',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pull down to refresh or check upcoming events below.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorWidget() {
    final isDark = themeController.isDarkMode;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(isDark),
      child: Column(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.redAccent,
            size: 30,
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? 'Unable to load events.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.white70 : muted,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => _loadDashboard(showMainLoader: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? gold : navy,
              foregroundColor: isDark ? navy : Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Try Again',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}