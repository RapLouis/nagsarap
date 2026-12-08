import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_colors.dart';
import '../../services/registration_service.dart';
import 'registration_face_verification_screen.dart';

// ============================================================================
// AUTOMATIC STUDENT NUMBER FORMATTER (XX-XXXXXX)
// ============================================================================

class StudentNumberInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digitsOnly = newValue.text.replaceAll(RegExp(r'\D'), '');
    final clamped =
        digitsOnly.length > 8 ? digitsOnly.substring(0, 8) : digitsOnly;

    final isDeleting = newValue.text.length < oldValue.text.length;

    String formatted;
    if (clamped.length < 2) {
      formatted = clamped;
    } else if (clamped.length == 2) {
      formatted = isDeleting ? clamped : '$clamped-';
    } else {
      formatted = '${clamped.substring(0, 2)}-${clamped.substring(2)}';
    }

    final rawCursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'\D'), '')
        .length
        .clamp(0, clamped.length);

    int newCursorOffset;
    if (digitsBeforeCursor < 2) {
      newCursorOffset = digitsBeforeCursor;
    } else if (digitsBeforeCursor == 2) {
      newCursorOffset = formatted.length >= 3 ? 3 : 2;
    } else {
      newCursorOffset = digitsBeforeCursor + 1;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: newCursorOffset.clamp(0, formatted.length),
      ),
    );
  }
}

// ============================================================================
// 10-MINUTE REGISTRATION DRAFT CACHE (TAB SWITCH & APP BACKGROUND SAFE)
// ============================================================================

class RegistrationDraftData {
  final String studentNumber;
  final String surname;
  final String firstName;
  final String middleName;
  final String extension;
  final String email;
  final String? profilePhotoPath;
  final bool facePhotoValid;
  final String? photoValidationMessage;
  final String? form5Path;
  final String? form5Name;
  final DateTime savedAt;

  const RegistrationDraftData({
    required this.studentNumber,
    required this.surname,
    required this.firstName,
    required this.middleName,
    required this.extension,
    required this.email,
    this.profilePhotoPath,
    this.facePhotoValid = false,
    this.photoValidationMessage,
    this.form5Path,
    this.form5Name,
    required this.savedAt,
  });

  bool get isEmpty =>
      studentNumber.trim().isEmpty &&
      surname.trim().isEmpty &&
      firstName.trim().isEmpty &&
      middleName.trim().isEmpty &&
      extension.trim().isEmpty &&
      email.trim().isEmpty &&
      profilePhotoPath == null &&
      form5Path == null;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'student_number': studentNumber,
        'surname': surname,
        'first_name': firstName,
        'middle_name': middleName,
        'extension': extension,
        'email': email,
        'profile_photo_path': profilePhotoPath,
        'face_photo_valid': facePhotoValid,
        'photo_validation_message': photoValidationMessage,
        'form5_path': form5Path,
        'form5_name': form5Name,
        'saved_at': savedAt.toUtc().toIso8601String(),
      };

  factory RegistrationDraftData.fromJson(Map<String, dynamic> json) {
    return RegistrationDraftData(
      studentNumber: json['student_number']?.toString() ?? '',
      surname: json['surname']?.toString() ?? '',
      firstName: json['first_name']?.toString() ?? '',
      middleName: json['middle_name']?.toString() ?? '',
      extension: json['extension']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      profilePhotoPath: json['profile_photo_path']?.toString(),
      facePhotoValid: json['face_photo_valid'] == true,
      photoValidationMessage: json['photo_validation_message']?.toString(),
      form5Path: json['form5_path']?.toString(),
      form5Name: json['form5_name']?.toString(),
      savedAt: DateTime.tryParse(json['saved_at']?.toString() ?? '') ??
          DateTime.now().toUtc(),
    );
  }
}

class RegistrationDraftCache {
  RegistrationDraftCache._();

  static final RegistrationDraftCache instance = RegistrationDraftCache._();

  static const Duration ttl = Duration(minutes: 10);
  static const String _fileName = 'ccis_register_draft.json';

  RegistrationDraftData? _memoryDraft;

  Future<File> _draftFile() async {
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> save(RegistrationDraftData draft) async {
    if (draft.isEmpty) {
      await clear();
      return;
    }

    _memoryDraft = draft;
    try {
      final file = await _draftFile();
      await file.writeAsString(jsonEncode(draft.toJson()), flush: true);
    } catch (_) {}
  }

  Future<RegistrationDraftData?> load() async {
    final now = DateTime.now().toUtc();

    if (_memoryDraft != null) {
      if (now.difference(_memoryDraft!.savedAt) <= ttl) {
        return _memoryDraft;
      }
      await clear();
      return null;
    }

    try {
      final file = await _draftFile();
      if (!await file.exists()) return null;

      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;

      final draft = RegistrationDraftData.fromJson(
        Map<String, dynamic>.from(decoded),
      );

      if (now.difference(draft.savedAt) > ttl) {
        await clear();
        return null;
      }

      _memoryDraft = draft;
      return draft;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    _memoryDraft = null;
    try {
      final file = await _draftFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

// ============================================================================
// STRUCTURED ERROR DETAILS MODEL
// ============================================================================

class _StructuredErrorInfo {
  final String category;
  final String title;
  final String summary;
  final String? enteredLabel;
  final String? enteredValue;
  final List<String> steps;
  final String primaryButtonText;
  final IconData icon;

  const _StructuredErrorInfo({
    required this.category,
    required this.title,
    required this.summary,
    this.enteredLabel,
    this.enteredValue,
    required this.steps,
    this.primaryButtonText = 'Review & Fix',
    this.icon = Icons.error_outline_rounded,
  });
}

class RegisterTab extends StatefulWidget {
  const RegisterTab({super.key});

  @override
  State<RegisterTab> createState() => _RegisterTabState();
}

class _RegisterTabState extends State<RegisterTab> with WidgetsBindingObserver {
  final studentNumberController = TextEditingController();
  final surnameController = TextEditingController();
  final firstNameController = TextEditingController();
  final middleNameController = TextEditingController();
  final extensionController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  final FocusNode _surnameFocus = FocusNode();
  final FocusNode _firstNameFocus = FocusNode();
  final FocusNode _middleNameFocus = FocusNode();
  final FocusNode _extensionFocus = FocusNode();

  XFile? profilePhoto;
  XFile? form5;
  String? _cachedForm5DisplayName;

  bool hidePassword = true;
  bool hideConfirmPassword = true;

  bool validatingPhoto = false;
  bool facePhotoValid = false;
  bool registering = false;

  String? photoValidationMessage;
  Timer? _draftDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachTitleCaseFocus(_surnameFocus, surnameController);
    _attachTitleCaseFocus(_firstNameFocus, firstNameController);
    _attachTitleCaseFocus(_middleNameFocus, middleNameController);
    _attachTitleCaseFocus(
      _extensionFocus,
      extensionController,
      isExtension: true,
    );
    _restoreDraft();
  }

  void _attachTitleCaseFocus(
    FocusNode node,
    TextEditingController controller, {
    bool isExtension = false,
  }) {
    node.addListener(() {
      if (!node.hasFocus) {
        final formatted = isExtension
            ? _formatExtension(controller.text)
            : _toTitleCase(controller.text);
        if (formatted != controller.text) {
          controller.value = TextEditingValue(
            text: formatted,
            selection: TextSelection.collapsed(offset: formatted.length),
          );
          if (mounted) setState(() {});
          _scheduleDraftSave();
        }
      }
    });
  }

  String _toTitleCase(String input) {
    final trimmed = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';

    return trimmed.split(' ').map((word) {
      if (word.isEmpty) return word;
      return word.split('-').map((part) {
        if (part.isEmpty) return part;
        return part[0].toUpperCase() + part.substring(1).toLowerCase();
      }).join('-');
    }).join(' ');
  }

  String _formatExtension(String input) {
    final trimmed = input.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';

    final normalized = trimmed.replaceAll('.', '').toUpperCase();
    const romanNumerals = {'II', 'III', 'IV', 'V', 'VI'};
    if (romanNumerals.contains(normalized)) {
      return normalized;
    }
    if (normalized == 'JR') return 'Jr.';
    if (normalized == 'SR') return 'Sr.';

    return _toTitleCase(trimmed);
  }

  void _normalizeAllNameFields() {
    surnameController.text = _toTitleCase(surnameController.text);
    firstNameController.text = _toTitleCase(firstNameController.text);
    middleNameController.text = _toTitleCase(middleNameController.text);
    extensionController.text = _formatExtension(extensionController.text);
  }

  String get _formattedFullName {
    final parts = <String>[
      firstNameController.text.trim(),
      middleNameController.text.trim(),
      surnameController.text.trim(),
      extensionController.text.trim(),
    ].where((p) => p.isNotEmpty).toList();
    return parts.join(' ');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _persistDraftNow();
    }
  }

  Future<void> _restoreDraft() async {
    final draft = await RegistrationDraftCache.instance.load();
    if (draft == null || !mounted) return;

    studentNumberController.text = draft.studentNumber;
    surnameController.text = _toTitleCase(draft.surname);
    firstNameController.text = _toTitleCase(draft.firstName);
    middleNameController.text = _toTitleCase(draft.middleName);
    extensionController.text = _formatExtension(draft.extension);
    emailController.text = draft.email;

    XFile? restoredPhoto;
    bool restoredPhotoValid = false;
    String? restoredPhotoMessage;

    if (draft.profilePhotoPath != null &&
        draft.profilePhotoPath!.isNotEmpty &&
        File(draft.profilePhotoPath!).existsSync()) {
      restoredPhoto = XFile(draft.profilePhotoPath!);
      restoredPhotoValid = draft.facePhotoValid;
      restoredPhotoMessage = draft.photoValidationMessage;
    }

    XFile? restoredForm5;
    String? restoredForm5Name;
    if (draft.form5Path != null &&
        draft.form5Path!.isNotEmpty &&
        File(draft.form5Path!).existsSync()) {
      restoredForm5 = XFile(draft.form5Path!, name: draft.form5Name);
      restoredForm5Name = draft.form5Name;
    }

    setState(() {
      profilePhoto = restoredPhoto;
      facePhotoValid = restoredPhotoValid;
      photoValidationMessage = restoredPhotoMessage;
      form5 = restoredForm5;
      _cachedForm5DisplayName = restoredForm5Name;
    });
  }

  void _scheduleDraftSave() {
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 350), _persistDraftNow);
  }

  Future<void> _persistDraftNow() async {
    _draftDebounce?.cancel();
    await RegistrationDraftCache.instance.save(
      RegistrationDraftData(
        studentNumber: studentNumberController.text,
        surname: surnameController.text,
        firstName: firstNameController.text,
        middleName: middleNameController.text,
        extension: extensionController.text,
        email: emailController.text,
        profilePhotoPath: profilePhoto?.path,
        facePhotoValid: facePhotoValid,
        photoValidationMessage: photoValidationMessage,
        form5Path: form5?.path,
        form5Name: _cachedForm5DisplayName ?? form5?.name,
        savedAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftDebounce?.cancel();
    unawaited(_persistDraftNow());

    _surnameFocus.dispose();
    _firstNameFocus.dispose();
    _middleNameFocus.dispose();
    _extensionFocus.dispose();

    studentNumberController.dispose();
    surnameController.dispose();
    firstNameController.dispose();
    middleNameController.dispose();
    extensionController.dispose();
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();

    super.dispose();
  }

  Future<void> pickProfilePhoto() async {
    if (validatingPhoto || registering) {
      return;
    }

    final bool? proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEFF6FF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.camera_front_rounded,
                    color: AppColors.navy,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Live Reference Photo',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your live photo is used to verify your identity during attendance check-ins.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF475569),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    children: [
                      _InstructionRow(
                        icon: Icons.light_mode_outlined,
                        text: 'Stand in bright, even lighting.',
                      ),
                      SizedBox(height: 8),
                      _InstructionRow(
                        icon: Icons.face_retouching_natural_outlined,
                        text: 'Remove caps, sunglasses, or masks.',
                      ),
                      SizedBox(height: 8),
                      _InstructionRow(
                        icon: Icons.center_focus_strong_outlined,
                        text: 'Look straight ahead inside the frame.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Open Camera',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (proceed != true || !mounted) return;

    final cameraStatus = await Permission.camera.request();
    if (!mounted) return;

    if (!cameraStatus.isGranted) {
      await showCleanErrorDialog(
        const _StructuredErrorInfo(
          category: 'PERMISSION REQUIRED',
          title: 'Camera Access Disabled',
          summary:
              'Camera access is needed to capture your live reference photo for biometric verification.',
          steps: [
            'Open your device Settings and locate this app.',
            'Enable Camera permission, then return and tap Select again.',
          ],
          primaryButtonText: 'Got It',
          icon: Icons.no_photography_outlined,
        ),
      );
      return;
    }

    try {
      final XFile? image = await Navigator.of(context).push<XFile>(
        MaterialPageRoute(
          builder: (_) => const ProfileCameraScreen(),
        ),
      );

      if (image == null || !mounted) {
        return;
      }

      setState(() {
        profilePhoto = image;
        validatingPhoto = true;
        facePhotoValid = false;
        photoValidationMessage = 'Scanning reference photo...';
      });

      final result = await RegistrationService.instance.validateReferencePhoto(
        profilePhoto: image,
      );

      if (!mounted) return;

      if (result.success) {
        setState(() {
          facePhotoValid = true;
          photoValidationMessage = result.message;
        });
        await _persistDraftNow();
        return;
      }

      setState(() {
        facePhotoValid = false;
        photoValidationMessage = result.message;
      });
      await _persistDraftNow();

      if (!mounted) return;

      await showCleanErrorDialog(
        _StructuredErrorInfo(
          category: 'PHOTO VERIFICATION',
          title: 'Reference Photo Not Accepted',
          summary: result.message,
          steps: const [
            'Move to a brightly and evenly lit area without harsh backlight.',
            'Remove hats, face masks, or tinted glasses.',
            'Keep your face centered and look directly at the camera.',
          ],
          primaryButtonText: 'Retake Photo',
          icon: Icons.face_retouching_off_outlined,
        ),
      );
    } catch (e) {
      debugPrint('Reference photo error: $e');

      if (!mounted) return;

      setState(() {
        facePhotoValid = false;
        photoValidationMessage = 'Unable to process captured photo.';
      });

      await showCleanErrorDialog(
        const _StructuredErrorInfo(
          category: 'CAMERA ERROR',
          title: 'Unable to Process Photo',
          summary:
              'The captured image could not be processed for face verification.',
          steps: [
            'Ensure your camera lens is clean and unobstructed.',
            'Tap Retake Photo and hold steady until the frame locks.',
          ],
          primaryButtonText: 'Retake Photo',
          icon: Icons.broken_image_outlined,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          validatingPhoto = false;
        });
      }
    }
  }

  void removeProfilePhoto() {
    if (registering || validatingPhoto) return;

    setState(() {
      profilePhoto = null;
      facePhotoValid = false;
      photoValidationMessage = null;
    });
    _scheduleDraftSave();
  }

  Future<void> pickForm5() async {
    if (registering) return;

    try {
      const fs.XTypeGroup pdfType = fs.XTypeGroup(
        label: 'PDF documents',
        extensions: <String>['pdf'],
        uniformTypeIdentifiers: <String>['com.adobe.pdf'],
        mimeTypes: <String>['application/pdf'],
      );

      final XFile? selectedFile = await fs.openFile(
        acceptedTypeGroups: <fs.XTypeGroup>[pdfType],
      );

      if (selectedFile == null) return;

      final int fileSize = await selectedFile.length();
      if (fileSize > 10 * 1024 * 1024) {
        await showCleanErrorDialog(
          const _StructuredErrorInfo(
            category: 'FILE SIZE LIMIT',
            title: 'Form 5 Exceeds 10 MB',
            summary:
                'The selected PDF file is larger than the 10 MB maximum upload limit.',
            steps: [
              'Download the original digital PDF directly from your student portal instead of scanning at high DPI.',
              'Or compress the PDF below 10 MB and upload it again.',
            ],
            primaryButtonText: 'Choose Another PDF',
            icon: Icons.picture_as_pdf_outlined,
          ),
        );
        return;
      }

      if (!selectedFile.name.toLowerCase().endsWith('.pdf')) {
        await showCleanErrorDialog(
          const _StructuredErrorInfo(
            category: 'INVALID FILE FORMAT',
            title: 'PDF Document Required',
            summary:
                'Only official PDF copies of your Form 5 are accepted for automated verification.',
            steps: [
              'Select a file ending in .pdf (images or Word documents are not accepted).',
            ],
            primaryButtonText: 'Choose PDF File',
            icon: Icons.description_outlined,
          ),
        );
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final cachedPath =
          '${tempDir.path}/cached_form5_${DateTime.now().millisecondsSinceEpoch}.pdf';
      await File(selectedFile.path).copy(cachedPath);

      if (!mounted) return;

      setState(() {
        form5 = XFile(cachedPath, name: selectedFile.name);
        _cachedForm5DisplayName = selectedFile.name;
      });
      await _persistDraftNow();
    } catch (e) {
      debugPrint('Form 5 error: $e');
      await showCleanErrorDialog(
        const _StructuredErrorInfo(
          category: 'FILE ACCESS ERROR',
          title: 'Unable to Open File',
          summary: 'The selected Form 5 document could not be read.',
          steps: [
            'Make sure the file is saved locally on your device storage.',
            'Try selecting the PDF again.',
          ],
          primaryButtonText: 'Okay',
          icon: Icons.folder_off_outlined,
        ),
      );
    }
  }

  void removeForm5() {
    if (registering) return;
    setState(() {
      form5 = null;
      _cachedForm5DisplayName = null;
    });
    _scheduleDraftSave();
  }

  // Password validation rules
  bool get hasMinimumLength => passwordController.text.length >= 12;
  bool get hasUppercase => RegExp(r'[A-Z]').hasMatch(passwordController.text);
  bool get hasNumber => RegExp(r'[0-9]').hasMatch(passwordController.text);
  bool get hasSpecialCharacter =>
      RegExp(r'''[!@#$%^&*(),.?":{}|<>_\-+=/\\[\]~`';]''')
          .hasMatch(passwordController.text);

  int get _passedPasswordRulesCount => [
        hasMinimumLength,
        hasUppercase,
        hasNumber,
        hasSpecialCharacter,
      ].where((passed) => passed).length;

  bool get isPasswordValid =>
      hasMinimumLength && hasUppercase && hasNumber && hasSpecialCharacter;

  bool get passwordsMatch =>
      passwordController.text.isNotEmpty &&
      passwordController.text == confirmPasswordController.text;
  bool get validEmail =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(emailController.text.trim());
  bool get validStudentNumber =>
      RegExp(r'^\d{2}-\d{6}$').hasMatch(studentNumberController.text.trim());

  bool get canRegister =>
      validStudentNumber &&
      firstNameController.text.trim().isNotEmpty &&
      surnameController.text.trim().isNotEmpty &&
      validEmail &&
      isPasswordValid &&
      passwordsMatch &&
      profilePhoto != null &&
      facePhotoValid &&
      form5 != null &&
      !validatingPhoto &&
      !registering;

  _StructuredErrorInfo _buildRegistrationErrorInfo(String rawMessage) {
    final clean = rawMessage.trim();
    final lower = clean.toLowerCase();

    if (lower.contains('email') &&
        (lower.contains('taken') ||
            lower.contains('already') ||
            lower.contains('exists') ||
            lower.contains('registered'))) {
      return _StructuredErrorInfo(
        category: 'DUPLICATE EMAIL',
        title: 'Email Already Registered',
        summary: 'An account is already associated with this email address.',
        enteredLabel: 'Entered Email',
        enteredValue: emailController.text.trim(),
        steps: const [
          'Switch to the Log in tab if you already registered with this email.',
          'Or enter a different active email address you have not used yet.',
        ],
        primaryButtonText: 'Change Email',
        icon: Icons.mark_email_unread_outlined,
      );
    }

    if (lower.contains('student') &&
        (lower.contains('taken') ||
            lower.contains('already') ||
            lower.contains('exists') ||
            lower.contains('registered'))) {
      return _StructuredErrorInfo(
        category: 'DUPLICATE STUDENT ID',
        title: 'Student Number Already Registered',
        summary:
            'This student number is already linked to an existing account.',
        enteredLabel: 'Student Number',
        enteredValue: studentNumberController.text.trim(),
        steps: const [
          'Go to the Log in tab to sign in to your existing account.',
          'Double-check your student number if you believe you made a typo.',
        ],
        primaryButtonText: 'Check Student Number',
        icon: Icons.badge_outlined,
      );
    }

    if (lower.contains('form 5') ||
        lower.contains('form5') ||
        lower.contains('name') && lower.contains('match')) {
      return _StructuredErrorInfo(
        category: 'FORM 5 VERIFICATION',
        title: 'Form 5 Details Did Not Match',
        summary: clean,
        enteredLabel: 'Name Entered on Form',
        enteredValue: _formattedFullName,
        steps: const [
          'Check that your Surname, First Name, Middle Name, and Extension match your Form 5 exactly.',
          'Make sure the uploaded PDF is your current semester Form 5 and not a scanned photo.',
        ],
        primaryButtonText: 'Edit Name / Form 5',
        icon: Icons.fact_check_outlined,
      );
    }

    if (lower.contains('network') ||
        lower.contains('connect') ||
        lower.contains('timeout') ||
        lower.contains('socket')) {
      return const _StructuredErrorInfo(
        category: 'CONNECTION ISSUE',
        title: 'Unable to Reach Server',
        summary:
            'Your registration could not be submitted due to a network interruption.',
        steps: [
          'Verify that your Wi-Fi or mobile data connection is active.',
          'Wait a moment and tap Try Again — your form inputs are saved.',
        ],
        primaryButtonText: 'Try Again',
        icon: Icons.wifi_off_rounded,
      );
    }

    return _StructuredErrorInfo(
      category: 'REGISTRATION NOTICE',
      title: 'Unable to Complete Registration',
      summary: clean.isNotEmpty
          ? clean
          : 'Please review your submitted information and try again.',
      steps: const [
        'Verify that your student number, full name, and email are accurate.',
        'Ensure both your live reference photo and Form 5 PDF are properly attached.',
      ],
      primaryButtonText: 'Review Form',
      icon: Icons.error_outline_rounded,
    );
  }

  Future<void> showCleanErrorDialog(_StructuredErrorInfo info) async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.white,
          elevation: 16,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            info.icon,
                            size: 13,
                            color: const Color(0xFFB91C1C),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            info.category,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: Color(0xFFB91C1C),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => Navigator.of(dialogContext).pop(),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  info.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    height: 1.25,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  info.summary,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: Color(0xFF475569),
                  ),
                ),
                if (info.enteredLabel != null &&
                    info.enteredValue != null &&
                    info.enteredValue!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.enteredLabel!,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          info.enteredValue!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (info.steps.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'How to resolve',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (int i = 0; i < info.steps.length; i++) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 17,
                                height: 17,
                                margin: const EdgeInsets.only(top: 1),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.navy.withValues(alpha: 0.10),
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  info.steps[i],
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.4,
                                    color: Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (i < info.steps.length - 1)
                            const SizedBox(height: 7),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 45,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      info.primaryButtonText,
                      style: const TextStyle(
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

  Future<void> submitRegistration() async {
    _normalizeAllNameFields();
    if (!canRegister || registering) return;

    final selectedPhoto = profilePhoto;
    final selectedForm5 = form5;
    if (selectedPhoto == null || selectedForm5 == null) return;

    FocusScope.of(context).unfocus();

    setState(() {
      registering = true;
    });

    try {
      final result = await RegistrationService.instance.register(
        studentNumber: studentNumberController.text,
        surname: surnameController.text,
        firstname: firstNameController.text,
        middlename: middleNameController.text,
        ext: extensionController.text,
        email: emailController.text,
        password: passwordController.text,
        passwordConfirmation: confirmPasswordController.text,
        profilePhoto: selectedPhoto,
        form5: selectedForm5,
      );

      if (!mounted) return;

      if (!result.success) {
        await showCleanErrorDialog(
          _buildRegistrationErrorInfo(result.message),
        );
        return;
      }

      await RegistrationDraftCache.instance.clear();
      if (!mounted) return;

      final studentName =
          '${firstNameController.text.trim()} ${surnameController.text.trim()}';

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RegistrationFaceVerificationScreen(
            studentName: studentName,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Registration exception: $e');
      if (!mounted) return;
      await showCleanErrorDialog(
        _buildRegistrationErrorInfo(
          'An error occurred during submission. Please check your network connection.',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          registering = false;
        });
      }
    }
  }

  Widget _buildSectionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: AppColors.navy),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
    FocusNode? focusNode,
    bool isRequired = false,
    TextInputType keyboardType = TextInputType.text,
    TextInputAction textInputAction = TextInputAction.next,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    bool obscureText = false,
    Widget? prefixIcon,
    Widget? suffixIcon,
    String? helperText,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final bool hasError = errorText != null && errorText.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
            children: isRequired
                ? const <InlineSpan>[
                    TextSpan(
                      text: ' *',
                      style: TextStyle(
                        color: Color(0xFFDC2626),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ]
                : const <InlineSpan>[],
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          inputFormatters: inputFormatters,
          obscureText: obscureText,
          onChanged: onChanged,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              color: Color(0xFF94A3B8),
            ),
            prefixIcon: prefixIcon,
            suffixIcon: suffixIcon,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: hasError
                    ? const Color(0xFFEF4444)
                    : const Color(0xFFCBD5E1),
                width: 1.1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: hasError ? const Color(0xFFEF4444) : AppColors.navy,
                width: 1.6,
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 13,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  errorText,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
            ],
          ),
        ] else if (helperText != null) ...[
          const SizedBox(height: 5),
          Text(
            helperText,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPasswordRulesCard() {
    final int passed = _passedPasswordRulesCount;
    final bool allPassed = passed == 4;

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: allPassed ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: allPassed ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Password Requirements',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: allPassed ? const Color(0xFF15803D) : AppColors.navy,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: allPassed
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$passed of 4 met',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: allPassed
                        ? const Color(0xFF15803D)
                        : const Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _PasswordRequirement(
            passed: hasMinimumLength,
            text: 'At least 12 characters long',
          ),
          _PasswordRequirement(
            passed: hasUppercase,
            text: 'At least 1 uppercase letter (A–Z)',
          ),
          _PasswordRequirement(
            passed: hasNumber,
            text: 'At least 1 number (0–9)',
          ),
          _PasswordRequirement(
            passed: hasSpecialCharacter,
            text: 'At least 1 special character (!@#\$%^&*)',
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildUploadTile({
    required String label,
    required String title,
    required String subtitle,
    required IconData defaultIcon,
    required bool isComplete,
    bool isBusy = false,
    bool hasFile = false,
    VoidCallback? onTap,
    VoidCallback? onRemove,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
            children: const [
              TextSpan(
                text: ' *',
                style: TextStyle(
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: isComplete
                  ? const Color(0xFFF0FDF4)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isComplete
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color:
                        isComplete ? const Color(0xFFDCFCE7) : Colors.white,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: isComplete
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: isBusy
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.navy,
                          ),
                        )
                      : Icon(
                          isComplete
                              ? Icons.check_circle_rounded
                              : defaultIcon,
                          size: 22,
                          color: isComplete
                              ? const Color(0xFF16A34A)
                              : AppColors.navy,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              isComplete ? FontWeight.w600 : FontWeight.w400,
                          color: isComplete
                              ? const Color(0xFF15803D)
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasFile && !isBusy && onRemove != null)
                  IconButton(
                    onPressed: onRemove,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF64748B),
                      size: 18,
                    ),
                  )
                else if (!hasFile && !isBusy)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: const Text(
                      'Select',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool showStudentNumberError =
        studentNumberController.text.isNotEmpty && !validStudentNumber;
    final bool showEmailError =
        emailController.text.isNotEmpty && !validEmail;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 44),
      children: [
        // 1. STUDENT IDENTITY
        _buildSectionCard(
          title: 'Student Identity',
          subtitle: 'Enter your official university details',
          icon: Icons.badge_outlined,
          children: [
            _buildInputField(
              label: 'Student Number',
              isRequired: true,
              hint: 'e.g. 12-345678',
              controller: studentNumberController,
              keyboardType: TextInputType.number,
              inputFormatters: [
                StudentNumberInputFormatter(),
              ],
              helperText: 'Format: YY-NNNNNN (hyphen is added automatically)',
              errorText: showStudentNumberError
                  ? 'Enter a valid 8-digit student number (e.g. 12-345678)'
                  : null,
              prefixIcon: const Icon(
                Icons.tag_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
              onChanged: (_) {
                setState(() {});
                _scheduleDraftSave();
              },
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildInputField(
                    label: 'Surname',
                    isRequired: true,
                    hint: 'Dela Cruz',
                    controller: surnameController,
                    focusNode: _surnameFocus,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) {
                      setState(() {});
                      _scheduleDraftSave();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildInputField(
                    label: 'First Name',
                    isRequired: true,
                    hint: 'Juan',
                    controller: firstNameController,
                    focusNode: _firstNameFocus,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) {
                      setState(() {});
                      _scheduleDraftSave();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: _buildInputField(
                    label: 'Middle Name',
                    hint: 'Optional',
                    controller: middleNameController,
                    focusNode: _middleNameFocus,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => _scheduleDraftSave(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildInputField(
                    label: 'Extension',
                    hint: 'Jr., Sr.',
                    controller: extensionController,
                    focusNode: _extensionFocus,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => _scheduleDraftSave(),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. ACCOUNT & PASSWORD
        _buildSectionCard(
          title: 'Account & Security',
          subtitle: 'Set your login email and strong password',
          icon: Icons.shield_outlined,
          children: [
            _buildInputField(
              label: 'Email Address',
              isRequired: true,
              hint: 'student@example.com',
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              errorText: showEmailError ? 'Enter a valid email address' : null,
              prefixIcon: const Icon(
                Icons.mail_outline_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
              onChanged: (_) {
                setState(() {});
                _scheduleDraftSave();
              },
            ),
            const SizedBox(height: 14),
            _buildInputField(
              label: 'Password',
              isRequired: true,
              hint: 'Create a strong password',
              controller: passwordController,
              obscureText: hidePassword,
              prefixIcon: const Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
              onChanged: (_) => setState(() {}),
              suffixIcon: IconButton(
                onPressed: () => setState(() => hidePassword = !hidePassword),
                icon: Icon(
                  hidePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 10),
            _buildPasswordRulesCard(),
            const SizedBox(height: 14),
            _buildInputField(
              label: 'Confirm Password',
              isRequired: true,
              hint: 'Re-enter your password',
              controller: confirmPasswordController,
              obscureText: hideConfirmPassword,
              textInputAction: TextInputAction.done,
              errorText:
                  confirmPasswordController.text.isNotEmpty && !passwordsMatch
                      ? 'Passwords do not match'
                      : null,
              prefixIcon: const Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
              onChanged: (_) => setState(() {}),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => hideConfirmPassword = !hideConfirmPassword),
                icon: Icon(
                  hideConfirmPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            if (confirmPasswordController.text.isNotEmpty &&
                passwordsMatch) ...[
              const SizedBox(height: 6),
              const Row(
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 14,
                    color: Color(0xFF16A34A),
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Passwords match',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF16A34A),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),

        // 3. IDENTITY VERIFICATION DOCUMENTS
        _buildSectionCard(
          title: 'Identity Verification',
          subtitle: 'Required to activate biometric attendance',
          icon: Icons.verified_user_outlined,
          children: [
            _buildUploadTile(
              label: 'Live Profile Photo',
              title: profilePhoto?.name ?? 'Capture Live Reference Photo',
              subtitle: validatingPhoto
                  ? 'Scanning reference photo...'
                  : photoValidationMessage ??
                      'Clear, well-lit front headshot via camera',
              defaultIcon: Icons.camera_alt_rounded,
              isComplete: facePhotoValid,
              isBusy: validatingPhoto,
              hasFile: profilePhoto != null,
              onTap: validatingPhoto || registering ? null : pickProfilePhoto,
              onRemove: removeProfilePhoto,
            ),
            const SizedBox(height: 14),
            _buildUploadTile(
              label: 'Form 5 Document',
              title: _cachedForm5DisplayName ??
                  form5?.name ??
                  'Upload Official Form 5 (PDF)',
              subtitle: form5 != null
                  ? 'PDF attached and ready for verification'
                  : 'Official enrollment PDF (Maximum 10 MB)',
              defaultIcon: Icons.picture_as_pdf_outlined,
              isComplete: form5 != null,
              hasFile: form5 != null,
              onTap: registering ? null : pickForm5,
              onRemove: removeForm5,
            ),
          ],
        ),
        const SizedBox(height: 22),

        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            onPressed: canRegister ? submitRegistration : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navy,
              disabledBackgroundColor: const Color(0xFFCBD5E1),
              disabledForegroundColor: const Color(0xFF64748B),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: registering
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Register & Verify Form 5',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        const Center(
          child: Text(
            'Live facial verification will follow immediately after submission.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

class _InstructionRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InstructionRow({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.navy),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.black87,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _PasswordRequirement extends StatelessWidget {
  final bool passed;
  final String text;
  final bool isLast;

  const _PasswordRequirement({
    required this.passed,
    required this.text,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
      child: Row(
        children: [
          Icon(
            passed ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 14,
            color: passed ? const Color(0xFF16A34A) : const Color(0xFF94A3B8),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: passed ? FontWeight.w600 : FontWeight.w500,
                color:
                    passed ? const Color(0xFF15803D) : const Color(0xFF475569),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// HIGH-RESOLUTION CAMERA CAPTURE WITH LIGHTING & ALIGNMENT STABILITY GATE
// ============================================================================

class ProfileCameraScreen extends StatefulWidget {
  const ProfileCameraScreen({super.key});

  @override
  State<ProfileCameraScreen> createState() => _ProfileCameraScreenState();
}

class _ProfileCameraScreenState extends State<ProfileCameraScreen> {
  static const int _requiredStableFrames = 6;
  static const double _minBrightness = 28.0;
  static const double _maxBrightness = 245.0;
  static const double _maxYawDegrees = 14.0;
  static const double _maxRollDegrees = 14.0;

  CameraController? _cameraController;
  CameraDescription? _frontCamera;
  late final FaceDetector _faceDetector;

  bool _isInitialized = false;
  bool _isCapturing = false;
  bool _isProcessingFrame = false;

  int _stableFrames = 0;
  String _statusHint = 'Center your face inside the circle';
  String? _errorMessage;
  XFile? _capturedImage;

  @override
  void initState() {
    super.initState();
    _faceDetector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.fast,
        enableTracking: false,
        enableContours: false,
        enableLandmarks: false,
        enableClassification: false,
        minFaceSize: 0.20,
      ),
    );
    _initFrontCamera();
  }

  Future<void> _initFrontCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _errorMessage = 'No camera found on this device.';
          });
        }
        return;
      }

      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      _frontCamera = front;

      // Use the device's highest supported camera resolution (with fallback
      // to veryHigh only if a specific device rejects max).
      CameraController? controller;
      for (final preset in const [
        ResolutionPreset.max,
        ResolutionPreset.veryHigh,
      ]) {
        final candidate = CameraController(
          front,
          preset,
          enableAudio: false,
          imageFormatGroup: Platform.isAndroid
              ? ImageFormatGroup.nv21
              : ImageFormatGroup.bgra8888,
        );
        try {
          await candidate.initialize();
          controller = candidate;
          break;
        } catch (_) {
          await candidate.dispose();
        }
      }

      if (controller == null) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Unable to initialize camera at high resolution.';
          });
        }
        return;
      }

      try {
        await controller.setExposureMode(ExposureMode.auto);
      } catch (_) {}
      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {}

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _isInitialized = true;
      });

      await _startQualityStream();
    } catch (e) {
      debugPrint('Camera initialization error: $e');
      if (mounted) {
        setState(() {
          _errorMessage = 'Unable to access camera.';
        });
      }
    }
  }

  Future<void> _startQualityStream() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isStreamingImages) return;

    try {
      await controller.startImageStream(_onCameraImage);
    } catch (e) {
      debugPrint('Image stream start warning: $e');
    }
  }

  Future<void> _stopQualityStream() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (!controller.value.isStreamingImages) return;

    try {
      await controller.stopImageStream();
    } catch (_) {}
  }

  Future<void> _onCameraImage(CameraImage image) async {
    if (!mounted ||
        _isProcessingFrame ||
        _isCapturing ||
        _capturedImage != null) {
      return;
    }

    _isProcessingFrame = true;

    try {
      final inputImage = _toInputImage(image);
      if (inputImage == null) return;

      final faces = await _faceDetector.processImage(inputImage);
      if (!mounted || _capturedImage != null) return;

      if (faces.isEmpty) {
        final double centerBrightness = _measureRegionBrightness(image, null);
        if (centerBrightness < _minBrightness) {
          _updateGateState(
            stable: false,
            hint: 'Lighting is too dark. Move to a brighter area.',
          );
        } else {
          _updateGateState(
            stable: false,
            hint: 'Position your face inside the circle.',
          );
        }
        return;
      }

      if (faces.length > 1) {
        _updateGateState(
          stable: false,
          hint: 'Multiple faces detected. Ensure only you are in frame.',
        );
        return;
      }

      final face = faces.first;
      final bbox = face.boundingBox;

      final double faceBrightness = _measureRegionBrightness(image, bbox);
      if (faceBrightness < _minBrightness) {
        _updateGateState(
          stable: false,
          hint: 'Lighting is too dark. Face a light source or brighten screen.',
        );
        return;
      }
      if (faceBrightness > _maxBrightness) {
        _updateGateState(
          stable: false,
          hint: 'Lighting is too bright or backlit.',
        );
        return;
      }

      final int rotation = _frontCamera?.sensorOrientation ?? 0;
      final bool isRotated = rotation == 90 || rotation == 270;
      final double frameW =
          (isRotated ? image.height : image.width).toDouble();
      final double frameH =
          (isRotated ? image.width : image.height).toDouble();

      final double faceWidthRatio = bbox.width / frameW;
      final double centerXRatio = bbox.center.dx / frameW;
      final double centerYRatio = bbox.center.dy / frameH;

      if (faceWidthRatio < 0.24) {
        _updateGateState(
          stable: false,
          hint: 'Move slightly closer to the camera.',
        );
        return;
      }

      if (faceWidthRatio > 0.80) {
        _updateGateState(
          stable: false,
          hint: 'Move slightly farther from the camera.',
        );
        return;
      }

      if ((centerXRatio - 0.5).abs() > 0.18 ||
          (centerYRatio - 0.5).abs() > 0.20) {
        _updateGateState(
          stable: false,
          hint: 'Center your face inside the circle.',
        );
        return;
      }

      final double yaw = (face.headEulerAngleY ?? 0).abs();
      final double roll = (face.headEulerAngleZ ?? 0).abs();

      if (yaw > _maxYawDegrees || roll > _maxRollDegrees) {
        _updateGateState(
          stable: false,
          hint: 'Look directly straight at the camera.',
        );
        return;
      }

      _updateGateState(
        stable: true,
        hint: _stableFrames + 1 >= _requiredStableFrames
            ? 'Ready — tap Capture Photo'
            : 'Hold steady...',
      );
    } catch (e) {
      debugPrint('Frame quality check error: $e');
    } finally {
      _isProcessingFrame = false;
    }
  }

  void _updateGateState({required bool stable, required String hint}) {
    if (!mounted) return;
    final int nextStable = stable
        ? (_stableFrames + 1).clamp(0, _requiredStableFrames)
        : 0;

    if (nextStable != _stableFrames || hint != _statusHint) {
      setState(() {
        _stableFrames = nextStable;
        _statusHint = hint;
      });
    }
  }

  double _measureRegionBrightness(CameraImage image, Rect? rotatedFaceBox) {
    if (image.planes.isEmpty) return 128.0;
    final Uint8List bytes = image.planes.first.bytes;
    if (bytes.isEmpty) return 128.0;

    final int w = image.width;
    final int h = image.height;
    final int bytesPerRow = image.planes.first.bytesPerRow;

    final int startX = (w * 0.25).round();
    final int endX = (w * 0.75).round();
    final int startY = (h * 0.25).round();
    final int endY = (h * 0.75).round();

    int sum = 0;
    int count = 0;

    if (image.format.group == ImageFormatGroup.bgra8888) {
      for (int y = startY; y < endY; y += 8) {
        final int rowOffset = y * bytesPerRow;
        for (int x = startX; x < endX; x += 8) {
          final int idx = rowOffset + x * 4;
          if (idx + 2 < bytes.length) {
            sum += (bytes[idx] + bytes[idx + 1] + bytes[idx + 2]) ~/ 3;
            count++;
          }
        }
      }
    } else {
      for (int y = startY; y < endY; y += 8) {
        final int rowOffset = y * bytesPerRow;
        for (int x = startX; x < endX; x += 8) {
          final int idx = rowOffset + x;
          if (idx < bytes.length) {
            sum += bytes[idx];
            count++;
          }
        }
      }
    }

    return count == 0 ? 128.0 : sum / count;
  }

  InputImage? _toInputImage(CameraImage image) {
    final camera = _frontCamera;
    if (camera == null) return null;

    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    if (image.planes.isEmpty) return null;

    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Future<void> _capturePhoto() async {
    final controller = _cameraController;
    if (_isCapturing ||
        controller == null ||
        !controller.value.isInitialized ||
        _stableFrames < _requiredStableFrames) {
      return;
    }

    setState(() {
      _isCapturing = true;
    });

    try {
      await _stopQualityStream();

      final XFile rawFile = await controller.takePicture();
      final XFile normalizedFile = await _normalizeFrontCapture(rawFile);

      if (mounted) {
        setState(() {
          _capturedImage = normalizedFile;
        });
      }
    } catch (e) {
      debugPrint('Photo capture error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to capture photo. Please try again.'),
          ),
        );
        await _startQualityStream();
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
        });
      }
    }
  }

  Future<XFile> _normalizeFrontCapture(XFile rawFile) async {
    try {
      final bytes = await rawFile.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return rawFile;

      final baked = img.bakeOrientation(decoded);
      final unmirrored = img.flipHorizontal(baked);

      double lumaSum = 0;
      int samples = 0;
      final int stepY = (unmirrored.height ~/ 40).clamp(4, 32);
      final int stepX = (unmirrored.width ~/ 40).clamp(4, 32);
      for (int y = unmirrored.height ~/ 4;
          y < (unmirrored.height * 3) ~/ 4;
          y += stepY) {
        for (int x = unmirrored.width ~/ 4;
            x < (unmirrored.width * 3) ~/ 4;
            x += stepX) {
          final pixel = unmirrored.getPixel(x, y);
          lumaSum += (pixel.r + pixel.g + pixel.b) / 3.0;
          samples++;
        }
      }
      final double avgLuma = samples > 0 ? lumaSum / samples : 128.0;

      img.Image finalImage = unmirrored;
      if (avgLuma < 85.0) {
        final double gain = (85.0 / avgLuma.clamp(25.0, 85.0)).clamp(1.0, 1.8);
        finalImage = img.adjustColor(
          unmirrored,
          brightness: gain,
          gamma: 0.90,
        );
      }

      // Preserve full sensor dimensions at maximum JPEG quality
      final encoded = img.encodeJpg(finalImage, quality: 100);

      await File(rawFile.path).writeAsBytes(encoded, flush: true);
      return rawFile;
    } catch (_) {
      return rawFile;
    }
  }

  Future<void> _retakePhoto() async {
    setState(() {
      _capturedImage = null;
      _stableFrames = 0;
      _statusHint = 'Center your face inside the circle';
    });
    await _startQualityStream();
  }

  void _confirmPhoto() {
    if (_capturedImage != null) {
      Navigator.of(context).pop(_capturedImage);
    }
  }

  @override
  void dispose() {
    _stopQualityStream();
    _cameraController?.dispose();
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isReady = _stableFrames >= _requiredStableFrames;
    final double progress =
        (_stableFrames / _requiredStableFrames).clamp(0.0, 1.0);
    final int progressPct = (progress * 100).round();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFE2E8F0)),
        ),
        title: Text(
          _capturedImage == null ? 'Take Profile Photo' : 'Review Photo',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            children: [
              const Text(
                'Position your face inside the circle in good lighting. Capture unlocks when alignment stabilizes.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: Color(0xFF475569),
                ),
              ),
              const Spacer(),
              Container(
                width: 280,
                height: 280,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(
                    color: _capturedImage != null || isReady
                        ? const Color(0xFF16A34A)
                        : const Color(0xFFCBD5E1),
                    width: 3,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x120F172A),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Container(
                    color: const Color(0xFF0F172A),
                    child: _capturedImage != null
                        ? Image.file(
                            File(_capturedImage!.path),
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            width: double.infinity,
                            height: double.infinity,
                          )
                        : (_isInitialized && _cameraController != null
                            ? _buildUndistortedPreview(_cameraController!)
                            : Center(
                                child: _errorMessage != null
                                    ? Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: Text(
                                          _errorMessage!,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      )
                                    : const CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.5,
                                      ),
                              )),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (_capturedImage == null) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Alignment & Lighting',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF334155),
                            ),
                          ),
                          Text(
                            '$progressPct%',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isReady
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 7,
                          backgroundColor: const Color(0xFFE2E8F0),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isReady
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF2563EB),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isReady
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isReady
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFFDE68A),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isReady
                            ? Icons.check_circle_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color: isReady
                            ? const Color(0xFF15803D)
                            : const Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _statusHint,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isReady
                                ? const Color(0xFF15803D)
                                : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Spacer(),
              if (_capturedImage == null)
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF334155),
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed:
                              (_isInitialized && !_isCapturing && isReady)
                                  ? _capturePhoto
                                  : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            disabledBackgroundColor: const Color(0xFFCBD5E1),
                            disabledForegroundColor: const Color(0xFF64748B),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: _isCapturing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.camera_alt_rounded, size: 18),
                          label: Text(
                            _isCapturing ? 'Capturing...' : 'Capture Photo',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton.icon(
                          onPressed: _retakePhoto,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF334155),
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text(
                            'Retake',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed: _confirmPhoto,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text(
                            'Use This Photo',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUndistortedPreview(CameraController controller) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return CameraPreview(controller);
    }

    final double width = previewSize.height;
    final double height = previewSize.width;

    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: width,
          height: height,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}