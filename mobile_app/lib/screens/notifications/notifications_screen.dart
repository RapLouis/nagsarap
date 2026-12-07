import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../main.dart';
import '../../models/notification_item.dart';
import '../../services/notification_service.dart';
import '../../widgets/main_app_header.dart';
import '../../widgets/main_bottom_navigation.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);
  static const Color muted = Color(0xFF64748B);

  bool _loading = true;
  bool _markingAll = false;
  String? _error;

  List<NotificationItem> _notifications = const [];
  bool _showUnreadOnly = false;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  int get _unreadCount => _notifications.where((n) => !n.isRead).length;

  Future<void> _loadNotifications() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final result = await NotificationService.instance.getNotifications();
    if (!mounted) return;

    setState(() {
      _loading = false;
      if (result.success) {
        final sortedList = List<NotificationItem>.from(result.notifications);
        sortedList.sort((a, b) {
          final first = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final second = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return second.compareTo(first);
        });

        _notifications = sortedList;
        _error = null;
      } else {
        _notifications = const [];
        _error = result.message;
      }
    });
  }

  Future<void> _markRead(NotificationItem notification) async {
    if (!notification.isRead) {
      setState(() {
        _notifications = _notifications.map((item) {
          if (item.id == notification.id) {
            return item.copyWith(isRead: true, readAt: DateTime.now());
          }
          return item;
        }).toList();
      });

      await NotificationService.instance.markAsRead(notification.id);
    }

    if (!mounted) return;
    _showCenteredNotificationModal(notification);
  }

  Future<void> _markAllRead() async {
    if (_markingAll || _unreadCount == 0) return;
    setState(() => _markingAll = true);

    final now = DateTime.now();

    setState(() {
      _notifications = _notifications.map((item) {
        return item.copyWith(isRead: true, readAt: now);
      }).toList();
    });

    final result = await NotificationService.instance.markAllAsRead();
    if (!mounted) return;

    setState(() => _markingAll = false);

    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    }
  }

  BoxDecoration _cardDecoration(
    bool isDark, {
    Color? borderColor,
    double borderWidth = 1.0,
  }) {
    return BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: borderColor ??
            (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        width: borderWidth,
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

  void _showCenteredNotificationModal(NotificationItem notification) {
    final isDark = themeController.isDarkMode;
    final parsed = _parseNotificationDetails(notification);

    final dateStr = notification.createdAt == null
        ? 'Recent'
        : DateFormat('MMMM d, yyyy • h:mm a')
            .format(notification.createdAt!.toLocal());

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext ctx) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          elevation: 12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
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
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark ? parsed.badgeBgDark : parsed.badgeBgLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        parsed.badgeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                          color: isDark
                              ? parsed.badgeTextDark
                              : parsed.badgeTextColor,
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => Navigator.pop(ctx),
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
                Divider(
                  height: 1,
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                const SizedBox(height: 14),
                Text(
                  dateStr,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? const Color(0xFF94A3B8) : muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  notification.title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : navy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  notification.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: isDark
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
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
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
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
            onLogoTap: _loadNotifications,
            busy: _loading,
          ),
          body: RefreshIndicator(
            color: gold,
            onRefresh: _loadNotifications,
            child: _buildBody(isDark),
          ),
          bottomNavigationBar: MainBottomNavigation(
            currentIndex: 1,
            notificationBadge: _unreadCount,
          ),
        );
      },
    );
  }

  Widget _buildBody(bool isDark) {
    if (_loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 180),
          Center(child: CircularProgressIndicator(color: gold)),
        ],
      );
    }

    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [const SizedBox(height: 100), _buildErrorCard(isDark)],
      );
    }

    final filtered = _showUnreadOnly
        ? _notifications.where((item) => !item.isRead).toList()
        : _notifications;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        _buildSectionHeader(isDark),
        const SizedBox(height: 14),
        _buildSegmentedFilter(isDark),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          _buildEmptyState(isDark)
        else
          ..._buildNotificationList(filtered, isDark),
      ],
    );
  }

  Widget _buildSectionHeader(bool isDark) {
    return Row(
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
              'Notifications',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: isDark ? Colors.white : navy,
              ),
            ),
          ],
        ),
        if (_unreadCount > 0)
          TextButton(
            onPressed: _markingAll ? null : _markAllRead,
            style: TextButton.styleFrom(
              foregroundColor: isDark ? gold : navy,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(50, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: _markingAll
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: isDark ? gold : navy,
                    ),
                  )
                : const Text(
                    'Mark all read',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _buildSegmentedFilter(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _showUnreadOnly = false),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: !_showUnreadOnly
                      ? (isDark ? gold : navy)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'All (${_notifications.length})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: !_showUnreadOnly
                        ? (isDark ? navy : Colors.white)
                        : (isDark ? const Color(0xFF94A3B8) : muted),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _showUnreadOnly = true),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _showUnreadOnly
                      ? (isDark ? gold : navy)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Unread ($_unreadCount)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _showUnreadOnly
                        ? (isDark ? navy : Colors.white)
                        : (isDark ? const Color(0xFF94A3B8) : muted),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildNotificationList(
    List<NotificationItem> notifications,
    bool isDark,
  ) {
    final widgets = <Widget>[];
    String? currentDay;

    for (final notification in notifications) {
      final day = notification.createdAt == null
          ? 'Recent'
          : DateFormat('EEEE, MMMM d')
              .format(notification.createdAt!.toLocal());

      if (day != currentDay) {
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 12));
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              day.toUpperCase(),
              style: TextStyle(
                color: isDark ? const Color(0xFF94A3B8) : muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
              ),
            ),
          ),
        );
        currentDay = day;
      }

      widgets.add(_buildCleanCard(notification, isDark));
      widgets.add(const SizedBox(height: 10));
    }

    return widgets;
  }

  Widget _buildCleanCard(NotificationItem notification, bool isDark) {
    final parsed = _parseNotificationDetails(notification);

    return Container(
      decoration: _cardDecoration(
        isDark,
        borderColor: notification.isRead
            ? null
            : parsed.borderColor.withValues(alpha: 0.5),
        borderWidth: notification.isRead ? 1.0 : 1.2,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _markRead(notification),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark ? parsed.badgeBgDark : parsed.badgeBgLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        parsed.badgeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          color: isDark
                              ? parsed.badgeTextDark
                              : parsed.badgeTextColor,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (notification.createdAt != null)
                      Text(
                        DateFormat('h:mm a')
                            .format(notification.createdAt!.toLocal()),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark ? const Color(0xFF94A3B8) : muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (!notification.isRead) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: parsed.borderColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  notification.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : navy,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  notification.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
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
              Icons.notifications_none_rounded,
              size: 24,
              color: isDark ? gold : navy,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'All caught up',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'You have no unread updates to review.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(bool isDark) {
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
            _error ?? 'Failed to load notifications.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : muted,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _loadNotifications,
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
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  _ParsedNotification _parseNotificationDetails(NotificationItem notification) {
    final title = notification.title.trim().toLowerCase();
    final message = notification.message.trim().toLowerCase();
    final type = notification.type.trim().toLowerCase();
    final combined = '$title $message $type';

    if (type.contains('missed') ||
        type.contains('absent') ||
        combined.contains('missed attendance') ||
        combined.contains('did not attend') ||
        type.contains('error') ||
        type.contains('fail') ||
        combined.contains('error') ||
        combined.contains('failed') ||
        combined.contains('absent')) {
      return const _ParsedNotification(
        badgeLabel: 'MISSED ATTENDANCE',
        badgeTextColor: Color(0xFFB91C1C),
        badgeBgLight: Color(0xFFFEE2E2),
        borderColor: Color(0xFFEF4444),
        badgeBgDark: Color(0xFF7F1D1D),
        badgeTextDark: Color(0xFFFECACA),
      );
    }

    if (type.contains('event_created') ||
        combined.contains('new event') ||
        combined.contains('created a new event') ||
        combined.contains('event scheduled')) {
      return const _ParsedNotification(
        badgeLabel: 'NEW EVENT',
        badgeTextColor: Color(0xFF4338CA),
        badgeBgLight: Color(0xFFE0E7FF),
        borderColor: Color(0xFF6366F1),
        badgeBgDark: Color(0xFF312E81),
        badgeTextDark: Color(0xFFC7D2FE),
      );
    }

    if (type.contains('event_updated') ||
        combined.contains('event updated') ||
        combined.contains('rescheduled') ||
        combined.contains('updated event') ||
        combined.contains('admin updated')) {
      return const _ParsedNotification(
        badgeLabel: 'EVENT UPDATED',
        badgeTextColor: Color(0xFFC2410C),
        badgeBgLight: Color(0xFFFFEDD5),
        borderColor: Color(0xFFF97316),
        badgeBgDark: Color(0xFF7C2D12),
        badgeTextDark: Color(0xFFFDBA74),
      );
    }

    if (type.contains('sanction') ||
        combined.contains('sanction') ||
        combined.contains('warning') ||
        combined.contains('penalty')) {
      return const _ParsedNotification(
        badgeLabel: 'SANCTION NOTICE',
        badgeTextColor: Color(0xFFBE123C),
        badgeBgLight: Color(0xFFFFE4E6),
        borderColor: Color(0xFFF43F5E),
        badgeBgDark: Color(0xFF881337),
        badgeTextDark: Color(0xFFFDA4AF),
      );
    }

    return const _ParsedNotification(
      badgeLabel: 'ATTENDANCE SUCCESS',
      badgeTextColor: Color(0xFF15803D),
      badgeBgLight: Color(0xFFDCFCE7),
      borderColor: Color(0xFF22C55E),
      badgeBgDark: Color(0xFF064E3B),
      badgeTextDark: Color(0xFF86EFAC),
    );
  }
}

class _ParsedNotification {
  final String badgeLabel;
  final Color badgeTextColor;
  final Color badgeBgLight;
  final Color borderColor;
  final Color badgeBgDark;
  final Color badgeTextDark;

  const _ParsedNotification({
    required this.badgeLabel,
    required this.badgeTextColor,
    required this.badgeBgLight,
    required this.borderColor,
    required this.badgeBgDark,
    required this.badgeTextDark,
  });
}