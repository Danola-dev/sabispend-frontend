import 'package:first_app/screens/auth/biometric_auth_service.dart';
import 'package:first_app/screens/auth/welcome_back_screen.dart';
import 'package:flutter/material.dart';
import 'app_lock_service.dart';
import 'app_session_state.dart';
import 'dart:ui';

class AppLockGate extends StatefulWidget {
  final Widget child;

  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _isLocked = false;
  bool _isCheckingBiometric = false;
  int _biometricAttemptsUsed = 0;
  DateTime? _lastBiometricAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isCovered = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      // Hide the content before iOS/Android stops drawing frames.
      if (AppSessionState.isActive &&
          !_isLocked &&
          !_isCheckingBiometric &&
          !BiometricAuthService.isAuthenticating) {
        setState(() => _isCovered = true);
      }
    } else if (state == AppLifecycleState.paused) {
      if (!_isCheckingBiometric && !_isLocked) AppLockService.recordPaused();
    } else if (state == AppLifecycleState.resumed) {
      _checkIfShouldLock();
    }
  }

  void _uncover() {
    if (mounted && _isCovered) setState(() => _isCovered = false);
  }

  Future<void> _checkIfShouldLock() async {
    if (_isLocked || _isCheckingBiometric) return;

    // Ignore the 'resumed' event caused by the biometric prompt closing.
    final last = _lastBiometricAt;
    final justPrompted =
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 2);

    if (!AppSessionState.isActive || justPrompted) {
      _uncover();
      return;
    }

    _isCheckingBiometric = true; // set BEFORE any await
    try {
      if (!await AppLockService.shouldLock() || !mounted) return;

      final useBiometric = await BiometricAuthService.isEnabled();
      if (!mounted) return;

      // 1. Lock first
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _biometricAttemptsUsed = useBiometric ? 1 : 0;
        _isLocked = true;
        _isCovered = false;
      });
      if (!useBiometric) return;

      // 2. Let the lock screen appear
      await WidgetsBinding.instance.endOfFrame;
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;

      // 3. Then ask for Face ID / fingerprint
      final unlocked = await BiometricAuthService.authenticate(
        reason: 'Unlock to continue',
      );
      _lastBiometricAt = DateTime.now();
      if (unlocked && mounted) _handleUnlocked();
    } finally {
      _isCheckingBiometric = false;
      _uncover();
    }
  }

  void _handleUnlocked() {
    AppLockService.clearPausedState();
    _biometricAttemptsUsed = 0;
    setState(() => _isLocked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_isCovered && !_isLocked)
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
                child: ColoredBox(
                  color: Theme.of(
                    context,
                  ).scaffoldBackgroundColor.withValues(alpha: 0.25),
                ),
              ),
            ),
          ),
        if (_isLocked)
          Positioned.fill(
            child: HeroControllerScope.none(
              child: Navigator(
                onGenerateRoute: (settings) => PageRouteBuilder(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      WelcomeBackScreen(
                        onUnlocked: _handleUnlocked,
                        biometricAttemptsUsed: _biometricAttemptsUsed,
                      ),
                  transitionDuration: Duration.zero,
                  reverseTransitionDuration: Duration.zero,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
