import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;

import 'data/auth/authApiClient.dart';
import 'data/auth/authRepository.dart';
import 'ui/auth/login.dart';
import 'ui/auth/recover-password.dart';
import 'ui/auth/register.dart';
import 'ui/groups/group-settings.dart';
import 'ui/notifications/notifications.dart';
import 'ui/profile/profile.dart';
import 'ui/shell/main-menu.dart';
import 'ui/text/text-channel.dart';
import 'ui/theme/app-theme.dart';
import 'ui/theme/theme-controller.dart';
import 'ui/theme/theme-scope.dart';
import 'ui/voice/voice-channel.dart';

void main() {
  runApp(const SonimbusApp());
}

class SonimbusApp extends StatefulWidget {
  const SonimbusApp({super.key, this.authRepository});
  final AuthRepository? authRepository;

  @override
  State<SonimbusApp> createState() => _SonimbusAppState();
}

class _SonimbusAppState extends State<SonimbusApp> {
  final _client = http.Client();
  late final _auth =
      widget.authRepository ??
      AuthRepository(
        AuthApiClient(
          baseUrl: Uri.parse(
            const String.fromEnvironment(
              'AUTH_BASE_URL',
              defaultValue: 'https://localhost:8443',
            ),
          ),
          client: _client,
        ),
      );
  final ThemeController _themeController = ThemeController();
  late final Future<AuthSession?> _restoredSession = _auth.restoreSession();

  @override
  void dispose() {
    _client.close();
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ThemeScope(
      controller: _themeController,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _themeController,
        builder: (context, currentMode, _) {
          return MaterialApp(
            title: 'Sonimbus',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: currentMode,
            home: FutureBuilder<AuthSession?>(
              future: _restoredSession,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.data != null) return const MainShellScreen();
                return LoginScreen(repository: _auth);
              },
            ),
            routes: {
              '/login': (context) => LoginScreen(repository: _auth),
              '/register': (context) => RegisterScreen(repository: _auth),
              '/recover-password': (context) =>
                  RecoverPasswordScreen(repository: _auth),
              '/voice-channel': (context) => const VoiceChannelView(),
              '/text-channel': (context) => const TextChannelView(),
              '/main-menu': (context) => const MainShellScreen(),
              '/notifications': (context) => const NotificationsScreen(),
              '/profile': (context) => ProfileScreen(repository: _auth),
              '/group-settings': (context) => const GroupSettingsScreen(),
            },
          );
        },
      ),
    );
  }
}
