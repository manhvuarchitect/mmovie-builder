class ExternalLinkInfo {
  final String? id;
  final String? type;
  final int? season;
  final String? url;

  const ExternalLinkInfo({
    this.id,
    this.type,
    this.season,
    this.url,
  });

  factory ExternalLinkInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ExternalLinkInfo();
    final rawId = json['id'];
    final rawSeason = json['season'];
    return ExternalLinkInfo(
      id: rawId?.toString(),
      type: json['type']?.toString(),
      season: rawSeason is int ? rawSeason : int.tryParse(rawSeason?.toString() ?? ''),
      url: json['url']?.toString(),
    );
  }
}

class PaginateInfo {
  final int currentPage;
  final int totalPage;
  final int totalItems;
  final int itemsPerPage;

  const PaginateInfo({
    required this.currentPage,
    required this.totalPage,
    required this.totalItems,
    required this.itemsPerPage,
  });

  factory PaginateInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const PaginateInfo(
        currentPage: 1,
        totalPage: 1,
        totalItems: 0,
        itemsPerPage: 10,
      );
    }
    return PaginateInfo(
      currentPage: _parseInt(json['current_page'], fallback: 1),
      totalPage: _parseInt(json['total_page'], fallback: 1),
      totalItems: _parseInt(json['total_items'], fallback: 0),
      itemsPerPage: _parseInt(json['items_per_page'], fallback: 10),
    );
  }

  bool get hasNextPage => currentPage < totalPage;
}

class FilmSummary {
  final String name;
  final String originalName;
  final String slug;
  final String year;
  final String description;
  final int totalEpisodes;
  final String currentEpisode;
  final String time;
  final String quality;
  final String language;
  final String director;
  final String casts;
  final String thumbUrl;
  final String thumbUrlWebp;
  final String posterUrl;
  final String posterUrlWebp;
  final ExternalLinkInfo tmdb;
  final ExternalLinkInfo imdb;

  const FilmSummary({
    required this.name,
    required this.originalName,
    required this.slug,
    required this.year,
    required this.description,
    required this.totalEpisodes,
    required this.currentEpisode,
    required this.time,
    required this.quality,
    required this.language,
    required this.director,
    required this.casts,
    required this.thumbUrl,
    required this.thumbUrlWebp,
    required this.posterUrl,
    required this.posterUrlWebp,
    required this.tmdb,
    required this.imdb,
  });

  String get preferredThumb => thumbUrlWebp.isNotEmpty ? thumbUrlWebp : (thumbUrl.isNotEmpty ? thumbUrl : posterUrl);
  String get preferredPoster => posterUrlWebp.isNotEmpty ? posterUrlWebp : (posterUrl.isNotEmpty ? posterUrl : thumbUrl);

  factory FilmSummary.fromJson(Map<String, dynamic> json) {
    return FilmSummary(
      name: (json['name'] ?? '').toString(),
      originalName: (json['original_name'] ?? '').toString(),
      slug: (json['slug'] ?? '').toString(),
      year: (json['year'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      totalEpisodes: _parseInt(json['total_episodes'], fallback: 1),
      currentEpisode: (json['current_episode'] ?? '').toString(),
      time: (json['time'] ?? '').toString(),
      quality: (json['quality'] ?? '').toString(),
      language: (json['language'] ?? '').toString(),
      director: (json['director'] ?? '').toString(),
      casts: (json['casts'] ?? '').toString(),
      thumbUrl: (json['thumb_url'] ?? '').toString(),
      thumbUrlWebp: (json['thumb_url_webp'] ?? '').toString(),
      posterUrl: (json['poster_url'] ?? '').toString(),
      posterUrlWebp: (json['poster_url_webp'] ?? '').toString(),
      tmdb: ExternalLinkInfo.fromJson(json['tmdb'] as Map<String, dynamic>?),
      imdb: ExternalLinkInfo.fromJson(json['imdb'] as Map<String, dynamic>?),
    );
  }
}

class FilmListResponse {
  final String status;
  final PaginateInfo paginate;
  final List<FilmSummary> items;
  final String? categoryName;

  const FilmListResponse({
    required this.status,
    required this.paginate,
    required this.items,
    this.categoryName,
  });

  factory FilmListResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final cat = json['cat'] as Map<String, dynamic>?;
    return FilmListResponse(
      status: (json['status'] ?? 'success').toString(),
      paginate: PaginateInfo.fromJson(json['paginate'] as Map<String, dynamic>?),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(FilmSummary.fromJson)
          .toList(),
      categoryName: cat?['title']?.toString() ?? cat?['name']?.toString(),
    );
  }
}

class EpisodeItem {
  final String name;
  final String slug;
  final String embed;

  const EpisodeItem({
    required this.name,
    required this.slug,
    required this.embed,
  });

  factory EpisodeItem.fromJson(Map<String, dynamic> json) {
    return EpisodeItem(
      name: (json['name'] ?? '').toString(),
      slug: (json['slug'] ?? '').toString(),
      embed: (json['embed'] ?? '').toString(),
    );
  }
}

class EpisodeServer {
  final String serverName;
  final List<EpisodeItem> items;

  const EpisodeServer({
    required this.serverName,
    required this.items,
  });

  factory EpisodeServer.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return EpisodeServer(
      serverName: (json['server_name'] ?? 'Server').toString(),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(EpisodeItem.fromJson)
          .where((e) => e.embed.isNotEmpty)
          .toList(),
    );
  }
}

class FilmDetail {
  final String id;
  final FilmSummary summary;
  final Map<String, List<String>> categories;
  final List<EpisodeServer> episodes;

  const FilmDetail({
    required this.id,
    required this.summary,
    required this.categories,
    required this.episodes,
  });

  List<String> get formats => categories['Định dạng'] ?? const [];
  List<String> get genres => categories['Thể loại'] ?? const [];
  List<String> get countries => categories['Quốc gia'] ?? const [];

  factory FilmDetail.fromJson(Map<String, dynamic> json) {
    final movie = (json['movie'] as Map<String, dynamic>?) ?? json;
    final rawCats = movie['category'] as Map<String, dynamic>? ?? const {};
    final parsedCats = <String, List<String>>{};
    for (final entry in rawCats.values) {
      if (entry is Map<String, dynamic>) {
        final group = entry['group'] as Map<String, dynamic>?;
        final groupName = group?['name']?.toString();
        final list = entry['list'] as List<dynamic>? ?? const [];
        if (groupName != null && groupName.isNotEmpty) {
          parsedCats[groupName] = list
              .whereType<Map<String, dynamic>>()
              .map((item) => (item['name'] ?? '').toString())
              .where((name) => name.isNotEmpty)
              .toList();
        }
      }
    }

    final rawEpisodes = movie['episodes'] as List<dynamic>? ?? const [];
    final servers = rawEpisodes
        .whereType<Map<String, dynamic>>()
        .map(EpisodeServer.fromJson)
        .where((s) => s.items.isNotEmpty)
        .toList();

    return FilmDetail(
      id: (movie['id'] ?? '').toString(),
      summary: FilmSummary.fromJson(movie),
      categories: parsedCats,
      episodes: servers,
    );
  }
}

class WatchHistoryEntry {
  final String slug;
  final String name;
  final String originalName;
  final String thumbUrl;
  final String posterUrl;
  final String episodeName;
  final String episodeSlug;
  final String serverName;
  final String embedUrl;
  final int watchedAtMs;

  const WatchHistoryEntry({
    required this.slug,
    required this.name,
    required this.originalName,
    required this.thumbUrl,
    required this.posterUrl,
    required this.episodeName,
    required this.episodeSlug,
    required this.serverName,
    required this.embedUrl,
    required this.watchedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'name': name,
        'original_name': originalName,
        'thumb_url': thumbUrl,
        'poster_url': posterUrl,
        'episode_name': episodeName,
        'episode_slug': episodeSlug,
        'server_name': serverName,
        'embed_url': embedUrl,
        'watched_at_ms': watchedAtMs,
      };

  factory WatchHistoryEntry.fromJson(Map<String, dynamic> json) {
    return WatchHistoryEntry(
      slug: (json['slug'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      originalName: (json['original_name'] ?? '').toString(),
      thumbUrl: (json['thumb_url'] ?? '').toString(),
      posterUrl: (json['poster_url'] ?? '').toString(),
      episodeName: (json['episode_name'] ?? '').toString(),
      episodeSlug: (json['episode_slug'] ?? '').toString(),
      serverName: (json['server_name'] ?? '').toString(),
      embedUrl: (json['embed_url'] ?? '').toString(),
      watchedAtMs: _parseInt(json['watched_at_ms'], fallback: 0),
    );
  }
}

int _parseInt(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}
