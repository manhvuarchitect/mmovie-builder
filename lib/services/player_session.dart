import 'package:flutter/foundation.dart';
import '../models/film.dart';

enum PlayerDisplayMode { hidden, expanded, mini }

/// Holds active playback state across routes so collapsing to Mini-player keeps
/// the underlying WebView mounted and playing while the user browses other screens.
class PlayerSessionController extends ChangeNotifier {
  FilmDetail? _film;
  int _serverIndex = 0;
  int _episodeIndex = 0;
  PlayerDisplayMode _mode = PlayerDisplayMode.hidden;
  int _loadRevision = 0;

  FilmDetail? get film => _film;
  int get serverIndex => _serverIndex;
  int get episodeIndex => _episodeIndex;
  PlayerDisplayMode get mode => _mode;
  int get loadRevision => _loadRevision;

  bool get isActive => _mode != PlayerDisplayMode.hidden && _film != null;
  bool get isMini => _mode == PlayerDisplayMode.mini && _film != null;
  bool get isExpanded => _mode == PlayerDisplayMode.expanded && _film != null;

  void open({
    required FilmDetail film,
    required int serverIndex,
    required int episodeIndex,
  }) {
    if (film.episodes.isEmpty) return;
    final clampedServer = serverIndex.clamp(0, film.episodes.length - 1);
    final items = film.episodes[clampedServer].items;
    if (items.isEmpty) return;
    final clampedEp = episodeIndex.clamp(0, items.length - 1);

    final sameTrack = _film != null &&
        _film!.summary.slug == film.summary.slug &&
        _serverIndex == clampedServer &&
        _episodeIndex == clampedEp &&
        _mode != PlayerDisplayMode.hidden;

    _film = film;
    _serverIndex = clampedServer;
    _episodeIndex = clampedEp;
    _mode = PlayerDisplayMode.expanded;
    if (!sameTrack) {
      _loadRevision += 1;
    }
    notifyListeners();
  }

  void updateEpisode(int serverIndex, int episodeIndex) {
    final current = _film;
    if (current == null || current.episodes.isEmpty) return;
    final clampedServer = serverIndex.clamp(0, current.episodes.length - 1);
    final items = current.episodes[clampedServer].items;
    if (items.isEmpty) return;
    _serverIndex = clampedServer;
    _episodeIndex = episodeIndex.clamp(0, items.length - 1);
    _loadRevision += 1;
    notifyListeners();
  }

  void minimize() {
    if (_film == null || _mode != PlayerDisplayMode.expanded) return;
    _mode = PlayerDisplayMode.mini;
    notifyListeners();
  }

  void expand() {
    if (_film == null || _mode != PlayerDisplayMode.mini) return;
    _mode = PlayerDisplayMode.expanded;
    notifyListeners();
  }

  void close() {
    if (_mode == PlayerDisplayMode.hidden && _film == null) return;
    _film = null;
    _serverIndex = 0;
    _episodeIndex = 0;
    _mode = PlayerDisplayMode.hidden;
    notifyListeners();
  }
}
