import 'data/reports/reportsApiClient.dart';
import 'data/reports/reportsRepository.dart';
import 'dart:async';

import 'data/groups/groupRepository.dart';
import 'data/groups/groupApiClient.dart';
import 'data/core/userChannelRepository.dart';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;

import 'data/auth/authApiClient.dart';
import 'data/auth/authRepository.dart';
import 'data/files/channel_files_api.dart';
import 'ui/auth/login.dart';
import 'ui/auth/recover-password.dart';
import 'ui/auth/register.dart';
import 'ui/groups/group-settings.dart';
import 'ui/notifications/notifications.dart';
import 'ui/profile/profile.dart';
import 'ui/shell/main-menu.dart';
import 'ui/theme/app-theme.dart';
import 'ui/theme/theme-controller.dart';
import 'ui/theme/theme-scope.dart';
import 'data/voice/voiceRepository.dart';

Future<void> main() async {
  if (kDebugMode &&
      appFlavor == 'development' &&
      _SonimbusAppState._authBase == 'https://localhost:8443') {
    WidgetsFlutterBinding.ensureInitialized();
    final ca = await rootBundle.load('assets/development/gateway-ca.crt');
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      ca.buffer.asUint8List(ca.offsetInBytes, ca.lengthInBytes),
    );
  }
  runApp(const SonimbusApp());
}

class SonimbusApp extends StatefulWidget {
  const SonimbusApp({super.key, this.authRepository, this.userChannel});
  final AuthRepository? authRepository;
  final UserChannelRepository? userChannel;

  @override
  State<SonimbusApp> createState() => _SonimbusAppState();
}

class _SonimbusAppState extends State<SonimbusApp> {
  static const _authBase = String.fromEnvironment(
    'AUTH_BASE_URL',
    defaultValue: 'https://localhost:8443',
  );
  static const _coreBase = String.fromEnvironment(
    'CORE_BASE_URL',
    defaultValue: _authBase,
  );
  final _navigator = GlobalKey<NavigatorState>();
  late final UserChannelRepository _userChannel;
  late final StreamSubscription<AuthSession?> _channelSession;
  late final StreamSubscription<void> _ended;
  @override
  void initState() {
    super.initState();
    _userChannel = widget.userChannel ?? UserChannelRepository(Uri.parse(_coreBase), _auth.restoreSession, _auth.checkRejectedToken);
    _channelSession = _auth.sessionChanges.listen(_userChannel.setSession);
    _ended = _auth.sessionEnded.listen((_) {
      if (mounted)
        _navigator.currentState?.pushNamedAndRemoveUntil(
          '/login',
          (_) => false,
        );
    });
  }

  final _client = http.Client();
  late final _auth =
      widget.authRepository ??
      AuthRepository(
        AuthApiClient(baseUrl: Uri.parse(_authBase), client: _client),
      );
  late final _files = ChannelFilesApi(
    _auth,
    _client,
    Uri.parse(_authBase),
    Uri.parse(_coreBase),
  );
  late final _voice = VoiceRepository(
    _auth,
    GroupApiClient(
      _client,
      Uri.parse(_coreBase),
      onUnauthorized: _auth.checkRejectedToken,
    ),
  );
  late final _reports = ReportsRepository(
    ReportsApiClient(_client, Uri.parse(_coreBase), _auth),
  );
  late final _groups = GroupRepository(
    _auth,
    GroupApiClient(
      _client,
      Uri.parse(_coreBase),
      onUnauthorized: _auth.checkRejectedToken,
    ),
  );
  final ThemeController _themeController = ThemeController();
  late final Future<AuthSession?> _restoredSession = _auth.restoreSession();

  @override
  void dispose() {
    _channelSession.cancel();
    if (widget.userChannel == null) _userChannel.dispose();
    _ended.cancel();
    if (widget.authRepository == null) _auth.dispose();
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
            navigatorKey: _navigator,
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
                if (snapshot.data != null)
                  return MainShellScreen(
                    files: _files,
                    repository: _groups,
                    voice: _voice,
                    reports: _reports,
                events: _userChannel.events,
                  );
                return LoginScreen(repository: _auth);
              },
            ),
            routes: {
              '/login': (context) => LoginScreen(repository: _auth),
              '/register': (context) => RegisterScreen(repository: _auth),
              '/recover-password': (context) =>
                  RecoverPasswordScreen(repository: _auth),
              '/main-menu': (context) => MainShellScreen(
                files: _files,
                repository: _groups,
                voice: _voice,
                reports: _reports,
                events: _userChannel.events,
              ),
              '/notifications': (context) =>
                  NotificationsScreen(repository: _groups, events: _userChannel.events),
              '/profile': (context) =>
                  ProfileScreen(repository: _auth, core: _groups),
              '/group-settings': (context) => GroupSettingsScreen(
                files: _files,
                events: _userChannel.events,
                repository: _groups,
                groupId: ModalRoute.of(context)!.settings.arguments as String,
              ),
            },
          );
        },
      ),
    );
  }
}
