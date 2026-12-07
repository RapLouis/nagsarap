import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../main.dart';
import '../../models/sanction_item.dart';
import '../../services/notification_service.dart';
import '../../services/sanction_service.dart';
import '../../widgets/main_app_header.dart';
import '../../widgets/main_bottom_navigation.dart';

class SanctionsScreen extends StatefulWidget {
  const SanctionsScreen({super.key});

  @override
  State<SanctionsScreen> createState() => _SanctionsScreenState();
}

class _SanctionsScreenState extends State<SanctionsScreen> {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);
  static const Color muted = Color(0xFF64748B);
  static const double _defaultSlotFine = 12.50;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  bool _loading = true;
  bool _isSearching = false;
  String? _error;

  List<SanctionItem> _sanctions = const [];
  SanctionSummary _summary = const SanctionSummary();
  int _unreadCount = 0;
  String _selectedFilter = 'All';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadSanctions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _startSearch() {
    setState(() => _isSearching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _stopSearch() {
    setState(() {
      _isSearching = false;
      _searchQuery = '';
      _searchController.clear();
    });
  }

  Future<void> _loadSanctions() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final results = await Future.wait([
      SanctionService.instance.getSanctions(),
      NotificationService.instance.getNotifications(),
    ]);

    final result = results[0] as SanctionResult;
    final notificationResult = results[1] as NotificationResult;

    if (!mounted) return;

    setState(() {
      _loading = false;
      if (notificationResult.success) {
        _unreadCount = notificationResult.unreadCount;
      }
      if (result.success) {
        _sanctions = result.sanctions;
        _summary = result.summary;
        _error = null;
      } else {
        _sanctions = const [];
        _summary = const SanctionSummary();
        _error = result.message;
      }
    });
  }

  BoxDecoration _cardDecoration(bool isDark) {
    return BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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

  List<_EventSanctionGroup> _buildAllGroupedEvents() {
    final Map<String, List<SanctionItem>> groups = {};

    for (final item in _sanctions) {
      final eventName = _extractEventName(item.title);
      final date = item.eventDate ?? item.issuedAt;

      final dateKey = date == null
          ? 'unknown'
          : '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';

      final identity = item.eventId != null
          ? 'id:${item.eventId}|$dateKey'
          : 'manual:${item.id}|${eventName.toLowerCase()}|$dateKey';

      groups.putIfAbsent(identity, () => <SanctionItem>[]).add(item);
    }

    final List<_EventSanctionGroup> cards = [];

    for (final groupItems in groups.values) {
      final eventName = _extractEventName(groupItems.first.title);

      DateTime? eventDate;
      for (final item in groupItems) {
        final candidate = item.eventDate ?? item.issuedAt;
        if (candidate != null &&
            (eventDate == null || candidate.isAfter(eventDate))) {
          eventDate = candidate;
        }
      }

      final resolvedCount = groupItems.where((item) => item.isResolved).length;
      final isResolved = resolvedCount == groupItems.length;
      final isPartiallyResolved =
          resolvedCount > 0 && resolvedCount < groupItems.length;

      final Map<String, _MissedCheckpoint> checkpointMap = {};
      double totalFine = 0.0;
      int totalSlotCount = 0;
      double? uniformUnitFine;
      bool hasUniformUnitFine = true;

      for (final item in groupItems) {
        final itemCheckpoints = _resolveCheckpoints(item);
        for (final cp in itemCheckpoints) {
          checkpointMap[cp.label] = cp;
        }

        final parsedAmount = _extractFineAmount(item);
        final unitFine = parsedAmount ?? _defaultSlotFine;
        final slotMultiplier =
            (item.missedPeriod == 'both' && itemCheckpoints.length > 1)
                ? itemCheckpoints.length
                : 1;

        totalSlotCount += slotMultiplier;
        totalFine += unitFine * slotMultiplier;

        if (uniformUnitFine == null) {
          uniformUnitFine = unitFine;
        } else if ((uniformUnitFine - unitFine).abs() > 0.001) {
          hasUniformUnitFine = false;
        }
      }

      final sortedCheckpoints = checkpointMap.values.toList()
        ..sort((a, b) => a.order.compareTo(b.order));

      final notes = groupItems
          .map((e) => (e.consequence ?? e.reason).trim())
          .where((text) {
            if (text.isEmpty) return false;
            final lower = text.toLowerCase();
            if (lower == eventName.toLowerCase()) return false;
            if (lower.startsWith('missed ') || lower.startsWith('missing ')) {
              return false;
            }
            if (RegExp(r'^fine\s*:\s*(?:₱|php)?\s*[0-9]+(?:\.[0-9]+)?$')
                .hasMatch(lower)) {
              return false;
            }
            return true;
          })
          .toSet()
          .join(' • ');

      cards.add(
        _EventSanctionGroup(
          eventName: eventName,
          date: eventDate,
          isResolved: isResolved,
          isPartiallyResolved: isPartiallyResolved,
          missedCheckpoints: sortedCheckpoints,
          slotCount: totalSlotCount,
          totalFine: totalFine,
          unitFine: hasUniformUnitFine ? uniformUnitFine : null,
          note: notes.isEmpty ? null : notes,
        ),
      );
    }

    cards.sort((a, b) {
      final first = a.date ?? DateTime(0);
      final second = b.date ?? DateTime(0);
      return second.compareTo(first);
    });

    return cards;
  }

  List<_EventSanctionGroup> _filterGroupedEvents(
    List<_EventSanctionGroup> allGroups,
  ) {
    Iterable<_EventSanctionGroup> filtered = allGroups;

    if (_selectedFilter == 'Pending') {
      filtered = filtered.where((group) => !group.isResolved);
    } else if (_selectedFilter == 'Resolved') {
      filtered = filtered.where((group) => group.isResolved);
    }

    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return filtered.toList();

    return filtered.where((card) {
      final nameMatches = card.eventName.toLowerCase().contains(query);
      final noteMatches = (card.note ?? '').toLowerCase().contains(query);
      final dateStr = card.date == null
          ? 'date unspecified'
          : DateFormat('MMMM d, yyyy MMM d, yyyy')
              .format(card.date!.toLocal())
              .toLowerCase();
      final dateMatches = dateStr.contains(query);
      final checkpointMatches = card.missedCheckpoints
          .any((cp) => cp.label.toLowerCase().contains(query));

      return nameMatches || noteMatches || dateMatches || checkpointMatches;
    }).toList();
  }

  double? _extractFineAmount(SanctionItem item) {
    final sources = [item.consequence, item.reason];
    final currencyRegex = RegExp(
      r'(?:₱|PHP)\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?)',
      caseSensitive: false,
    );

    for (final raw in sources) {
      if (raw == null || raw.trim().isEmpty) continue;
      final match = currencyRegex.firstMatch(raw);
      if (match != null) {
        final numeric = match.group(1)?.replaceAll(',', '');
        final parsed = numeric != null ? double.tryParse(numeric) : null;
        if (parsed != null && parsed >= 0) {
          return parsed;
        }
      }
    }

    return null;
  }

  List<_MissedCheckpoint> _resolveCheckpoints(SanctionItem item) {
    final rawLabel = item.checkpointLabel.trim();
    final lowerLabel = rawLabel.toLowerCase();

    if (rawLabel.isNotEmpty && lowerLabel != 'checkpoint') {
      return [_buildCheckpoint(rawLabel)];
    }

    if (item.missedPeriod == 'both') {
      return [
        _buildCheckpoint('Time-In'),
        _buildCheckpoint('Time-Out'),
      ];
    }

    if (item.missedPeriod == 'time_in') {
      return [_buildCheckpoint('Time-In')];
    }

    if (item.missedPeriod == 'time_out') {
      return [_buildCheckpoint('Time-Out')];
    }

    final lowerTitle = item.title.toLowerCase();
    if (lowerTitle.contains('morning') &&
        (lowerTitle.contains('time-out') || lowerTitle.contains('time out'))) {
      return [_buildCheckpoint('Morning Time-Out')];
    }
    if (lowerTitle.contains('morning') &&
        (lowerTitle.contains('time-in') || lowerTitle.contains('time in'))) {
      return [_buildCheckpoint('Morning Time-In')];
    }
    if (lowerTitle.contains('afternoon') &&
        (lowerTitle.contains('time-out') || lowerTitle.contains('time out'))) {
      return [_buildCheckpoint('Afternoon Time-Out')];
    }
    if (lowerTitle.contains('afternoon') &&
        (lowerTitle.contains('time-in') || lowerTitle.contains('time in'))) {
      return [_buildCheckpoint('Afternoon Time-In')];
    }
    if (lowerTitle.contains('time-out') || lowerTitle.contains('time out')) {
      return [_buildCheckpoint('Time-Out')];
    }
    if (lowerTitle.contains('time-in') || lowerTitle.contains('time in')) {
      return [_buildCheckpoint('Time-In')];
    }

    return [const _MissedCheckpoint(label: 'Attendance Missed', order: 99)];
  }

  _MissedCheckpoint _buildCheckpoint(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    final isMorning =
        normalized.contains('morning') || normalized.startsWith('am');
    final isAfternoon =
        normalized.contains('afternoon') || normalized.startsWith('pm');
    final isTimeOut = normalized.contains('time-out') ||
        normalized.contains('time out') ||
        normalized.endsWith('out');
    final isTimeIn = !isTimeOut &&
        (normalized.contains('time-in') ||
            normalized.contains('time in') ||
            normalized.endsWith('in'));

    if (isMorning && isTimeIn) {
      return const _MissedCheckpoint(label: 'Morning Time-In', order: 1);
    }
    if (isMorning && isTimeOut) {
      return const _MissedCheckpoint(label: 'Morning Time-Out', order: 2);
    }
    if (isAfternoon && isTimeIn) {
      return const _MissedCheckpoint(label: 'Afternoon Time-In', order: 3);
    }
    if (isAfternoon && isTimeOut) {
      return const _MissedCheckpoint(label: 'Afternoon Time-Out', order: 4);
    }
    if (isTimeIn) {
      return const _MissedCheckpoint(label: 'Time-In', order: 5);
    }
    if (isTimeOut) {
      return const _MissedCheckpoint(label: 'Time-Out', order: 6);
    }

    return _MissedCheckpoint(label: raw.trim(), order: 50);
  }

  String _extractEventName(String title) {
    final trimmed = title.trim();
    final lower = trimmed.toLowerCase();

    final colonIndex = trimmed.indexOf(':');
    if (colonIndex > 0 && colonIndex < trimmed.length - 1) {
      final prefix = lower.substring(0, colonIndex).trim();
      if (prefix.startsWith('missing') ||
          prefix.startsWith('missed') ||
          prefix.startsWith('sanction')) {
        return trimmed.substring(colonIndex + 1).trim();
      }
    }

    const suffixes = [
      ' - morning time-in missed',
      ' - morning time-out missed',
      ' - afternoon time-in missed',
      ' - afternoon time-out missed',
      ' - time-in missed',
      ' - time-out missed',
      ' - time in missed',
      ' - time out missed',
    ];

    for (final suffix in suffixes) {
      final index = lower.lastIndexOf(suffix);
      if (index > 0) {
        return trimmed.substring(0, index).trim();
      }
    }

    if (trimmed.contains(' - ')) {
      return trimmed.split(' - ').first.trim();
    }

    return trimmed;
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
            onLogoTap: _loadSanctions,
            busy: _loading,
          ),
          body: RefreshIndicator(
            color: gold,
            onRefresh: _loadSanctions,
            child: _buildBody(isDark),
          ),
          bottomNavigationBar: MainBottomNavigation(
            currentIndex: 3,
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
        children: [
          const SizedBox(height: 100),
          _buildErrorCard(isDark),
        ],
      );
    }

    final allEvents = _buildAllGroupedEvents();
    final totalEventCount = allEvents.length;
    final pendingEventCount =
        allEvents.where((event) => !event.isResolved).length;
    final resolvedEventCount =
        allEvents.where((event) => event.isResolved).length;

    final visibleCards = _filterGroupedEvents(allEvents);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        _buildSectionHeader(isDark),
        const SizedBox(height: 14),
        _buildSummaryHeader(
          isDark,
          pendingEventCount: pendingEventCount,
          resolvedEventCount: resolvedEventCount,
        ),
        const SizedBox(height: 14),
        _buildFilterTabs(
          isDark,
          totalCount: totalEventCount,
          pendingCount: pendingEventCount,
          resolvedCount: resolvedEventCount,
        ),
        const SizedBox(height: 14),
        if (visibleCards.isEmpty)
          _buildEmptyState(isDark)
        else
          ...visibleCards.map((card) => _buildEventCard(card, isDark)),
      ],
    );
  }

  Widget _buildSectionHeader(bool isDark) {
    if (_isSearching) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        decoration: _cardDecoration(isDark),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              size: 18,
              color: isDark ? gold : navy,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                onChanged: (value) => setState(() => _searchQuery = value),
                style: TextStyle(
                  color: isDark ? Colors.white : navy,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                cursorColor: isDark ? gold : navy,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search event, date, or session...',
                  hintStyle: TextStyle(
                    color: isDark ? const Color(0xFF94A3B8) : muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            InkWell(
              onTap: () {
                if (_searchController.text.isNotEmpty) {
                  setState(() {
                    _searchController.clear();
                    _searchQuery = '';
                  });
                } else {
                  _stopSearch();
                }
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: isDark ? Colors.white70 : muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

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
              'Attendance Sanctions',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: isDark ? Colors.white : navy,
              ),
            ),
          ],
        ),
        InkWell(
          onTap: _startSearch,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Icon(
              Icons.search_rounded,
              size: 17,
              color: isDark ? gold : navy,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryHeader(
    bool isDark, {
    required int pendingEventCount,
    required int resolvedEventCount,
  }) {
    final hasBalance = _summary.unsettledBalance > 0;
    final balanceText = '₱${_summary.unsettledBalance.toStringAsFixed(2)}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: _cardDecoration(isDark),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unsettled Balance',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFF94A3B8) : muted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  balanceText,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: hasBalance
                        ? (isDark ? Colors.white : navy)
                        : const Color(0xFF16A34A),
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 34,
            width: 1,
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$pendingEventCount pending',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: pendingEventCount > 0
                      ? (isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFB45309))
                      : (isDark ? const Color(0xFF94A3B8) : muted),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '$resolvedEventCount resolved',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF94A3B8) : muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs(
    bool isDark, {
    required int totalCount,
    required int pendingCount,
    required int resolvedCount,
  }) {
    const tabs = ['All', 'Pending', 'Resolved'];

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        children: tabs.map((tab) {
          final selected = _selectedFilter == tab;
          final count = tab == 'All'
              ? totalCount
              : tab == 'Pending'
                  ? pendingCount
                  : resolvedCount;

          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedFilter = tab),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected
                          ? (isDark ? gold : navy)
                          : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      tab,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? (isDark ? Colors.white : navy)
                            : (isDark ? const Color(0xFF94A3B8) : muted),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: selected
                            ? (isDark ? gold : navy)
                            : (isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildEventCard(_EventSanctionGroup card, bool isDark) {
    final dateText = card.date == null
        ? 'Date unspecified'
        : DateFormat('MMM d, yyyy').format(card.date!.toLocal());

    final countLabel =
        '${card.slotCount} ${card.slotCount == 1 ? 'missed log' : 'missed logs'}';

    final statusColor = card.isResolved
        ? (isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))
        : (isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309));

    final statusLabel = card.isResolved
        ? 'Resolved'
        : card.isPartiallyResolved
            ? 'Partial'
            : 'Pending';

    final fineLabel = 'Fine: ₱${card.totalFine.toStringAsFixed(2)}';
    final breakdownLabel = (card.slotCount > 1 && card.unitFine != null)
        ? '${card.slotCount} × ₱${card.unitFine!.toStringAsFixed(2)}'
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  card.eventName,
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
                      statusLabel,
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
          Text(
            '$dateText  •  $countLabel',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFF94A3B8) : muted,
            ),
          ),
          const SizedBox(height: 12),
          _buildMissedCheckpointsSection(
            card.missedCheckpoints,
            isResolved: card.isResolved,
            isDark: isDark,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                fineLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF1E293B),
                ),
              ),
              if (breakdownLabel != null) ...[
                const SizedBox(width: 6),
                Text(
                  '($breakdownLabel)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isDark ? const Color(0xFF94A3B8) : muted,
                  ),
                ),
              ],
            ],
          ),
          if (card.note != null) ...[
            const SizedBox(height: 6),
            Text(
              card.note!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFF475569),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMissedCheckpointsSection(
    List<_MissedCheckpoint> checkpoints, {
    required bool isResolved,
    required bool isDark,
  }) {
    final surfaceColor =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useTwoColumns =
              checkpoints.length > 1 && constraints.maxWidth >= 260;

          if (!useTwoColumns) {
            return Column(
              children: [
                for (int i = 0; i < checkpoints.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildCheckpointRow(
                    checkpoints[i],
                    isResolved: isResolved,
                    isDark: isDark,
                    showRightStatus: true,
                  ),
                ],
              ],
            );
          }

          final rows = <Widget>[];
          for (int i = 0; i < checkpoints.length; i += 2) {
            final left = checkpoints[i];
            final right =
                i + 1 < checkpoints.length ? checkpoints[i + 1] : null;

            rows.add(
              Row(
                children: [
                  Expanded(
                    child: _buildCheckpointRow(
                      left,
                      isResolved: isResolved,
                      isDark: isDark,
                      showRightStatus: false,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: right != null
                        ? _buildCheckpointRow(
                            right,
                            isResolved: isResolved,
                            isDark: isDark,
                            showRightStatus: false,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            );
          }

          return Column(
            children: [
              for (int i = 0; i < rows.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                rows[i],
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildCheckpointRow(
    _MissedCheckpoint checkpoint, {
    required bool isResolved,
    required bool isDark,
    required bool showRightStatus,
  }) {
    final indicatorColor = isResolved
        ? (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8))
        : (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626));

    return Row(
      children: [
        Icon(
          isResolved
              ? Icons.check_circle_outline_rounded
              : Icons.highlight_off_rounded,
          size: 14,
          color: indicatorColor,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            checkpoint.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? const Color(0xFFE2E8F0)
                  : const Color(0xFF1E293B),
            ),
          ),
        ),
        if (showRightStatus) ...[
          const SizedBox(width: 8),
          Text(
            isResolved ? 'Settled' : 'Missed',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFF94A3B8) : muted,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyState(bool isDark) {
    final hasSearch = _searchQuery.trim().isNotEmpty;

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
              hasSearch
                  ? Icons.search_off_rounded
                  : Icons.verified_user_outlined,
              size: 24,
              color: isDark ? gold : navy,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            hasSearch ? 'No matching sanctions' : 'No sanctions recorded',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasSearch
                ? 'Nothing matched "${_searchQuery.trim()}".'
                : _selectedFilter == 'All'
                    ? 'Your attendance record is currently clear.'
                    : 'No ${_selectedFilter.toLowerCase()} sanctions found.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFF94A3B8) : muted,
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
            _error ?? 'Unable to load sanctions.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white70 : muted,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _loadSanctions,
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
}

class _EventSanctionGroup {
  final String eventName;
  final DateTime? date;
  final bool isResolved;
  final bool isPartiallyResolved;
  final List<_MissedCheckpoint> missedCheckpoints;
  final int slotCount;
  final double totalFine;
  final double? unitFine;
  final String? note;

  const _EventSanctionGroup({
    required this.eventName,
    required this.date,
    required this.isResolved,
    required this.isPartiallyResolved,
    required this.missedCheckpoints,
    required this.slotCount,
    required this.totalFine,
    this.unitFine,
    this.note,
  });
}

class _MissedCheckpoint {
  final String label;
  final int order;

  const _MissedCheckpoint({
    required this.label,
    required this.order,
  });
}