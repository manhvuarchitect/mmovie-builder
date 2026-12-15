import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/film.dart';

enum UiLayoutMode { auto, tv, mobile }

class StorageService extends ChangeNotifier {
  static const String _historyKey = 'nguonc_watch_history_v1';
  static const String _favoritesKey = 'nguonc_favorites_v1';
  static const String _searchesKey = 'nguonc_recent_searches_v1';
  static const String _layoutModeKey = 'nguonc_layout_mode_v1';
  static const String _autoSkipAdsKey = 'nguonc_auto_skip_ads_v1';

  SharedPreferences? _prefs;
  List<WatchHistoryEntry> _history = [];
  List<FilmSummary> _favorites = [];
  List<String> _recentSearches = [];
  UiLayoutMode _layoutMode = UiLayoutMode.auto;
  bool _autoSkipAdsEnabled = false;
  bool _autoSkipAdsSuppressedForSession = false;

  List<WatchHistoryEntry> get history => List.unmodifiable(_history);
  List<FilmSummary> get favorites => List.unmodifiable(_favorites);
  List<String> get recentSearches => List.unmodifiable(_recentSearches);
  UiLayoutMode get layoutMode => _layoutMode;
  bool get autoSkipAdsEnabled => _autoSkipAdsEnabled && !_autoSkipAdsSuppressedForSession;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _loadAll();
  }

  void _loadAll() {
    final prefs = _prefs;
    if (prefs == null) return;

    final rawHistory = prefs.getString(_historyKey);
    if (rawHistory != null && rawHistory.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHistory) as List<dynamic>;
        _history = decoded
            .whereType<Map<String, dynamic>>()
            .map(WatchHistoryEntry.fromJson)
            .toList();
      } catch (_) {
        _history = [];
      }
    }

    final rawFavs = prefs.getString(_favoritesKey);
    if (rawFavs != null && rawFavs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFavs) as List<dynamic>;
        _favorites = decoded
            .whereType<Map<String, dynamic>>()
            .map(FilmSummary.fromJson)
            .toList();
      } catch (_) {
        _favorites = [];
      }
    }

    _recentSearches = prefs.getStringList(_searchesKey) ?? [];

    final modeStr = prefs.getString(_layoutModeKey);
    _layoutMode = UiLayoutMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => UiLayoutMode.auto,
    );
    _autoSkipAdsEnabled = prefs.getBool(_autoSkipAdsKey) ?? false;
    notifyListeners();
  }

  bool isFavorite(String slug) => _favorites.any((f) => f.slug == slug);

  WatchHistoryEntry? getHistoryForFilm(String slug) {
    for (final entry in _history) {
      if (entry.slug == slug) return entry;
    }
    return null;
  }

  Future<void> saveWatchHistory(WatchHistoryEntry entry) async {
    _history.removeWhere((item) => item.slug == entry.slug);
    _history.insert(0, entry);
    if (_history.length > 60) {
      _history = _history.sublist(0, 60);
    }
    await _prefs?.setString(
      _historyKey,
      jsonEncode(_history.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> removeHistoryItem(String slug) async {
    _history.removeWhere((item) => item.slug == slug);
    await _prefs?.setString(
      _historyKey,
      jsonEncode(_history.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _prefs?.remove(_historyKey);
    notifyListeners();
  }

  Future<void> toggleFavorite(FilmSummary film) async {
    if (isFavorite(film.slug)) {
      _favorites.removeWhere((f) => f.slug == film.slug);
    } else {
      _favorites.insert(0, film);
    }
    await _prefs?.setString(
      _favoritesKey,
      jsonEncode(_favorites.map(_filmSummaryToJson).toList()),
    );
    notifyListeners();
  }

  Future<void> addSearchKeyword(String keyword) async {
    final cleaned = keyword.trim();
    if (cleaned.isEmpty) return;
    _recentSearches.removeWhere((k) => k.toLowerCase() == cleaned.toLowerCase());
    _recentSearches.insert(0, cleaned);
    if (_recentSearches.length > 12) {
      _recentSearches = _recentSearches.sublist(0, 12);
    }
    await _prefs?.setStringList(_searchesKey, _recentSearches);
    notifyListeners();
  }

  Future<void> clearSearches() async {
    _recentSearches.clear();
    await _prefs?.remove(_searchesKey);
    notifyListeners();
  }

  Future<void> setLayoutMode(UiLayoutMode mode) async {
    _layoutMode = mode;
    await _prefs?.setString(_layoutModeKey, mode.name);
    notifyListeners();
  }

  Future<void> setAutoSkipAdsEnabled(bool enabled) async {
    _autoSkipAdsEnabled = enabled;
    _autoSkipAdsSuppressedForSession = false;
    await _prefs?.setBool(_autoSkipAdsKey, enabled);
    notifyListeners();
  }

  void suppressAutoSkipAdsForSession() {
    if (_autoSkipAdsSuppressedForSession) return;
    _autoSkipAdsSuppressedForSession = true;
    notifyListeners();
  }

  Map<String, dynamic> _filmSummaryToJson(FilmSummary f) => {
        'name': f.name,
        'original_name': f.originalName,
        'slug': f.slug,
        'year': f.year,
        'description': f.description,
        'total_episodes': f.totalEpisodes,
        'current_episode': f.currentEpisode,
        'time': f.time,
        'quality': f.quality,
        'language': f.language,
        'director': f.director,
        'casts': f.casts,
        'thumb_url': f.thumbUrl,
        'thumb_url_webp': f.thumbUrlWebp,
        'poster_url': f.posterUrl,
        'poster_url_webp': f.posterUrlWebp,
      };
}
