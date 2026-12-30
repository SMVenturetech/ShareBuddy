import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_client.dart';
import '../state/app_providers.dart';
import '../utils/ui_helpers.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _isRegister = false;
  bool _signupCodeSent = false;
  bool _obscurePassword = true;
  String? _signupInfo;
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _upiCtrl.dispose();
    _whatsappCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendSignupOtp() async {
    final notifier = ref.read(authProvider.notifier);
    final msg = await notifier.sendSignupOtp(
      _nameCtrl.text.trim(),
      _emailCtrl.text.trim(),
    );
    if (msg != null && mounted) {
      setState(() {
        _signupCodeSent = true;
        _signupInfo = msg;
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(authProvider.notifier);
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (_isRegister && !_signupCodeSent) {
      await _sendSignupOtp();
      return;
    }

    final ok = _isRegister
        ? await notifier.register(
            _nameCtrl.text.trim(),
            email,
            password,
            _otpCtrl.text.trim(),
            upiId: _upiCtrl.text.trim(),
            whatsappPhone: _whatsappCtrl.text.trim(),
          )
        : await notifier.login(email, password);

    if (ok && mounted) {
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
    }
  }

  Future<void> _signInWithGoogle() async {
    final ok = await ref.read(authProvider.notifier).loginWithGoogle();
    if (ok && mounted) {
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
    }
  }

  Future<void> _openEmailOtpSheet() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EmailOtpLoginSheet(initialEmail: _emailCtrl.text.trim()),
    );
    if (ok == true && mounted) {
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
    }
  }

  Future<void> _openForgotPasswordSheet() async {
    final resetEmail = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ForgotPasswordSheet(
        api: ref.read(apiClientProvider),
        initialEmail: _emailCtrl.text.trim(),
      ),
    );
    if (resetEmail != null && mounted) {
      _emailCtrl.text = resetEmail;
      _passwordCtrl.clear();
      ref.read(authProvider.notifier).clearError();
      setState(() => _isRegister = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password updated. You can now log in with your new password.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: colors.border),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F2752).withOpacity(0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Image.asset(
                          'assets/icon/login_logo.png',
                          height: 66,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          semanticLabel: 'XpenseSplit',
                          errorBuilder: (_, __, ___) => const Text(
                            'XpenseSplit',
                            style: TextStyle(
                              color: Color(0xFF0F2752),
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Split expenses effortlessly',
                          style: TextStyle(
                            color: Color(0xFF475569),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colors.pillBg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    ref.read(authProvider.notifier).clearError();
                                    setState(() {
                                      _isRegister = false;
                                      _signupCodeSent = false;
                                      _signupInfo = null;
                                      _otpCtrl.clear();
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    decoration: BoxDecoration(
                                      color: !_isRegister ? colors.card : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'Log In',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: !_isRegister
                                            ? colors.textPrimary
                                            : colors.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    ref.read(authProvider.notifier).clearError();
                                    setState(() => _isRegister = true);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _isRegister ? colors.card : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'Sign Up',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _isRegister
                                            ? colors.textPrimary
                                            : colors.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Form(
                          key: _formKey,
                          child: Column(
                            children: [
                              if (_isRegister) ...[
                                TextFormField(
                                  controller: _nameCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: InputDecoration(
                                    labelText: 'Full Name',
                                    prefixIcon: const Icon(Icons.person_outline_rounded),
                                    filled: true,
                                    fillColor: colors.inputFill,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                  ),
                                  validator: (v) {
                                    if (_isRegister && (v == null || v.trim().length < 2)) {
                                      return 'Enter at least 2 characters';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 14),
                              ],
                              TextFormField(
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                decoration: InputDecoration(
                                  labelText: 'Email Address',
                                  prefixIcon: const Icon(Icons.email_outlined),
                                  filled: true,
                                  fillColor: colors.inputFill,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                ),
                                validator: (v) {
                                  if (v == null || !v.contains('@')) {
                                    return 'Enter a valid email';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                                  filled: true,
                                  fillColor: colors.inputFill,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                    ),
                                    onPressed: () =>
                                        setState(() => _obscurePassword = !_obscurePassword),
                                  ),
                                ),
                                validator: (v) {
                                  if (v == null || v.length < 6) {
                                    return 'Password must be at least 6 characters';
                                  }
                                  return null;
                                },
                              ),
                              if (_isRegister) ...[
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _upiCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: InputDecoration(
                                    labelText: 'Primary UPI ID (optional)',
                                    hintText: 'e.g. name@okicici',
                                    helperText: 'Friends use this to pay you via GPay / UPI',
                                    prefixIcon: const Icon(Icons.account_balance_wallet_outlined),
                                    filled: true,
                                    fillColor: colors.inputFill,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                  ),
                                  validator: (v) {
                                    final raw = (v ?? '').trim();
                                    if (raw.isEmpty) return null;
                                    if (!RegExp(r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9.-]{2,}$')
                                        .hasMatch(raw)) {
                                      return 'Enter a valid UPI ID (e.g. name@okicici)';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _whatsappCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    labelText: 'WhatsApp Number (optional)',
                                    hintText: 'e.g. +91 98765 43210',
                                    helperText: 'Receive chai / trip / circle bill statements on WhatsApp',
                                    prefixIcon: const Icon(Icons.chat_outlined),
                                    filled: true,
                                    fillColor: colors.inputFill,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                  ),
                                  validator: (v) {
                                    final raw = (v ?? '').trim();
                                    if (raw.isEmpty) return null;
                                    final cleaned = raw.replaceAll(RegExp(r'[\s\-()]'), '');
                                    if (!RegExp(r'^\+?\d{10,15}$').hasMatch(cleaned)) {
                                      return 'Enter a valid 10-15 digit phone number';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                              if (_isRegister && _signupCodeSent) ...[
                                const SizedBox(height: 14),
                                if (_signupInfo != null)
                                  Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: colors.emeraldBg,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: colors.emeraldBorder),
                                    ),
                                    child: Text(
                                      _signupInfo!,
                                      style: TextStyle(
                                        color: colors.emeraldText,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                TextFormField(
                                  controller: _otpCtrl,
                                  keyboardType: TextInputType.number,
                                  maxLength: 6,
                                  decoration: InputDecoration(
                                    labelText: '6-Digit Verification Code',
                                    counterText: '',
                                    prefixIcon: const Icon(Icons.verified_user_outlined),
                                    filled: true,
                                    fillColor: colors.inputFill,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide(color: colors.border),
                                    ),
                                  ),
                                  validator: (v) {
                                    if (_isRegister &&
                                        _signupCodeSent &&
                                        !RegExp(r'^\d{6}$').hasMatch((v ?? '').trim())) {
                                      return 'Enter the 6-digit code from your email';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    TextButton(
                                      onPressed: auth.busy
                                          ? null
                                          : () {
                                              ref.read(authProvider.notifier).clearError();
                                              setState(() {
                                                _signupCodeSent = false;
                                                _signupInfo = null;
                                                _otpCtrl.clear();
                                              });
                                            },
                                      style: TextButton.styleFrom(
                                        foregroundColor: colors.textSecondary,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      child: const Text('Change email',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                    TextButton(
                                      onPressed: auth.busy ? null : _sendSignupOtp,
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppPalette.emerald600,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      child: const Text(
                                        'Resend code',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (!_isRegister)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: auth.busy ? null : _openForgotPasswordSheet,
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppPalette.emerald600,
                                      padding: const EdgeInsets.only(top: 6, right: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text(
                                      'Forgot password?',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (auth.error != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.dangerBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.dangerBorder),
                            ),
                            child: Text(
                              auth.error!,
                              style: TextStyle(
                                color: colors.dangerText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: auth.busy ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppPalette.emerald600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: auth.busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _isRegister
                                      ? (_signupCodeSent
                                          ? 'Verify & Create Account'
                                          : 'Send Verification Code')
                                      : 'Log In',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(child: Divider(color: colors.divider)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                'OR QUICK SIGN IN',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                            Expanded(child: Divider(color: colors.divider)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: auth.busy ? null : _signInWithGoogle,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            side: BorderSide(color: colors.border),
                            backgroundColor: colors.cardAlt,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: colors.border),
                                ),
                                child: const Text(
                                  'G',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF4285F4),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Continue with Google (Gmail)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: auth.busy ? null : _openEmailOtpSheet,
                          icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                          label: const Text(
                            'Sign in with 1-Time Email Code',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppPalette.emerald600,
                            side: BorderSide(color: colors.emeraldBorder),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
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
        ),
      ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14, top: 6),
              child: Text(
                'A PRODUCT OF SMVENTURE',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.4,
                  color: colors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmailOtpLoginSheet extends ConsumerStatefulWidget {
  final String initialEmail;

  const _EmailOtpLoginSheet({required this.initialEmail});

  @override
  ConsumerState<_EmailOtpLoginSheet> createState() => _EmailOtpLoginSheetState();
}

class _EmailOtpLoginSheetState extends ConsumerState<_EmailOtpLoginSheet> {
  final _emailCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.initialEmail;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _nameCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final msg = await api.sendEmailLoginOtp(email: email, name: _nameCtrl.text.trim());
      if (mounted) {
        setState(() {
          _busy = false;
          _codeSent = true;
          _info = msg;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _verifyAndSignIn() async {
    final email = _emailCtrl.text.trim();
    final otp = _otpCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _error = 'Enter the 6-digit code sent to your email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await ref.read(authProvider.notifier).verifyEmailLoginOtp(
          email: email,
          otp: otp,
          name: _nameCtrl.text.trim(),
        );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = ref.read(authProvider).error ?? 'Invalid code.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Sign In with Email Code',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                ),
              ],
            ),
            Text(
              'Works for Outlook, Yahoo, iCloud, work emails & Gmail — no password required.',
              style: TextStyle(fontSize: 12, color: colors.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _emailCtrl,
              enabled: !_codeSent && !_busy,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'Email Address',
                prefixIcon: const Icon(Icons.email_outlined),
                filled: true,
                fillColor: colors.inputFill,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            if (!_codeSent) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Your Name (if new user)',
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  filled: true,
                  fillColor: colors.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              if (_info != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.emeraldBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.emeraldBorder),
                  ),
                  child: Text(
                    _info!,
                    style: TextStyle(
                      color: colors.emeraldText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              TextField(
                controller: _otpCtrl,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: '6-Digit Login Code',
                  counterText: '',
                  prefixIcon: const Icon(Icons.verified_user_outlined),
                  filled: true,
                  fillColor: colors.inputFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: colors.dangerText, fontSize: 12)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _busy ? null : (_codeSent ? _verifyAndSignIn : _sendCode),
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.emerald600,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(
                _busy ? 'Please wait...' : (_codeSent ? 'Verify & Sign In' : 'Send 1-Time Code'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ForgotPasswordSheet extends StatefulWidget {
  final ApiClient api;
  final String initialEmail;

  const _ForgotPasswordSheet({
    required this.api,
    required this.initialEmail,
  });

  @override
  State<_ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<_ForgotPasswordSheet> {
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  bool _codeSent = false;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.initialEmail;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final msg = await widget.api.requestPasswordReset(email: email);
      if (!mounted) return;
      setState(() {
        _codeSent = true;
        _info = msg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitReset() async {
    final email = _emailCtrl.text.trim();
    final otp = _otpCtrl.text.trim();
    final newPass = _newPassCtrl.text;

    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _error = 'Please enter the 6-digit reset code.');
      return;
    }
    if (newPass.length < 6) {
      setState(() => _error = 'New password must be at least 6 characters.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.resetPassword(email: email, otp: otp, newPassword: newPass);
      if (!mounted) return;
      Navigator.of(context).pop(email);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colors = AppColors.of(context);

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 24),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Reset Password',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _codeSent
                ? 'Enter the 6-digit code sent to your email and choose a new password.'
                : 'Enter your account email and we will send a 6-digit verification code.',
            style: TextStyle(fontSize: 13, color: colors.textMuted),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _emailCtrl,
            enabled: !_codeSent && !_busy,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Email Address',
              prefixIcon: const Icon(Icons.email_outlined),
              filled: true,
              fillColor: colors.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: colors.border),
              ),
            ),
          ),
          if (_codeSent) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _otpCtrl,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(
                labelText: '6-Digit Reset Code',
                counterText: '',
                prefixIcon: const Icon(Icons.pin_outlined),
                filled: true,
                fillColor: colors.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.border),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newPassCtrl,
              enabled: !_busy,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'New Password (min 6 chars)',
                prefixIcon: const Icon(Icons.lock_reset_rounded),
                filled: true,
                fillColor: colors.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.border),
                ),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.emeraldBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _info!,
                style: TextStyle(
                  color: colors.emeraldText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.dangerBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.dangerBorder),
              ),
              child: Text(
                _error!,
                style: TextStyle(
                  color: colors.dangerText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : (_codeSent ? _submitReset : _sendCode),
            style: FilledButton.styleFrom(
              backgroundColor: AppPalette.emerald600,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    _codeSent ? 'Update Password' : 'Send Reset Code',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
          ),
          if (_codeSent)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _codeSent = false;
                              _error = null;
                              _info = null;
                            }),
                    child: const Text('Change email'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _sendCode,
                    child: const Text('Resend code'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
