import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/nguonc_catalog.dart';
import '../models/film.dart';

class NguoncApiException implements Exception {
  final String message;
  final int? statusCode;

  const NguoncApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class _CacheEntry {
  final DateTime expiresAt;
  final Object data;

  const _CacheEntry(this.expiresAt, this.data);
}

class NguoncApiService {
  NguoncApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, _CacheEntry> _cache = {};
  static const Duration _cacheTtl = Duration(minutes: 5);
  static const Duration _timeout = Duration(seconds: 15);

  Future<FilmListResponse> getFilms(FilterOption filter, {int page = 1}) {
    final safePage = page < 1 ? 1 : page;
    switch (filter.type) {
      case FilterType.latest:
        return getLatestFilms(page: safePage);
      case FilterType.category:
        return getFilmsByCategory(filter.slug, page: safePage);
      case FilterType.genre:
        return getFilmsByGenre(filter.slug, page: safePage);
      case FilterType.country:
        return getFilmsByCountry(filter.slug, page: safePage);
      case FilterType.language:
        return getFilmsByLanguage(filter.slug, page: safePage);
      case FilterType.year:
        return getFilmsByYear(filter.slug, page: safePage);
    }
  }

  Future<FilmListResponse> getLatestFilms({int page = 1}) {
    return _fetchList('/films/phim-moi-cap-nhat?page=$page');
  }

  Future<FilmListResponse> getFilmsByCategory(String slug, {int page = 1}) {
    return _fetchList('/films/danh-sach/$slug?page=$page');
  }

  Future<FilmListResponse> getFilmsByGenre(String slug, {int page = 1}) {
    return _fetchList('/films/the-loai/$slug?page=$page');
  }

  Future<FilmListResponse> getFilmsByCountry(String slug, {int page = 1}) {
    return _fetchList('/films/quoc-gia/$slug?page=$page');
  }

  Future<FilmListResponse> getFilmsByYear(String year, {int page = 1}) {
    return _fetchList('/films/nam-phat-hanh/$year?page=$page');
  }

  Future<FilmListResponse> getFilmsByLanguage(String slug, {int page = 1}) {
    return _fetchList('/films/ngon-ngu/$slug?page=$page');
  }

  Future<FilmListResponse> searchFilms(String keyword, {int page = 1}) {
    final encoded = Uri.encodeQueryComponent(keyword.trim());
    return _fetchList('/films/search?keyword=$encoded&page=$page');
  }

  Future<FilmDetail> getFilmDetail(String slug) async {
    final path = '/film/$slug';
    final cached = _getCached<FilmDetail>(path);
    if (cached != null) return cached;

    final json = await _getJson(path);
    final detail = FilmDetail.fromJson(json);
    _setCache(path, detail);
    return detail;
  }

  Future<FilmListResponse> _fetchList(String path) async {
    final cached = _getCached<FilmListResponse>(path);
    if (cached != null) return cached;

    final json = await _getJson(path);
    final result = FilmListResponse.fromJson(json);
    _setCache(path, result);
    return result;
  }

  T? _getCached<T>(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      _cache.remove(key);
      return null;
    }
    if (entry.data is T) return entry.data as T;
    return null;
  }

  void _setCache(String key, Object data) {
    if (_cache.length > 120) {
      _cache.clear();
    }
    _cache[key] = _CacheEntry(DateTime.now().add(_cacheTtl), data);
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    final uri = Uri.parse('${NguoncCatalog.baseUrl}$path');
    try {
      final response = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(_timeout);

      if (response.statusCode == 404) {
        throw const NguoncApiException('Không tìm thấy phim hoặc danh mục yêu cầu (404).', statusCode: 404);
      }
      if (response.statusCode == 422) {
        throw const NguoncApiException('Tham số truy vấn không hợp lệ (422).', statusCode: 422);
      }
      if (response.statusCode == 429) {
        throw const NguoncApiException('Gửi yêu cầu quá nhanh (429), vui lòng đợi vài giây rồi thử lại.', statusCode: 429);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw NguoncApiException('Lỗi máy chủ API (HTTP ${response.statusCode}).', statusCode: response.statusCode);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const NguoncApiException('Phản hồi API không đúng định dạng JSON.');
      }
      if (decoded['status'] == 'error') {
        throw NguoncApiException((decoded['message'] ?? 'API trả về lỗi.').toString());
      }
      return decoded;
    } on TimeoutException {
      throw const NguoncApiException('Kết nối tới máy chủ dữ liệu bị quá thời gian chờ (15s).');
    } on NguoncApiException {
      rethrow;
    } catch (e) {
      throw NguoncApiException('Không thể kết nối API: $e');
    }
  }
}
