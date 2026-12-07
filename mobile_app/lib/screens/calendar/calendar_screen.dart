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

enum _DayStatus {
  none,
  upcoming,
  inProgress,
  attended,
  missed,
}

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);
  static const Color muted = Color(0xFF64748B);

  static const Color attendedColor = Color(0xFF10B981);
  static const Color partialColor = Color(0xFFF59E0B);
  static const Color missedColor = Color(0xFFEF4444);
  static const Color upcomingColor = Color(0xFF4F46E5);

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

  _DayStatus _statusForDate(DateTime date) {
    final events = _eventsOn(date);
    if (events.isEmpty) return _DayStatus.none;

    if (events.every(_isEventFullyAttended)) {
      return _DayStatus.attended;
    }

    final hasPartial = events.any(_isEventPartiallyAttended);
    final hasFullAndMissing = events.any(_isEventFullyAttended) &&
        events.any((e) => _getRecordsForEvent(e).isEmpty);
    if (hasPartial || hasFullAndMissing) {
      return _DayStatus.inProgress;
    }

    final now = DateTime.now();
    final allMissed = events.every(
      (event) => !_isEventFullyAttended(event) && _eventHasEnded(event, now),
    );
    if (allMissed) {
      return _DayStatus.missed;
    }

    return _DayStatus.upcoming;
  }

  bool _eventHasEnded(EventItem event, DateTime now) {
    final eventDate = event.date;
    if (eventDate == null) return false;

    final day = DateTime(eventDate.year, eventDate.month, eventDate.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) return true;
    if (!day.isAtSameMomentAs(today)) return false;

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

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _selectedDate = DateTime(now.year, now.month, now.day);
      _displayedMonth = DateTime(now.year, now.month);
    });
  }

  void _selectDate(DateTime date) {
    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
    });
  }

  void _showEventDetailsModal(EventItem event) {
    final isDark = themeController.isDarkMode;
    final now = DateTime.now();

    final bool isFullyAttended = _isEventFullyAttended(event);
    final bool isPartial = _isEventPartiallyAttended(event);
    final bool hasEnded = _eventHasEnded(event, now);
    final bool hasGeofence = event.geofenceEnabled;
    final int recordsCount = _getRecordsForEvent(event).length;

    final String statusLabel;
    final Color badgeBg;
    final Color badgeText;

    if (isFullyAttended) {
      statusLabel = 'ATTENDED • $recordsCount/2';
      badgeBg = isDark ? const Color(0xFF064E3B) : const Color(0xFFDCFCE7);
      badgeText = isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D);
    } else if (isPartial) {
      statusLabel = 'IN PROGRESS • $recordsCount/2';
      badgeBg = isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7);
      badgeText = isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309);
    } else if (hasEnded) {
      statusLabel = 'MISSED • $recordsCount/2';
      badgeBg = isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2);
      badgeText = isDark ? const Color(0xFFFECACA) : const Color(0xFFB91C1C);
    } else {
      statusLabel = 'UPCOMING • $recordsCount/2';
      badgeBg = isDark ? const Color(0xFF312E81) : const Color(0xFFE0E7FF);
      badgeText = isDark ? const Color(0xFFC7D2FE) : const Color(0xFF4338CA);
    }

    final eventDateText =
        DateFormat('EEEE, MMMM d, yyyy').format(event.date ?? _selectedDate);

    final surfaceColor =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final subTextColor = isDark ? const Color(0xFF94A3B8) : muted;

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext ctx) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          elevation: 12,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                          color: badgeText,
                        ),
                      ),
                    ),
                    const Spacer(),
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
                const SizedBox(height: 14),
                Text(
                  eventDateText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: subTextColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  event.name,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    height: 1.25,
                    color: isDark ? Colors.white : navy,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _buildCompactDetailColumn(
                                icon: Icons.login_rounded,
                                label: 'Time-In',
                                value: _getTimeInWindow(event),
                                isDark: isDark,
                              ),
                            ),
                            VerticalDivider(
                              width: 20,
                              thickness: 1,
                              color: borderColor,
                            ),
                            Expanded(
                              child: _buildCompactDetailColumn(
                                icon: Icons.logout_rounded,
                                label: 'Time-Out',
                                value: _getTimeOutWindow(event),
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1, color: borderColor),
                      ),
                      _buildCompactDetailRow(
                        icon: Icons.location_on_outlined,
                        label: 'Venue',
                        value:
                            event.venue.isEmpty ? 'Main Campus' : event.venue,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 10),
                      _buildCompactDetailRow(
                        icon: Icons.my_location_rounded,
                        label: 'Geofence',
                        value: hasGeofence
                            ? 'Active (${event.geofenceRadius.round()}m radius)'
                            : 'Disabled (Any location)',
                        valueColor: hasGeofence
                            ? (isDark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF15803D))
                            : null,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
                if (event.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Description',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      color: subTextColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    event.description.trim(),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155),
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
                      'Done',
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
        );
      },
    );
  }

  Widget _buildCompactDetailColumn({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 13.5,
              color: isDark ? gold : navy,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFF94A3B8) : muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : navy,
          ),
        ),
      ],
    );
  }

  Widget _buildCompactDetailRow({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(
            icon,
            size: 15,
            color: isDark ? gold : navy,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF94A3B8) : muted,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: valueColor ?? (isDark ? Colors.white : navy),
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
                _buildSectionHeader(isDark),
                const SizedBox(height: 14),
                _buildCalendar(isDark),
                const SizedBox(height: 20),
                _buildSelectedDateHeader(isDark),
                const SizedBox(height: 12),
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

  Widget _buildSectionHeader(bool isDark) {
    final now = DateTime.now();
    final isViewingToday = _sameDay(_selectedDate, now) &&
        _displayedMonth.year == now.year &&
        _displayedMonth.month == now.month;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 33),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 4.5,
                height: 20,
                decoration: BoxDecoration(
                  color: gold,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Calendar',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: isDark ? Colors.white : navy,
                ),
              ),
            ],
          ),
          if (!isViewingToday)
            InkWell(
              onTap: _jumpToToday,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Text(
                  'Today',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark ? gold : navy,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedDateHeader(bool isDark) {
    final count = _selectedEvents.length;

    return Row(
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
        if (!_loading && _error == null && count > 0)
          Text(
            '$count ${count == 1 ? 'event' : 'events'}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFF94A3B8) : muted,
            ),
          ),
      ],
    );
  }

  Widget _buildCalendar(bool isDark) {
    final firstDay = DateTime(_displayedMonth.year, _displayedMonth.month, 1);
    final lastDay =
        DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0);
    final leadingDays = firstDay.weekday % 7;
    final totalCells = leadingDays + lastDay.day;
    final rows = (totalCells / 7).ceil();
    final dividerColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: _cardDecoration(isDark),
      child: Column(
        children: [
          Row(
            children: [
              _MonthNavButton(
                icon: Icons.chevron_left_rounded,
                onTap: _previousMonth,
                isDark: isDark,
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
              _MonthNavButton(
                icon: Icons.chevron_right_rounded,
                onTap: _nextMonth,
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 12),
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: List.generate(7, (column) {
                  final cell = row * 7 + column;
                  final day = cell - leadingDays + 1;

                  if (day < 1 || day > lastDay.day) {
                    return const Expanded(child: SizedBox(height: 44));
                  }

                  final date = DateTime(
                    _displayedMonth.year,
                    _displayedMonth.month,
                    day,
                  );
                  return Expanded(child: _buildDay(date, isDark));
                }),
              ),
            ),
          const SizedBox(height: 10),
          Divider(height: 1, color: dividerColor),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 6,
              children: const [
                _DotLegendItem(color: attendedColor, label: 'Attended'),
                _DotLegendItem(color: partialColor, label: 'In Progress'),
                _DotLegendItem(color: missedColor, label: 'Missed'),
                _DotLegendItem(color: upcomingColor, label: 'Upcoming'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _dotColorForStatus(_DayStatus status, bool isDark) {
    switch (status) {
      case _DayStatus.attended:
        return isDark ? const Color(0xFF4ADE80) : attendedColor;
      case _DayStatus.inProgress:
        return isDark ? const Color(0xFFFBBF24) : partialColor;
      case _DayStatus.missed:
        return isDark ? const Color(0xFFF87171) : missedColor;
      case _DayStatus.upcoming:
        return isDark ? const Color(0xFF818CF8) : upcomingColor;
      case _DayStatus.none:
        return Colors.transparent;
    }
  }

  Widget _buildDay(DateTime date, bool isDark) {
    final selected = _sameDay(date, _selectedDate);
    final today = _sameDay(date, DateTime.now());
    final status = _statusForDate(date);
    final hasIndicator = status != _DayStatus.none;

    final Color bgColor;
    if (selected) {
      bgColor = isDark ? gold : navy;
    } else if (today) {
      bgColor = isDark
          ? gold.withValues(alpha: 0.14)
          : navy.withValues(alpha: 0.08);
    } else {
      bgColor = Colors.transparent;
    }

    final Color textColor;
    if (selected) {
      textColor = isDark ? navy : Colors.white;
    } else if (today) {
      textColor = isDark ? gold : navy;
    } else {
      textColor = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
    }

    final Color dotColor = selected
        ? (isDark ? navy : gold)
        : _dotColorForStatus(status, isDark);

    return InkWell(
      onTap: () => _selectDate(date),
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 44,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 38,
            height: 40,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(11),
              border: today && !selected
                  ? Border.all(
                      color: isDark
                          ? gold.withValues(alpha: 0.65)
                          : navy.withValues(alpha: 0.35),
                      width: 1.2,
                    )
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontWeight:
                        (selected || today) ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: hasIndicator ? dotColor : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEventCard(EventItem event) {
    final isDark = themeController.isDarkMode;
    final now = DateTime.now();

    final fullyAttended = _isEventFullyAttended(event);
    final partiallyAttended = _isEventPartiallyAttended(event);
    final hasEnded = _eventHasEnded(event, now);
    final recordsCount = _getRecordsForEvent(event).length;

    final Color statusColor;
    final String statusLabel;

    if (fullyAttended) {
      statusColor = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
      statusLabel = 'Attended';
    } else if (partiallyAttended) {
      statusColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
      statusLabel = 'In Progress';
    } else if (hasEnded) {
      statusColor = isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
      statusLabel = 'Missed';
    } else {
      statusColor = isDark ? const Color(0xFF818CF8) : upcomingColor;
      statusLabel = 'Upcoming';
    }

    final surfaceColor =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final innerBorderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final subTextColor = isDark ? const Color(0xFF94A3B8) : muted;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _cardDecoration(isDark),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _showEventDetailsModal(event),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          letterSpacing: -0.2,
                          color: isDark ? Colors.white : navy,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$statusLabel ($recordsCount/2)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 13.5,
                      color: subTextColor,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        event.venue.isEmpty ? 'Main Campus' : event.venue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: subTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: innerBorderColor),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildTimeSlot(
                            icon: Icons.login_rounded,
                            label: 'Time-In',
                            value: _getTimeInWindow(event),
                            isDark: isDark,
                          ),
                        ),
                        VerticalDivider(
                          width: 20,
                          thickness: 1,
                          color: innerBorderColor,
                        ),
                        Expanded(
                          child: _buildTimeSlot(
                            icon: Icons.logout_rounded,
                            label: 'Time-Out',
                            value: _getTimeOutWindow(event),
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimeSlot({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 13,
              color: isDark ? gold : navy,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFF94A3B8) : muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty() {
    final isDark = themeController.isDarkMode;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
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
            'No events scheduled',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Select a marked date on the calendar or pull down to refresh.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? const Color(0xFF94A3B8) : muted,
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

class _MonthNavButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isDark;

  const _MonthNavButton({
    required this.icon,
    required this.onTap,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Icon(
          icon,
          size: 19,
          color: isDark ? Colors.white : const Color(0xFF080878),
        ),
      ),
    );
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
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _DotLegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _DotLegendItem({
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = themeController.isDarkMode;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}