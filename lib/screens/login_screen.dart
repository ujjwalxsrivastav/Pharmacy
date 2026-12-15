import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';
import '../services/email_otp_service.dart';
import '../services/phone_otp_service.dart';
import '../utils/india_locations.dart';
import '../widgets/map_location_picker.dart';
import 'package:latlong2/latlong.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  // ─── Mode ────────────────────────────────────────────
  bool _isSignUp = false;

  // ─── Form ────────────────────────────────────────────
  final _formKey = GlobalKey<FormState>();

  // shared
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  // sign-up only
  final _pharmacyNameCtrl = TextEditingController();
  final _ownerNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _pincodeCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _phoneCodeCtrl = TextEditingController();
  String? _state;
  String? _city;
  String? _area;
  // Store pickup point picked on the map at sign-up.
  LatLng? _storeLocation;

  // email OTP
  bool _otpSent = false;
  bool _emailVerified = false;
  bool _sendingOtp = false;
  bool _verifyingOtp = false;
  String _verifiedEmail = '';
  Timer? _resendTimer;
  int _resendSeconds = 0;

  // mobile OTP (Fast2SMS, sent by a Cloud Function)
  bool _phoneOtpSent = false;
  bool _phoneVerified = false;
  bool _sendingPhoneOtp = false;
  bool _verifyingPhoneOtp = false;
  String _verifiedPhone = '';
  Timer? _phoneResendTimer;
  int _phoneResendSeconds = 0;

  bool _obscure = true;
  bool _isLoading = false;

  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _emailCtrl.addListener(_onEmailChanged);
    _phoneCtrl.addListener(_onPhoneChanged);
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _fadeAnim =
        CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _emailCtrl.removeListener(_onEmailChanged);
    _phoneCtrl.removeListener(_onPhoneChanged);
    _resendTimer?.cancel();
    _phoneResendTimer?.cancel();
    _animCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _pharmacyNameCtrl.dispose();
    _ownerNameCtrl.dispose();
    _phoneCtrl.dispose();
    _pincodeCtrl.dispose();
    _otpCtrl.dispose();
    _phoneCodeCtrl.dispose();
    super.dispose();
  }

  /// A verified number stays verified only while the field still holds it.
  /// Editing the number clears the check, so the new number needs its code.
  void _onPhoneChanged() {
    if (!_phoneVerified) return;
    final typed = _phoneCtrl.text.trim();
    if (typed == _verifiedPhone) return;
    setState(() {
      _phoneVerified = false;
      _phoneOtpSent = false;
      _phoneCodeCtrl.clear();
      _phoneResendTimer?.cancel();
      _phoneResendSeconds = 0;
    });
  }

  void _toggleMode() {
    _animCtrl.reset();
    setState(() => _isSignUp = !_isSignUp);
    _animCtrl.forward();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Logo ──
                    Image.asset(
                      AppAssets.appLogo,
                      width: 72,
                      height: 72,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 20),
                    Text('Klinixy Pharmacy',
                        style: GoogleFonts.inter(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary)),
                    const SizedBox(height: 6),
                    Text(
                      _isSignUp
                          ? 'Register your pharmacy to get started'
                          : 'Sign in to manage your pharmacy',
                      style: GoogleFonts.inter(
                          fontSize: 14, color: colors.textSecondary),
                    ),
                    const SizedBox(height: 32),

                    // ── Sign-Up Extra Fields ──────────────────────────────
                    if (_isSignUp) ...[
                      _label('Pharmacy Name', colors),
                      _field(
                        controller: _pharmacyNameCtrl,
                        hint: 'Enter pharmacy name',
                        icon: Icons.local_pharmacy_outlined,
                        validator: (v) =>
                            v!.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 14),
                      _label('Owner Name', colors),
                      _field(
                        controller: _ownerNameCtrl,
                        hint: 'Enter owner full name',
                        icon: Icons.person_outline_rounded,
                        validator: (v) =>
                            v!.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 14),
                      _label('Mobile Number', colors),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _field(
                              controller: _phoneCtrl,
                              hint: '10-digit mobile number',
                              icon: Icons.phone_outlined,
                              keyboardType: TextInputType.phone,
                              validator: (v) {
                                final phone = v!.trim();
                                if (phone.isEmpty) return 'Required';
                                if (!RegExp(r'^[6-9]\d{9}$')
                                    .hasMatch(phone)) {
                                  return 'Enter a valid 10-digit mobile number';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: (_phoneVerified || _sendingPhoneOtp)
                                  ? null
                                  : _sendPhoneOtp,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _phoneVerified
                                    ? AppColors.success
                                    : AppColors.primary,
                                disabledBackgroundColor: _phoneVerified
                                    ? AppColors.success
                                    : colors.surfaceLight,
                                disabledForegroundColor: _phoneVerified
                                    ? Colors.white
                                    : colors.textHint,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16),
                              ),
                              child: _sendingPhoneOtp
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : Text(
                                      _phoneVerified ? 'Verified' : 'Verify',
                                      style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700),
                                    ),
                            ),
                          ),
                        ],
                      ),
                      if (_phoneVerified) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(Icons.verified_rounded,
                                size: 16, color: AppColors.success),
                            const SizedBox(width: 6),
                            Text(
                              'Mobile number verified',
                              style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.success),
                            ),
                          ],
                        ),
                      ] else if (_phoneOtpSent) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _phoneCodeCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                style: GoogleFonts.inter(
                                    color: colors.textPrimary,
                                    letterSpacing: 6,
                                    fontWeight: FontWeight.w700),
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.sms_outlined),
                                  hintText: 'SMS code',
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: 52,
                              child: ElevatedButton(
                                onPressed: _verifyingPhoneOtp
                                    ? null
                                    : _verifyPhoneOtp,
                                child: _verifyingPhoneOtp
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white),
                                      )
                                    : Text(
                                        'Confirm',
                                        style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700),
                                      ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _phoneResendSeconds > 0
                              ? Text(
                                  'Resend code in ${_phoneResendSeconds}s',
                                  style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: colors.textSecondary),
                                )
                              : TextButton(
                                  onPressed:
                                      _sendingPhoneOtp ? null : _resendPhoneOtp,
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    'Resend code',
                                    style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary),
                                  ),
                                ),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],

                    // ── Email + OTP ───────────────────────────────────────
                    _label('Email', colors),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _field(
                            controller: _emailCtrl,
                            hint: 'pharmacy@email.com',
                            icon: Icons.email_outlined,
                            keyboardType: TextInputType.emailAddress,
                            validator: _validateEmail,
                          ),
                        ),
                        if (_isSignUp) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: (_emailVerified || _sendingOtp)
                                  ? null
                                  : _sendOtp,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _emailVerified
                                    ? AppColors.success
                                    : AppColors.primary,
                                disabledBackgroundColor: _emailVerified
                                    ? AppColors.success
                                    : colors.surfaceLight,
                                disabledForegroundColor: _emailVerified
                                    ? Colors.white
                                    : colors.textHint,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16),
                              ),
                              child: _sendingOtp
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : Text(
                                      _emailVerified ? 'Verified' : 'Verify',
                                      style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700),
                                    ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (_isSignUp) ...[
                      if (_emailVerified) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(Icons.verified_rounded,
                                size: 16, color: AppColors.success),
                            const SizedBox(width: 6),
                            Text(
                              'Email verified',
                              style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.success),
                            ),
                          ],
                        ),
                      ] else if (_otpSent) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _otpCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                style: GoogleFonts.inter(
                                    color: colors.textPrimary,
                                    letterSpacing: 6,
                                    fontWeight: FontWeight.w700),
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.password_rounded),
                                  hintText: '6-digit code',
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: 52,
                              child: ElevatedButton(
                                onPressed: _verifyingOtp ? null : _verifyOtp,
                                child: _verifyingOtp
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white),
                                      )
                                    : Text(
                                        'Confirm',
                                        style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700),
                                      ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _resendSeconds > 0
                              ? Text(
                                  'Resend code in ${_resendSeconds}s',
                                  style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: colors.textSecondary),
                                )
                              : TextButton(
                                  onPressed: _sendingOtp ? null : _resendOtp,
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    'Resend code',
                                    style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary),
                                  ),
                                ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 14),

                    // ── Password ──────────────────────────────────────────
                    _label('Password', colors),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscure,
                      style: GoogleFonts.inter(color: colors.textPrimary),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.lock_outlined),
                        hintText: 'At least 6 characters',
                        suffixIcon: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) {
                        if (v!.isEmpty) return 'Required';
                        if (_isSignUp && v.length < 6) {
                          return 'Min 6 characters';
                        }
                        return null;
                      },
                    ),

                    // ── Address of the pharmacy (sign-up only) ────────────
                    if (_isSignUp) ...[
                      const SizedBox(height: 14),
                      _label('State', colors),
                      _dropdown(
                        value: _state,
                        hint: 'Select state',
                        icon: Icons.map_outlined,
                        items: IndiaLocations.states,
                        onChanged: (v) => setState(() {
                          _state = v;
                          _city = null;
                          _area = null;
                        }),
                      ),
                      const SizedBox(height: 14),
                      _label('City', colors),
                      _dropdown(
                        value: _city,
                        hint: _state == null
                            ? 'Select state first'
                            : 'Select city',
                        icon: Icons.location_city_outlined,
                        items: IndiaLocations.citiesFor(_state),
                        onChanged: (v) => setState(() {
                          _city = v;
                          _area = null;
                        }),
                      ),
                      const SizedBox(height: 14),
                      _label('Area', colors),
                      _dropdown(
                        value: _area,
                        hint: _city == null
                            ? 'Select city first'
                            : 'Select area',
                        icon: Icons.place_outlined,
                        items: IndiaLocations.areasFor(_city),
                        onChanged: (v) => setState(() => _area = v),
                      ),
                      const SizedBox(height: 14),
                      _label('Store location on map *', colors),
                      MapLocationPicker(
                        value: _storeLocation,
                        onPicked: (point) =>
                            setState(() => _storeLocation = point),
                      ),
                      const SizedBox(height: 14),
                      _label('Pincode', colors),
                      _field(
                        controller: _pincodeCtrl,
                        hint: '6-digit pincode',
                        icon: Icons.pin_drop_outlined,
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final pin = v!.trim();
                          if (pin.isEmpty) return 'Required';
                          if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
                            return 'Enter a valid 6-digit pincode';
                          }
                          return null;
                        },
                      ),
                    ],

                    if (!_isSignUp) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _showForgotPasswordDialog,
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Forgot password?',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),

                    // ── Submit Button ─────────────────────────────────────
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _submit,
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Text(
                                _isSignUp ? 'Register Pharmacy' : 'Sign In',
                                style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600),
                              ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // ── Toggle ────────────────────────────────────────────
                    Center(
                      child: GestureDetector(
                        onTap: _toggleMode,
                        child: RichText(
                          text: TextSpan(
                            style: GoogleFonts.inter(
                                fontSize: 14, color: colors.textSecondary),
                            children: [
                              TextSpan(
                                  text: _isSignUp
                                      ? 'Already registered? '
                                      : "Don't have an account? "),
                              TextSpan(
                                text: _isSignUp ? 'Sign In' : 'Register',
                                style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Widget _label(String text, AppColors colors) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary)),
      );

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        prefixIcon: Icon(icon),
        hintText: hint,
      ),
      validator: validator,
    );
  }

  Widget _dropdown({
    required String? value,
    required String hint,
    required IconData icon,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      hint: Text(hint),
      decoration: InputDecoration(
        prefixIcon: Icon(icon),
      ),
      items: items
          .map((item) => DropdownMenuItem<String>(
                value: item,
                child: Text(item, overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: onChanged,
      validator: (v) => v == null ? 'Required' : null,
    );
  }

  String? _validateEmail(String? value) {
    final email = value!.trim();
    if (email.isEmpty) return 'Required';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'Invalid email';
    }
    return null;
  }

  void _onEmailChanged() {
    if (!_isSignUp) return;
    final email = _emailCtrl.text.trim().toLowerCase();
    if (_emailVerified && email != _verifiedEmail) {
      setState(() {
        _emailVerified = false;
        _verifiedEmail = '';
        _otpSent = false;
        _otpCtrl.clear();
      });
    }
  }

  void _snack(String message, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: color ?? AppColors.error,
    ));
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    _resendSeconds = 60;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) timer.cancel();
      });
    });
  }

  Future<void> _sendOtp() async {
    final email = _emailCtrl.text.trim();
    final error = _validateEmail(email);
    if (error != null) {
      _snack(error);
      return;
    }

    setState(() => _sendingOtp = true);
    try {
      await ref.read(emailOtpServiceProvider).sendOtp(email);
      if (!mounted) return;
      setState(() {
        _otpSent = true;
        _emailVerified = false;
        _otpCtrl.clear();
        _startResendTimer();
      });
      _snack('Verification code sent to $email. Check your inbox.',
          color: AppColors.success);
    } on EmailOtpException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _sendingOtp = false);
    }
  }

  Future<void> _resendOtp() async {
    setState(() {
      _otpSent = false;
      _otpCtrl.clear();
    });
    await _sendOtp();
  }

  Future<void> _verifyOtp() async {
    final email = _emailCtrl.text.trim();
    final code = _otpCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _snack('Enter the 6-digit code from the email.');
      return;
    }

    setState(() => _verifyingOtp = true);
    try {
      await ref
          .read(emailOtpServiceProvider)
          .verifyOtp(email: email, code: code);
      if (!mounted) return;
      setState(() {
        _emailVerified = true;
        _verifiedEmail = email.toLowerCase();
        _otpSent = false;
        _resendTimer?.cancel();
        _resendSeconds = 0;
      });
      _snack('Email verified.', color: AppColors.success);
    } on EmailOtpException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _verifyingOtp = false);
    }
  }

  void _startPhoneResendTimer() {
    _phoneResendTimer?.cancel();
    _phoneResendSeconds = 60;
    _phoneResendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _phoneResendSeconds--;
        if (_phoneResendSeconds <= 0) timer.cancel();
      });
    });
  }

  /// Sends the 6-digit SMS code to the number in the mobile field.
  Future<void> _sendPhoneOtp() async {
    final phone = _phoneCtrl.text.trim();
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
      _snack('Enter a valid 10-digit mobile number.');
      return;
    }

    setState(() => _sendingPhoneOtp = true);
    try {
      await ref.read(phoneOtpServiceProvider).sendOtp(phone);
      if (!mounted) return;
      setState(() {
        _phoneOtpSent = true;
        _phoneVerified = false;
        _phoneCodeCtrl.clear();
        _startPhoneResendTimer();
      });
      _snack('Verification code sent by SMS to $phone.',
          color: AppColors.success);
    } on PhoneOtpException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _sendingPhoneOtp = false);
    }
  }

  Future<void> _resendPhoneOtp() async {
    setState(() {
      _phoneOtpSent = false;
      _phoneCodeCtrl.clear();
    });
    await _sendPhoneOtp();
  }

  Future<void> _verifyPhoneOtp() async {
    final phone = _phoneCtrl.text.trim();
    final code = _phoneCodeCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _snack('Enter the 6-digit code from the SMS.');
      return;
    }

    setState(() => _verifyingPhoneOtp = true);
    try {
      await ref
          .read(phoneOtpServiceProvider)
          .verifyOtp(phone: phone, code: code);
      if (!mounted) return;
      setState(() {
        _phoneVerified = true;
        _verifiedPhone = phone;
        _phoneOtpSent = false;
        _phoneResendTimer?.cancel();
        _phoneResendSeconds = 0;
      });
      _snack('Mobile number verified.', color: AppColors.success);
    } on PhoneOtpException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _verifyingPhoneOtp = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    // TEMPORARY TEST MODE: the email + mobile OTP checks at sign-up are
    // off. Code kept for later; turn on via
    // AuthService.registrationVerificationEnabled.
    final verificationOff = !AuthService.registrationVerificationEnabled;
    if (_isSignUp && !verificationOff && !_emailVerified) {
      _snack('Verify your email before you register.');
      return;
    }
    if (_isSignUp && !verificationOff && !_phoneVerified) {
      _snack('Verify your mobile number before you register.');
      return;
    }
    if (_isSignUp && _storeLocation == null) {
      _snack('Tap the map to set your store pickup location before you register.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      if (_isSignUp) {
        await ref.read(authServiceProvider).signUp(
              email: _emailCtrl.text,
              password: _passCtrl.text,
              pharmacyName: _pharmacyNameCtrl.text,
              handlerName: _ownerNameCtrl.text,
              phone: _phoneCtrl.text,
              state: _state!,
              pincode: _pincodeCtrl.text,
              city: _city!,
              area: _area!,
              latitude: _storeLocation?.latitude,
              longitude: _storeLocation?.longitude,
            );
      } else {
        await ref.read(authServiceProvider).signIn(
              _emailCtrl.text,
              _passCtrl.text,
            );
      }
    } on PharmacyAuthException catch (e) {
      // Admin / customer account tried to use the pharmacy app.
      _snack(e.message);
    } on Exception catch (e) {
      _snack(_friendlyError(e.toString()));
    }
    if (mounted) setState(() => _isLoading = false);
  }

  String _friendlyError(String raw) {
    if (raw.contains('email-already-in-use')) {
      return 'This email is already registered. Please sign in.';
    }
    if (raw.contains('user-not-found') || raw.contains('wrong-password') || raw.contains('invalid-credential')) {
      return 'Incorrect email or password.';
    }
    if (raw.contains('weak-password')) return 'Password is too weak.';
    if (raw.contains('network-request-failed')) {
      return 'No internet connection.';
    }
    return 'Something went wrong. Please try again.';
  }

  void _showForgotPasswordDialog() {
    final resetEmailCtrl = TextEditingController(text: _emailCtrl.text.trim());
    bool isSending = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text('Reset Password',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 18)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter your registered pharmacy email to receive password reset instructions. Admin and customer emails cannot reset here.',
                    style: GoogleFonts.inter(fontSize: 13, color: Colors.grey[600]),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: resetEmailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSending ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSending
                      ? null
                      : () async {
                          final email = resetEmailCtrl.text.trim();
                          if (email.isEmpty || !email.contains('@')) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Please enter a valid email address'),
                                backgroundColor: AppColors.error,
                              ),
                            );
                            return;
                          }

                          setDlgState(() => isSending = true);
                          try {
                            await ref.read(authServiceProvider).sendPasswordReset(email);
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Password reset link sent to $email! Check your inbox.'),
                                  backgroundColor: AppColors.success,
                                ),
                              );
                            }
                          } on PharmacyAuthException catch (e) {
                            // Not a pharmacy email: no link was sent.
                            if (ctx.mounted) {
                              setDlgState(() => isSending = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(e.message),
                                  backgroundColor: AppColors.error,
                                ),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDlgState(() => isSending = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Error: ${e.toString()}'),
                                  backgroundColor: AppColors.error,
                                ),
                              );
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: isSending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Send Reset Link'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
