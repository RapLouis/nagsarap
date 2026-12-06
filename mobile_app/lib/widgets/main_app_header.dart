
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../screens/profile/profile_screen.dart';
import '../services/auth_service.dart';
import '../services/profile_service.dart';

class MainAppHeader extends StatefulWidget implements PreferredSizeWidget {
  final Map<String, dynamic>? user;
  final Map<String, dynamic>? student;
  final VoidCallback? onLogoTap;
  final VoidCallback? onProfileReturned;
  final bool busy;

  const MainAppHeader({
    super.key,
    this.user,
    this.student,
    this.onLogoTap,
    this.onProfileReturned,
    this.busy = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(66);

  @override
  State<MainAppHeader> createState() => _MainAppHeaderState();
}

class _MainAppHeaderState extends State<MainAppHeader> {
  static const Color navy = Color(0xFF080878);
  static const Color gold = Color(0xFFFFC800);

  Map<String, dynamic>? _currentUser;
  Map<String, dynamic>? _currentStudent;
  Uint8List? _profilePhoto;

  @override
  void initState() {
    super.initState();

    _currentUser = widget.user;
    _currentStudent = widget.student;

    // Display the cached photo immediately.
    _profilePhoto = ProfileService.instance.cachedProfilePhoto;

    _loadIdentity();

    // Only downloads if there is no cached photo.
    if (_profilePhoto == null) {
      _loadProfilePhoto();
    }
  }

  @override
  void didUpdateWidget(covariant MainAppHeader oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.user != null && widget.user != oldWidget.user) {
      _currentUser = widget.user;
    }

    if (widget.student != null && widget.student != oldWidget.student) {
      _currentStudent = widget.student;
    }
  }

  Future<void> _loadIdentity() async {
    final cached = await AuthService.instance.restoreOfflineSession();

    if (mounted && cached.success) {
      setState(() {
        _currentUser = cached.user ?? _currentUser;
        _currentStudent = cached.student ?? _currentStudent;
      });
    }

    final fresh = await AuthService.instance.me();

    if (mounted && fresh.success) {
      setState(() {
        _currentUser = fresh.user ?? _currentUser;
        _currentStudent = fresh.student ?? _currentStudent;
      });
    }
  }

  Future<void> _loadProfilePhoto({
    bool forceRefresh = false,
  }) async {
    final photo = await ProfileService.instance.getProfilePhoto(
      forceRefresh: forceRefresh,
    );

    if (!mounted || photo == null) return;

    setState(() {
      _profilePhoto = photo;
    });
  }

  String _readStudent(List<String> keys) {
    for (final key in keys) {
      final value =
          _currentStudent?[key]?.toString().trim() ??
          widget.student?[key]?.toString().trim();

      if (value != null &&
          value.isNotEmpty &&
          value.toLowerCase() != 'null') {
        return value;
      }
    }

    return '';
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

  String get _studentNumber =>
      _readStudent(['student_number', 'student_no']);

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

  Future<void> _openProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ProfileScreen(),
      ),
    );

    if (!mounted) return;

    // Refresh only after returning from the profile page.
    await _loadProfilePhoto(forceRefresh: true);

    await _loadIdentity();

    widget.onProfileReturned?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final isDark = themeController.isDarkMode;

        return Container(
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
            bottom: false,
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
                      onTap: widget.busy
                          ? null
                          : () {
                              HapticFeedback.lightImpact();
                              _loadIdentity();
                              widget.onLogoTap?.call();
                            },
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
                        border: Border.all(
                          color: gold,
                          width: 1.6,
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: const Color(0xFFE2E8F0),
                        backgroundImage: _profilePhoto != null
                            ? MemoryImage(_profilePhoto!)
                            : null,
                        child: _profilePhoto == null
                            ? const Icon(
                                Icons.person_rounded,
                                color: navy,
                                size: 18.4,
                              )
                            : null,
                      ),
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
}
