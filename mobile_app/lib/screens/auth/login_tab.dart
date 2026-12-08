import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_colors.dart';
import '../../services/auth_service.dart';
import '../home/home_screen.dart';

class LoginTab extends StatefulWidget {
  const LoginTab({super.key});

  @override
  State<LoginTab> createState() => _LoginTabState();
}

class _LoginTabState extends State<LoginTab> {
  static const Color _errorAccent = Color(0xFFE11D48);
  static const Color _errorSurface = Color(0xFFFFF1F2);
  static const Color _errorText = Color(0xFF9F1239);

  final studentNumberController = TextEditingController();
  final passwordController = TextEditingController();

  bool rememberMe = false;
  bool hidePassword = true;
  bool loading = false;

  String? _studentIdError;
  String? _passwordError;
  String? _generalError;

  @override
  void dispose() {
    studentNumberController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  String _cleanServerError(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'^Exception:\s*', caseSensitive: false), '')
        .trim();

    if (cleaned.isEmpty) {
      return 'Something went wrong. Please try again.';
    }

    final lower = cleaned.toLowerCase();
    if (lower.contains('credentials') ||
        lower.contains('unauthorized') ||
        lower.contains('invalid') ||
        lower.contains('password')) {
      return 'The student ID or password you entered is incorrect.';
    }

    if (lower.contains('socket') ||
        lower.contains('connection') ||
        lower.contains('timeout') ||
        lower.contains('network')) {
      return 'Unable to connect. Check your internet and try again.';
    }

    return cleaned;
  }

  Future<void> login() async {
    if (loading) return;

    FocusScope.of(context).unfocus();

    final studentNumber = studentNumberController.text.trim();
    final password = passwordController.text;

    String? idErr;
    String? passErr;

    if (studentNumber.isEmpty) {
      idErr = 'Please enter your student ID.';
    } else if (!RegExp(r'^\d{2}-\d{6}$').hasMatch(studentNumber)) {
      idErr = 'Enter a valid 8-digit ID (e.g., 12-345678).';
    }

    if (password.isEmpty) {
      passErr = 'Please enter your password.';
    }

    if (idErr != null || passErr != null) {
      setState(() {
        _studentIdError = idErr;
        _passwordError = passErr;
        _generalError = null;
      });
      return;
    }

    setState(() {
      loading = true;
      _studentIdError = null;
      _passwordError = null;
      _generalError = null;
    });

    final result = await AuthService.instance.login(
      studentNumber: studentNumber,
      password: password,
    );

    if (!mounted) return;

    setState(() {
      loading = false;
    });

    if (!result.success) {
      setState(() {
        _generalError = _cleanServerError(result.message);
      });
      return;
    }

    if (result.isOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Signed in with cached offline session.',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
          backgroundColor: AppColors.navy,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const HomeScreen(),
      ),
      (route) => false,
    );
  }

  Widget _buildRoundedInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
    String? errorText,
    TextInputType keyboardType = TextInputType.text,
    TextInputAction textInputAction = TextInputAction.next,
    List<TextInputFormatter>? inputFormatters,
    bool obscureText = false,
    Widget? prefixIcon,
    Widget? suffixIcon,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    final hasError = errorText != null && errorText.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            inputFormatters: inputFormatters,
            obscureText: obscureText,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Colors.black87,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                fontSize: 13,
                color: Color(0xFF94A3B8),
              ),
              prefixIcon: prefixIcon,
              suffixIcon: suffixIcon,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 14,
              ),
              filled: true,
              fillColor: Colors.white,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide(
                  color: hasError ? _errorAccent : const Color(0xFFCBD5E1),
                  width: 1.2,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide(
                  color: hasError ? _errorAccent : AppColors.gold,
                  width: 1.6,
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: Alignment.topLeft,
          child: hasError
              ? Padding(
                  padding: const EdgeInsets.only(left: 16, top: 5),
                  child: Text(
                    errorText,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: _errorAccent,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildGeneralErrorNotice(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: _errorSurface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 22,
            decoration: BoxDecoration(
              color: _errorAccent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: _errorText,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _generalError = null),
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.only(left: 8, top: 2, bottom: 2),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: _errorText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRoundedInputField(
            label: 'Student ID',
            hint: '12-345678',
            controller: studentNumberController,
            errorText: _studentIdError,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [
              _StudentIdInputFormatter(),
            ],
            prefixIcon: Icon(
              Icons.tag_rounded,
              size: 18,
              color: _studentIdError != null
                  ? _errorAccent
                  : AppColors.textMuted,
            ),
            onChanged: (_) {
              if (_studentIdError != null || _generalError != null) {
                setState(() {
                  _studentIdError = null;
                  _generalError = null;
                });
              }
            },
          ),
          const SizedBox(height: 18),
          _buildRoundedInputField(
            label: 'Password',
            hint: 'Enter your Password',
            controller: passwordController,
            errorText: _passwordError,
            obscureText: hidePassword,
            textInputAction: TextInputAction.done,
            prefixIcon: Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: _passwordError != null
                  ? _errorAccent
                  : AppColors.textMuted,
            ),
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  hidePassword = !hidePassword;
                });
              },
              icon: Icon(
                hidePassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 18,
                color: AppColors.textMuted,
              ),
            ),
            onChanged: (_) {
              if (_passwordError != null || _generalError != null) {
                setState(() {
                  _passwordError = null;
                  _generalError = null;
                });
              }
            },
            onSubmitted: (_) => login(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: rememberMe,
                  activeColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  onChanged: (value) {
                    setState(() {
                      rememberMe = value ?? false;
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Remember me',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {},
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Forgot password?',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: _generalError != null
                ? Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _buildGeneralErrorNotice(_generalError!),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: loading ? null : login,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.navy,
                disabledBackgroundColor: const Color(0xFFCBD5E1),
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Log in',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudentIdInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 8) {
      digits = digits.substring(0, 8);
    }

    // Count how many digits appeared before the user's cursor in newValue
    final rawCursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, rawCursor)
        .replaceAll(RegExp(r'\D'), '')
        .length
        .clamp(0, digits.length);

    final formatted = digits.length <= 2
        ? digits
        : '${digits.substring(0, 2)}-${digits.substring(2)}';

    // Map digit offset back to formatted string index (accounting for '-')
    final newCursor =
        digitsBeforeCursor <= 2 ? digitsBeforeCursor : digitsBeforeCursor + 1;

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: newCursor.clamp(0, formatted.length),
      ),
    );
  }
}