import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/app_shell.dart';
import 'screens/player_screen.dart';
import 'services/app_scope.dart';
import 'services/device_service.dart';
import 'services/nguonc_api.dart';
import 'services/player_log_service.dart';
import 'services/player_session.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final device = DeviceService();
  final storage = StorageService();
  await Future.wait([device.init(), storage.init()]);

  runApp(
    PhimNguoncApp(
      api: NguoncApiService(),
      storage: storage,
      device: device,
      playerLogs: PlayerLogService(),
      playerSession: PlayerSessionController(),
    ),
  );
}

class PhimNguoncApp extends StatefulWidget {
  final NguoncApiService api;
  final StorageService storage;
  final DeviceService device;
  final PlayerLogService? playerLogs;
  final PlayerSessionController? playerSession;

  const PhimNguoncApp({
    super.key,
    required this.api,
    required this.storage,
    required this.device,
    this.playerLogs,
    this.playerSession,
  });

  @override
  State<PhimNguoncApp> createState() => _PhimNguoncAppState();
}

class _PhimNguoncAppState extends State<PhimNguoncApp> with WidgetsBindingObserver {
  final GlobalKey<PlayerOverlayHostState> _playerHostKey = GlobalKey<PlayerOverlayHostState>();
  late final PlayerSessionController _ownedSession;

  PlayerSessionController get _session => widget.playerSession ?? _ownedSession;

  @override
  void initState() {
    super.initState();
    _ownedSession = PlayerSessionController();
    // Register BEFORE MaterialApp mounts so system Back checks active PlayerScreen first.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ownedSession.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    final host = _playerHostKey.currentState;
    if (host != null && host.handleSystemBack()) {
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFE50914),
      brightness: Brightness.dark,
    );

    return AppScope(
      api: widget.api,
      storage: widget.storage,
      device: widget.device,
      playerLogs: widget.playerLogs,
      playerSession: _session,
      child: Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        },
        child: MaterialApp(
          title: 'm.Movie',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _AppScrollBehavior(),
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: baseScheme.copyWith(
              primary: const Color(0xFFE50914),
              surface: const Color(0xFF141824),
            ),
            scaffoldBackgroundColor: const Color(0xFF0B0D14),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF0B0D14),
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            chipTheme: ChipThemeData(
              backgroundColor: const Color(0xFF181E2E),
              selectedColor: const Color(0xFFE50914),
              labelStyle: const TextStyle(color: Colors.white),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              side: BorderSide.none,
            ),
          ),
          builder: (context, child) {
            return Stack(
              children: [
                child ?? const SizedBox.shrink(),
                PlayerOverlayHost(
                  key: _playerHostKey,
                  session: _session,
                ),
              ],
            );
          },
          home: const AppShell(),
        ),
      ),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
}
