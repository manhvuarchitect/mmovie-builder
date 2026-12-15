import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DeviceService {
  static const MethodChannel _channel = MethodChannel('com.manhvuarchitect.mmovie/device');
  static const String _appFlavor = String.fromEnvironment('APP_FLAVOR', defaultValue: '');

  bool _isTv = false;

  bool get isTv => _isTv;
  String get appFlavor => _appFlavor;

  Future<void> init() async {
    if (_appFlavor == 'tv') {
      _isTv = true;
      return;
    }
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>('isAndroidTv');
        _isTv = result ?? false;
      } catch (_) {
        _isTv = false;
      }
    }
  }
}
