import 'data/reports/reportsApiClient.dart';
import 'data/reports/reportsRepository.dart';

import 'dart:async';

import 'data/groups/groupRepository.dart';
import 'data/groups/groupApiClient.dart';
import 'data/core/userChannelRepository.dart';

import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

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
import 'utilities/app_errors.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) AppErrors.current = AppErrors(getApplicationSupportDirectory);
  FlutterError.onError = (details) => AppErrors.record(
    'flutter.framework',
    details.exception,
    details.stack ?? StackTrace.empty,
  );
  PlatformDispatcher.instance.onError = (error, stack) {
    AppErrors.record('flutter.async', error, stack);
    return true;
  };
  ErrorWidget.builder = (_) => const Center(
    child: Text(
      'No se pudo mostrar esta sección.',
      textDirection: TextDirection.ltr,
    ),
  );
  try {
    if (appFlavor == 'development') {
      final ca = await rootBundle.load('assets/development/gateway-ca.crt');
      SecurityContext.defaultContext.setTrustedCertificatesBytes(
        ca.buffer.asUint8List(ca.offsetInBytes, ca.lengthInBytes),
      );
    }
    runApp(const SonimbusApp());
  } catch (error, stack) {
    final message = AppErrors.message(
      'app.start',
      error,
      stack,
      'No se pudo iniciar Sonimbus. Cierra y vuelve a abrir la aplicación.',
    );
    runApp(
      MaterialApp(
        home: Scaffold(body: Center(child: Text(message))),
      ),
    );
  }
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
  late final StreamSubscription<SessionEndReason> _ended;
  AppLifecycleListener? _lifecycle;
  @override
  void initState() {
    super.initState();
    if (widget.authRepository == null) {
      _lifecycle = AppLifecycleListener(onResume: _auth.checkAuthAvailability);
    }
    _userChannel =
        widget.userChannel ??
        UserChannelRepository(
          Uri.parse(_coreBase),
          _auth.restoreSession,
          _auth.checkRejectedToken,
        );
    _channelSession = _auth.sessionChanges.listen(_userChannel.setSession);
    _ended = _auth.sessionEnded.listen((reason) {
      if (mounted) {
        _navigator.currentState?.pushNamedAndRemoveUntil(
          '/login',
          (_) => false,
          arguments: reason,
        );
      }
    });
  }

  final _client = http.Client();
  late final _auth =
      widget.authRepository ??
      AuthRepository(
        AuthApiClient(baseUrl: Uri.parse(_authBase), client: _client),
        availabilityInterval: const Duration(seconds: 15),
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
  late Future<({AuthSession? session, String? error})> _restoredSession =
      _restore();

  Future<({AuthSession? session, String? error})> _restore() async {
    try {
      return (session: await _auth.restoreSession(), error: null);
    } catch (failure, stack) {
      if (failure is LoginException && failure.unavailable) {
        return (session: null, error: LoginScreen.authUnavailableMessage);
      }
      return (
        session: null,
        error: AppErrors.message(
          'auth.restore',
          failure,
          stack,
          'No se pudo recuperar tu sesión.',
        ),
      );
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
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
            home: FutureBuilder<({AuthSession? session, String? error})>(
              future: _restoredSession,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                }
                final restored = snapshot.data;
                if (restored?.error == LoginScreen.authUnavailableMessage) {
                  return LoginScreen(repository: _auth, authUnavailable: true);
                }
                if (restored?.error case final message?) {
                  return Scaffold(
                    body: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(message, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () =>
                                  setState(() => _restoredSession = _restore()),
                              child: const Text('Reintentar'),
                            ),
                            TextButton(
                              onPressed: () => _navigator.currentState
                                  ?.pushReplacementNamed('/login'),
                              child: const Text('Ir a iniciar sesión'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                if (restored?.session != null)
                  return MainShellScreen(
                    auth: _auth,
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
              '/login': (context) => LoginScreen(
                repository: _auth,
                authUnavailable:
                    ModalRoute.of(context)?.settings.arguments ==
                    SessionEndReason.authUnavailable,
              ),
              '/register': (context) => RegisterScreen(repository: _auth),
              '/recover-password': (context) =>
                  RecoverPasswordScreen(repository: _auth),
              '/main-menu': (context) => MainShellScreen(
                auth: _auth,
                files: _files,
                repository: _groups,
                voice: _voice,
                reports: _reports,
                events: _userChannel.events,
              ),
              '/notifications': (context) => NotificationsScreen(
                repository: _groups,
                events: _userChannel.events,
              ),
              '/profile': (context) => ProfileScreen(repository: _auth),
              '/group-settings': (context) {
                final id = ModalRoute.of(context)?.settings.arguments;
                if (id is! String || id.trim().isEmpty) {
                  return Scaffold(
                    appBar: AppBar(),
                    body: const Center(
                      child: Text(
                        'Selecciona un grupo para abrir su configuración.',
                      ),
                    ),
                  );
                }
                return GroupSettingsScreen(
                  files: _files,
                  events: _userChannel.events,
                  repository: _groups,
                  groupId: id,
                );
              },
            },
          );
        },
      ),
    );
  }
}
