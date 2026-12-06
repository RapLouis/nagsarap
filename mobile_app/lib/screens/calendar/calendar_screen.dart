import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../main.dart';
import '../../models/attendance_history_item.dart';
import '../../models/event_item.dart';
import '../../services/attendance_history_service.dart';
import '../../services/event_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/main_app_header.dart';
import '../../widgets/main_bottom_navigation.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);
  static const Color muted = Color(0xFF64748B);

  static const Color eventColor = Color(0xFFD97706);
  static const Color partialColor = Color(0xFFF59E0B);
  static const Color attendedColor = Color(0xFF10B981);
  static const Color missedColor = Color(0xFFEF4444);

  bool _loading = true;
  String? _error;

  List<EventItem> _events = const [];
  List<AttendanceHistoryItem> _attendanceRecords = const [];
  int _unreadCount = 0;

  late DateTime _selectedDate;
  late DateTime _displayedMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _displayedMonth = DateTime(now.year, now.month);
    _loadCalendar();
  }

  Future<void> _loadCalendar() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final results = await Future.wait([
        EventService.instance.getEvents(),
        AttendanceHistoryService.instance.getHistory(),
        NotificationService.instance.getNotifications(),
      ]);

      final eventResult = results[0] as EventResult;
      final historyResult = results[1] as AttendanceHistoryResult;
      final notificationResult = results[2] as NotificationResult;

      if (!mounted) return;

      if (!eventResult.success) {
        setState(() {
          _loading = false;
          _events = const [];
          _attendanceRecords =
              historyResult.success ? historyResult.records : const [];
          if (notificationResult.success) {
            _unreadCount = notificationResult.unreadCount;
          }
          _error = eventResult.message;
        });
        return;
      }

      setState(() {
        _loading = false;
        _events = eventResult.events;
        _attendanceRecords =
            historyResult.success ? historyResult.records : const [];
        if (notificationResult.success) {
          _unreadCount = notificationResult.unreadCount;
        }
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load Smart Attendance System calendar data.';
      });
    }
  }

  List<EventItem> get _selectedEvents {
    final events = _events.where((event) {
      final date = event.date;
      if (date == null) return false;
      return _sameDay(date, _selectedDate);
    }).toList();

    events.sort((a, b) => a.startTime.compareTo(b.startTime));
    return events;
  }

  List<EventItem> _eventsOn(DateTime date) {
    return _events.where((event) {
      final eventDate = event.date;
      if (eventDate == null) return false;
      return _sameDay(eventDate, date);
    }).toList();
  }

  bool _hasEvent(DateTime date) => _eventsOn(date).isNotEmpty;

  List<AttendanceHistoryItem> _getRecordsForEvent(EventItem event) {
    final eventId = event.id;
    if (eventId != null) {
      final records = _attendanceRecords
          .where((record) => record.eventId == eventId)
          .toList();
      if (records.isNotEmpty) return records;
    }

    final eventName = event.name.trim().toLowerCase();
    if (eventName.isEmpty) return const [];
    return _attendanceRecords
        .where(
          (record) => record.eventName.trim().toLowerCase() == eventName,
        )
        .toList();
  }

  bool _isEventFullyAttended(EventItem event) {
    final records = _getRecordsForEvent(event);
    if (records.isEmpty) return false;

    bool hasTimeIn = false;
    bool hasTimeOut = false;

    for (final record in records) {
      final type = record.sessionType.toLowerCase().trim();
      if (type == 'time_in' || type == 'in') {
        hasTimeIn = true;
      } else if (type == 'time_out' || type == 'out') {
        hasTimeOut = true;
      }
    }

    return hasTimeIn && hasTimeOut;
  }

  bool _isEventPartiallyAttended(EventItem event) {
    final records = _getRecordsForEvent(event);
    if (records.isEmpty) return false;
    if (_isEventFullyAttended(event)) return false;
    return true;
  }

  bool _allEventsAttendedOn(DateTime date) {
    final events = _eventsOn(date);
    if (events.isEmpty) return false;
    return events.every(_isEventFullyAttended);
  }

  bool _hasPartiallyAttendedEventOn(DateTime date) {
    final events = _eventsOn(date);
    if (events.isEmpty) return false;

    bool hasPartial = events.any(_isEventPartiallyAttended);
    bool hasFullAndMissing = events.any(_isEventFullyAttended) &&
        events.any((e) => _getRecordsForEvent(e).isEmpty);

    return hasPartial || hasFullAndMissing;
  }

  bool _hasMissedEventOn(DateTime date) {
    final events = _eventsOn(date);
    if (events.isEmpty) return false;
    final now = DateTime.now();

    return events.every((event) {
      if (_isEventFullyAttended(event)) return false;
      return _eventHasEnded(event, now);
    });
  }

  bool _eventHasEnded(EventItem event, DateTime now) {
    final eventDate = event.date;
    if (eventDate == null) return false;

    final day = DateTime(eventDate.year, eventDate.month, eventDate.day);
    if (day.isBefore(DateTime(now.year, now.month, now.day))) return true;
    if (!day.isAtSameMomentAs(DateTime(now.year, now.month, now.day))) {
      return false;
    }

    final end = _parseEventTime(event.endTime);
    if (end == null) return false;
    return !end.isAfter(now);
  }

  DateTime? _parseEventTime(String value) {
    final clean = value.trim();
    if (clean.isEmpty) return null;

    const formats = ['HH:mm:ss', 'HH:mm', 'h:mm a', 'hh:mm a'];
    for (final format in formats) {
      try {
        final parsed = DateFormat(format, 'en_US').parseLoose(clean);
        final now = DateTime.now();
        return DateTime(
          now.year,
          now.month,
          now.day,
          parsed.hour,
          parsed.minute,
          parsed.second,
        );
      } catch (_) {}
    }
    return null;
  }

  String _getTimeInWindow(EventItem event) {
    final start = _parseEventTime(event.startTime);
    final end = _parseEventTime(event.endTime);

    if (start == null || end == null) {
      return event.startTime.isNotEmpty ? event.startTime : 'TBA';
    }

    final midpoint = start.add(end.difference(start) ~/ 2);
    final outFmt = DateFormat('h:mm a');
    return '${outFmt.format(start)} – ${outFmt.format(midpoint)}';
  }

  String _getTimeOutWindow(EventItem event) {
    final start = _parseEventTime(event.startTime);
    final end = _parseEventTime(event.endTime);

    if (start == null || end == null) {
      return event.endTime.isNotEmpty ? event.endTime : 'TBA';
    }

    final midpoint = start.add(end.difference(start) ~/ 2);
    final outFmt = DateFormat('h:mm a');
    return '${outFmt.format(midpoint)} – ${outFmt.format(end)}';
  }

  void _previousMonth() {
    setState(() {
      _displayedMonth =
          DateTime(_displayedMonth.year, _displayedMonth.month - 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _displayedMonth =
          DateTime(_displayedMonth.year, _displayedMonth.month + 1);
    });
  }

  void _selectDate(DateTime date) {
    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
    });
  }

  void _showEventDetailsModal(EventItem event) {
    final isDark = themeController.isDarkMode;

    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        final bool isFullyAttended = _isEventFullyAttended(event);
        final bool isPartial = _isEventPartiallyAttended(event);
        final bool hasGeofence = event.geofenceEnabled;
        final recordsCount = _getRecordsForEvent(event).length;

        final Color statusColor = isFullyAttended
            ? attendedColor
            : (isPartial ? partialColor : missedColor);

        final String statusLabel = isFullyAttended
            ? 'Fully Attended (2/2)'
            : (isPartial
                ? 'In Progress (1/2)'
                : 'Pending Attendance (0/2)');

        return Dialog(
          elevation: 12,
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 5,
                width: double.infinity,
                color: statusColor,
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            event.name,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: isDark ? Colors.white : navy,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => Navigator.of(ctx).pop(),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close_rounded,
                              color: isDark ? Colors.white70 : muted,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isFullyAttended
                                ? Icons.check_circle_rounded
                                : (isPartial
                                    ? Icons.timelapse_rounded
                                    : Icons.error_outline_rounded),
                            size: 14,
                            color: statusColor,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$statusLabel • Recorded $recordsCount/2',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Divider(
                      height: 1,
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                    const SizedBox(height: 16),
                    _buildModalDetailRow(
                      icon: Icons.login_rounded,
                      iconColor: gold,
                      title: 'Time-In Window',
                      subtitle: _getTimeInWindow(event),
                    ),
                    const SizedBox(height: 12),
                    _buildModalDetailRow(
                      icon: Icons.logout_rounded,
                      iconColor: gold,
                      title: 'Time-Out Window',
                      subtitle: _getTimeOutWindow(event),
                    ),
                    const SizedBox(height: 12),
                    _buildModalDetailRow(
                      icon: Icons.location_on_rounded,
                      iconColor: isDark ? gold : navy,
                      title: 'Venue Location',
                      subtitle:
                          event.venue.isEmpty ? 'Main Campus' : event.venue,
                    ),
                    const SizedBox(height: 12),
                    _buildModalDetailRow(
                      icon: Icons.radar_rounded,
                      iconColor: hasGeofence ? attendedColor : muted,
                      title: 'Geofence Requirement',
                      subtitle: hasGeofence
                          ? 'Active (${event.geofenceRadius.round()}m radius enforced)'
                          : 'Disabled (Any location allowed)',
                    ),
                    if (event.description.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Description',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              event.description,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? const Color(0xFFE2E8F0)
                                    : const Color(0xFF1E293B),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark ? gold : navy,
                          foregroundColor: isDark ? navy : Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        child: const Text(
                          'Close',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildModalDetailRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    final isDark = themeController.isDarkMode;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? const Color(0xFF94A3B8) : muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : navy,
                ),
              ),
            ],
          ),
        ),
      ],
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final isDark = themeController.isDarkMode;

        return Scaffold(
          backgroundColor:
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF4F6FA),
          appBar: MainAppHeader(
            onLogoTap: _loadCalendar,
            busy: _loading,
          ),
          body: RefreshIndicator(
            color: gold,
            onRefresh: _loadCalendar,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
              children: [
                _buildCalendar(),
                const SizedBox(height: 12),
                _buildCompactLegend(),
                const SizedBox(height: 20),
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
                    Expanded(
                      child: Text(
                        DateFormat('EEEE, MMMM d, yyyy').format(_selectedDate),
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: isDark ? Colors.white : navy,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 70),
                    child: Center(child: CircularProgressIndicator(color: gold)),
                  )
                else if (_error != null)
                  _buildError()
                else if (_selectedEvents.isEmpty)
                  _buildEmpty()
                else
                  ..._selectedEvents.map(_buildEventCard),
              ],
            ),
          ),
          bottomNavigationBar: MainBottomNavigation(
            currentIndex: 2,
            notificationBadge: _unreadCount,
          ),
        );
      },
    );
  }

  Widget _buildCalendar() {
    final isDark = themeController.isDarkMode;
    final firstDay =
        DateTime(_displayedMonth.year, _displayedMonth.month, 1);
    final lastDay =
        DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0);
    final leadingDays = firstDay.weekday % 7;
    final totalCells = leadingDays + lastDay.day;
    final rows = (totalCells / 7).ceil();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      decoration: _cardDecoration(isDark),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: _previousMonth,
                icon: Icon(
                  Icons.chevron_left_rounded,
                  color: isDark ? Colors.white : navy,
                ),
              ),
              Expanded(
                child: Text(
                  DateFormat('MMMM yyyy').format(_displayedMonth),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isDark ? Colors.white : navy,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              IconButton(
                onPressed: _nextMonth,
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: isDark ? Colors.white : navy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Row(
            children: [
              _DayLabel('S'),
              _DayLabel('M'),
              _DayLabel('T'),
              _DayLabel('W'),
              _DayLabel('T'),
              _DayLabel('F'),
              _DayLabel('S'),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < rows; row++)
            Row(
              children: List.generate(7, (column) {
                final cell = row * 7 + column;
                final day = cell - leadingDays + 1;

                if (day < 1 || day > lastDay.day) {
                  return const Expanded(child: SizedBox(height: 46));
                }

                final date = DateTime(
                  _displayedMonth.year,
                  _displayedMonth.month,
                  day,
                );
                return Expanded(child: _buildDay(date));
              }),
            ),
        ],
      ),
    );
  }

  Widget _buildDay(DateTime date) {
    final isDark = themeController.isDarkMode;
    final selected = _sameDay(date, _selectedDate);
    final today = _sameDay(date, DateTime.now());
    final hasEvent = _hasEvent(date);

    final allAttended = _allEventsAttendedOn(date);
    final partialAttendance = _hasPartiallyAttendedEventOn(date);
    final missed = _hasMissedEventOn(date);

    double progress = 0.0;
    Color ringColor = Colors.transparent;

    if (allAttended) {
      progress = 1.0;
      ringColor = attendedColor;
    } else if (partialAttendance) {
      progress = 0.55;
      ringColor = partialColor;
    } else if (missed) {
      progress = 1.0;
      ringColor = missedColor;
    } else if (hasEvent) {
      progress = 0.25;
      ringColor = eventColor;
    }

    return InkWell(
      onTap: () => _selectDate(date),
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: 46,
        child: Center(
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (hasEvent || allAttended || partialAttendance || missed)
                CustomPaint(
                  size: const Size(38, 38),
                  painter: _CircularProgressRingPainter(
                    progress: progress,
                    color: ringColor,
                    strokeWidth: 3.5,
                  ),
                ),
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? (isDark ? gold : navy)
                      : (today
                          ? (isDark
                              ? gold.withValues(alpha: 0.2)
                              : navy.withValues(alpha: 0.1))
                          : Colors.transparent),
                  border: Border.all(
                    color: selected
                        ? (isDark ? navy : gold)
                        : (today
                            ? (isDark ? gold : navy)
                            : Colors.transparent),
                    width: selected ? 2 : (today ? 1.5 : 0),
                  ),
                ),
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    color: selected
                        ? (isDark ? navy : Colors.white)
                        : (today
                            ? (isDark ? gold : navy)
                            : (isDark
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF1E293B))),
                    fontSize: 12,
                    fontWeight: (selected || today)
                        ? FontWeight.w700
                        : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactLegend() {
    final isDark = themeController.isDarkMode;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: _cardDecoration(isDark),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _RingLegendItem(
            color: attendedColor,
            label: 'Fully Attended',
            progress: 1.0,
          ),
          _RingLegendItem(
            color: partialColor,
            label: 'In Progress',
            progress: 0.55,
          ),
          _RingLegendItem(
            color: missedColor,
            label: 'Missed',
            progress: 1.0,
          ),
        ],
      ),
    );
  }

  Widget _buildEventCard(EventItem event) {
    final isDark = themeController.isDarkMode;
    final fullyAttended = _isEventFullyAttended(event);
    final partiallyAttended = _isEventPartiallyAttended(event);
    final recordsCount = _getRecordsForEvent(event).length;

    final statusColor = fullyAttended
        ? attendedColor
        : (partiallyAttended ? partialColor : eventColor);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _cardDecoration(
        isDark,
        borderColor: statusColor.withValues(alpha: 0.35),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _showEventDetailsModal(event),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 4,
                  height: 70,
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              event.name,
                              style: TextStyle(
                                color: isDark ? Colors.white : navy,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Text(
                              '$recordsCount/2',
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.login_rounded,
                            color: isDark ? gold : navy,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'In: ${_getTimeInWindow(event)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF1E293B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.logout_rounded,
                            color: isDark ? gold : navy,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Out: ${_getTimeOutWindow(event)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF1E293B),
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

  Widget _buildEmpty() {
    final isDark = themeController.isDarkMode;

    return Container(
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
              Icons.event_busy_outlined,
              color: isDark ? gold : navy,
              size: 24,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No events scheduled for this date.',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Select another highlighted day or pull down to refresh.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: muted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    final isDark = themeController.isDarkMode;

    return Container(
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
            'Unable to load events',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _error ?? 'Please try again.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? Colors.white70 : muted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _loadCalendar,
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
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _sameDay(DateTime first, DateTime second) {
    return first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
  }
}

class _CircularProgressRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;

  _CircularProgressRingPainter({
    required this.progress,
    required this.color,
    this.strokeWidth = 3.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, trackPaint);

    final progressPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final sweepAngle = 2 * math.pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CircularProgressRingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

class _DayLabel extends StatelessWidget {
  final String text;

  const _DayLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final isDark = themeController.isDarkMode;

    return Expanded(
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _RingLegendItem extends StatelessWidget {
  final Color color;
  final String label;
  final double progress;

  const _RingLegendItem({
    required this.color,
    required this.label,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = themeController.isDarkMode;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(14, 14),
          painter: _CircularProgressRingPainter(
            progress: progress,
            color: color,
            strokeWidth: 2.5,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}