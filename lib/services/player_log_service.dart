import 'package:flutter/foundation.dart';

/// In-memory ring buffer storing the most recent [PlayerJS] diagnostic lines.
/// Never writes to disk and stores no personal data.
class PlayerLogService extends ChangeNotifier {
  static const int maxEntries = 50;

  final List<String> _entries = [];
  final ValueNotifier<bool> touchTraceEnabled = ValueNotifier<bool>(false);

  List<String> get entries => List.unmodifiable(_entries);

  void add(String line) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    if (_entries.length >= maxEntries) {
      _entries.removeAt(0);
    }
    _entries.add('[$hh:$mm:$ss] $line');
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  String asPlainText() => _entries.join('\n');

  @override
  void dispose() {
    touchTraceEnabled.dispose();
    super.dispose();
  }
}
