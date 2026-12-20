import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'screens/auth_screen.dart';
import 'screens/dashboard_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'services/notification_sound_listener.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  try {
    await FirebaseAppCheck.instance.activate(
      androidProvider: kReleaseMode ? AndroidProvider.playIntegrity : AndroidProvider.debug,
    );
  } catch (error, stackTrace) {
    // Keep the rest of the app available, but retain the reason for AI diagnostics.
    debugPrint('Firebase App Check activation failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
  await initializeDateFormatting('en');
  // Rings for every new notification while the app process is alive, including
  // the local-lock screen. Not active after the app is force-closed.
  await NotificationSoundListener.instance.init();
  runApp(const HospitalVisitorApp());
}

class HospitalVisitorApp extends StatelessWidget {
  const HospitalVisitorApp({super.key});

  static const navy = Color(0xFF082B55);
  static const blue = Color(0xFF14558A);
  static const teal = Color(0xFF12B8B0);
  static const gold = Color(0xFFD9AC55);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نظام زوار مستشفى الزرقاء الحكومي — Rock',
      locale: const Locale('ar'),
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'IBM Plex Sans Arabic',
        colorScheme: ColorScheme.fromSeed(
          seedColor: teal,
          primary: navy,
          secondary: teal,
          surface: const Color(0xFFF4F7FB),
          error: const Color(0xFFB42318),
        ),
        scaffoldBackgroundColor: Colors.transparent,
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 2,
          shadowColor: const Color(0x16082B55),
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFDCE5ED)),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFFDCE5ED),
          thickness: 1,
          space: 18,
          indent: 0,
          endIndent: 0,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: const Color(0xFFDDF7F4),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              fontSize: 12,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w600,
              color: states.contains(WidgetState.selected)
                  ? navy
                  : const Color(0xFF394858),
            ),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F9FC),
          foregroundColor: Color(0xFF183B5B),
          centerTitle: true,
          toolbarHeight: 76,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF183B5B),
          ),
        ),
        tabBarTheme: const TabBarThemeData(
          labelColor: Color(0xFF183B5B),
          unselectedLabelColor: Color(0xFF718096),
          indicatorColor: Color(0xFFC49A48),
          dividerColor: Colors.transparent,
          labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          unselectedLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        textTheme: const TextTheme(
          headlineLarge: TextStyle(fontSize: 28, height: 1.25, fontWeight: FontWeight.w900, color: Color(0xFF101820)),
          headlineMedium: TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w900, color: Color(0xFF101820)),
          titleLarge: TextStyle(fontSize: 19, height: 1.35, fontWeight: FontWeight.w900, color: Color(0xFF101820)),
          titleMedium: TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w800, color: Color(0xFF17212B)),
          titleSmall: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w800, color: Color(0xFF17212B)),
          bodyLarge: TextStyle(fontSize: 15, height: 1.65, fontWeight: FontWeight.w600, color: Color(0xFF17212B)),
          bodyMedium: TextStyle(fontSize: 14, height: 1.6, fontWeight: FontWeight.w600, color: Color(0xFF263341)),
          bodySmall: TextStyle(fontSize: 12, height: 1.55, fontWeight: FontWeight.w500, color: Color(0xFF344252)),
          labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          labelStyle: const TextStyle(color: Color(0xFF263341), fontWeight: FontWeight.w700),
          hintStyle: const TextStyle(color: Color(0xFF4A5968), fontSize: 13, fontWeight: FontWeight.w500),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFFDCE5ED)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDCE5ED)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: teal, width: 1.8),
          ),
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Color(0xFFFCFDFF),
                Color(0xFFF6F9FC),
                Color(0xFFEEF4F9),
              ],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const AuthGate(),
    );
  }
}


/// Restores the authenticated Firebase session automatically after app restarts.
/// A signed-out user returns to the welcome/login flow.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  static const _storage = FlutterSecureStorage();
  static const _lockKey = 'hospital_visitor_local_lock_';
  int _profileRetryKey = 0;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = authSnapshot.data;
        if (user == null) return const WelcomeScreen();

        return FutureBuilder<bool>(
          future: _storage.read(key: '$_lockKey${user.uid}').then((value) => value == 'locked'),
          builder: (context, lockSnapshot) {
            if (lockSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            if (lockSnapshot.data == true) return const AuthScreen();

            return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              key: ValueKey(_profileRetryKey),
              future: FirebaseFirestore.instance.collection('users').doc(user.uid).get(),
              builder: (context, profileSnapshot) {
                if (profileSnapshot.connectionState == ConnectionState.waiting) {
                  return const Scaffold(body: Center(child: CircularProgressIndicator()));
                }
                if (profileSnapshot.hasError || !profileSnapshot.hasData) {
                  return Scaffold(
                    body: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.wifi_off_rounded, size: 42, color: Color(0xFF526579)),
                            const SizedBox(height: 14),
                            const Text(
                              'تعذر الاتصال للتحقق من الحساب. تحقق من الإنترنت ثم أعد المحاولة؛ ستبقى جلستك محفوظة.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: () => setState(() => _profileRetryKey++),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                final data = profileSnapshot.data?.data();
                final role = data?['role'] as String?;
                final status = data?['status'] as String?;
                const allowedRoles = {'security_officer', 'supervisor', 'admin'};
                if (!profileSnapshot.data!.exists ||
                    status != 'active' ||
                    role == null ||
                    !allowedRoles.contains(role)) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (FirebaseAuth.instance.currentUser?.uid == user.uid) {
                      FirebaseAuth.instance.signOut();
                    }
                  });
                  return const Scaffold(
                    body: Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'الحساب غير معتمد أو لم تعد صلاحيته فعالة. يرجى مراجعة الإدارة.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  );
                }
                return DashboardScreen(userRole: role);
              },
            );
          },
        );
      },
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _teal = HospitalVisitorApp.teal;
  static const _navy = HospitalVisitorApp.navy;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _navy,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            fit: StackFit.expand,
            children: [
              // Show the complete supplied artwork; cover crops its sides on
              // tall/narrow phones and cuts off the hospital logos and text.
              Image.asset(
                'assets/images/welcome_screen.jpg',
                fit: BoxFit.contain,
                alignment: Alignment.topCenter,
                errorBuilder: (context, error, stackTrace) => const ColoredBox(
                  color: _navy,
                  child: Center(
                    child: Text(
                      'تعذّر تحميل صورة البداية',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: MediaQuery.paddingOf(context).bottom + 22,
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AuthScreen()),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('تسجيل الدخول'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: _navy,
                    minimumSize: const Size.fromHeight(56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: const BorderSide(color: Colors.white, width: 1.5),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
