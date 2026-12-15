import 'package:flutter/material.dart';
import 'device_service.dart';
import 'nguonc_api.dart';
import 'player_log_service.dart';
import 'player_session.dart';
import 'storage_service.dart';

class AppScope extends InheritedWidget {
  static const double wideBreakpoint = 840.0;
  static const double maxContentWidth = 1200.0;

  final NguoncApiService api;
  final StorageService storage;
  final DeviceService device;
  final PlayerLogService? playerLogs;
  final PlayerSessionController? playerSession;

  const AppScope({
    super.key,
    required this.api,
    required this.storage,
    required this.device,
    this.playerLogs,
    this.playerSession,
    required super.child,
  });

  static AppScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppScope>();
  }

  static AppScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'AppScope not found in widget tree.');
    return scope!;
  }

  /// True only for real Android TV / TV flavor / explicit TV setting.
  /// Wide windows like Samsung DeX or tablets remain false here.
  bool get isTvMode {
    switch (storage.layoutMode) {
      case UiLayoutMode.tv:
        return true;
      case UiLayoutMode.mobile:
        return false;
      case UiLayoutMode.auto:
        return device.isTv;
    }
  }

  /// True for wide screens (>= 840dp) such as Samsung DeX, tablets, or desktops.
  bool isWideLayout(BuildContext context) {
    return MediaQuery.sizeOf(context).width >= wideBreakpoint;
  }

  @override
  bool updateShouldNotify(covariant AppScope oldWidget) =>
      api != oldWidget.api ||
      storage != oldWidget.storage ||
      device != oldWidget.device ||
      playerLogs != oldWidget.playerLogs ||
      playerSession != oldWidget.playerSession;
}
