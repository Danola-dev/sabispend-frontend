import 'package:first_app/app_colors.dart';
import 'package:first_app/responsive.dart';
import 'package:first_app/screens/app_lock/app_lock_gate.dart';
import 'package:first_app/screens/auth/splash_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'push_notification_service.dart';
import 'dart:io';
import 'package:purchases_flutter/purchases_flutter.dart';

// RevenueCat public SDK keys (one per platform).
// Paste your keys between the quotes below.
// iOS keys start with "appl_", Android keys start with "goog_".
const String _revenueCatIosKey = 'YOUR_REVENUECAT_IOS_PUBLIC_KEY';
const String _revenueCatAndroidKey = 'goog_rXpbGgQIQWsEIxBQZaNwKqnFmhM';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase init failed: $e');
  }

  try {
    if (Platform.isIOS) {
      await Purchases.configure(PurchasesConfiguration(_revenueCatIosKey));
    } else if (Platform.isAndroid) {
      await Purchases.configure(PurchasesConfiguration(_revenueCatAndroidKey));
    }
  } catch (e) {
    debugPrint('Purchases init failed: $e');
  }

  // Registered before runApp — must happen this early so a message
  // arriving while the app is fully closed still gets handled correctly.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  runApp(const SabiSpendApp());
}

class SabiSpendApp extends StatelessWidget {
  const SabiSpendApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SabiSpend',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Inter', useMaterial3: true),
      home: const SplashScreen(),
      // AppLockGate wraps every screen in the entire navigation stack,
      // automatically — this is the ONLY place it needs to be wired.
      // It checks internally whether a session exists before ever
      // showing the lock screen, so it's a no-op during onboarding/signup.
      //
      // RESPONSIVE: every screen is laid out at phone width. On wider windows (an unfolded
      // foldable, a tablet, an iPad) the content keeps a comfortable width, centred, instead of
      // stretching. The widget tree below has the SAME shape at every screen size on purpose:
      // if it changed shape when a foldable opens or the device rotates, Flutter would rebuild
      // everything underneath and the user could lose the screen they were on.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final screenWidth = media.size.width;
        final contentWidth = screenWidth < Responsive.maxContentWidth
            ? screenWidth
            : Responsive.maxContentWidth;
        final isConstrained = screenWidth > contentWidth;

        // DisplayFeatureSubScreen keeps the app clear of a hinge on dual-screen devices.
        // On every other device it changes nothing.
        return DisplayFeatureSubScreen(
          child: ColoredBox(
            color: AppColors.surface,
            child: Center(
              child: SizedBox(
                width: contentWidth,
                height: media.size.height,
                child: DecoratedBox(
                  // A hairline on each side so the centred column looks deliberate.
                  decoration: BoxDecoration(
                    border: isConstrained
                        ? const Border.symmetric(
                            vertical: BorderSide(color: AppColors.border),
                          )
                        : null,
                  ),
                  child: MediaQuery(
                    data: media.copyWith(
                      // Tells every screen how wide it really is, so layouts that read
                      // MediaQuery.of(context).size behave correctly.
                      size: Size(contentWidth, media.size.height),
                      // Keeps text at YOUR designed sizes regardless of the phone's
                      // system font setting. Using .clamp() instead of .noScaling
                      // still allows some accessibility scaling for users who
                      // genuinely need it, just within a safe range that won't
                      // break your layouts.
                      textScaler: media.textScaler.clamp(
                        minScaleFactor: 0.9,
                        maxScaleFactor: 1.2,
                      ),
                    ),
                    child: AppLockGate(child: child ?? const SizedBox.shrink()),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
