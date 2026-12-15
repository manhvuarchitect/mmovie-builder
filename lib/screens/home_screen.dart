import 'dart:ui';
import 'package:flutter/material.dart';
import '../constants/nguonc_catalog.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'category_grid_screen.dart';
import 'detail_screen.dart';

class _HomeSectionData {
  final FilterOption filter;
  final List<FilmSummary> items;

  const _HomeSectionData({required this.filter, required this.items});
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<FilterOption> _homeFilters = [
    NguoncCatalog.latestOption,
    FilterOption(label: 'Phim bộ mới', slug: 'phim-bo', type: FilterType.category),
    FilterOption(label: 'Phim lẻ hay', slug: 'phim-le', type: FilterType.category),
    FilterOption(label: 'TV Shows', slug: 'tv-shows', type: FilterType.category),
    FilterOption(label: 'Hoạt Hình', slug: 'hoat-hinh', type: FilterType.genre),
    FilterOption(label: 'Hành Động', slug: 'hanh-dong', type: FilterType.genre),
    FilterOption(label: 'Phim Việt Nam', slug: 'viet-nam', type: FilterType.country),
  ];

  List<_HomeSectionData> _sections = const [];
  bool _loading = true;
  String? _error;
  int _heroIndex = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sections.isEmpty && _loading && _error == null) {
      _loadHome();
    }
  }

  Future<void> _loadHome() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = AppScope.of(context).api;
      final results = await Future.wait(
        _homeFilters.map((f) async {
          try {
            final res = await api.getFilms(f, page: 1);
            return _HomeSectionData(filter: f, items: res.items);
          } catch (_) {
            return _HomeSectionData(filter: f, items: const []);
          }
        }),
      );
      if (!mounted) return;
      final nonEmpty = results.where((s) => s.items.isNotEmpty).toList();
      if (nonEmpty.isEmpty) {
        setState(() {
          _error = 'Không thể tải danh sách phim từ máy chủ dữ liệu.';
          _loading = false;
        });
      } else {
        setState(() {
          _sections = nonEmpty;
          _heroIndex = 0;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openDetail(FilmSummary film) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailScreen(slug: film.slug, preview: film)),
    );
  }

  void _openCategory(FilterOption filter) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CategoryGridScreen(filter: filter)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final isTv = scope.isTvMode;
    final isWide = scope.isWideLayout(context);
    final spacious = isTv || isWide;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: Colors.white38),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              TvFocusable(
                autofocus: isTv,
                onPressed: _loadHome,
                child: ElevatedButton.icon(
                  onPressed: _loadHome,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tải lại'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final heroItems = _sections.first.items.take(5).toList();
    final currentHero = heroItems.isNotEmpty ? heroItems[_heroIndex % heroItems.length] : null;

    return RefreshIndicator(
      onRefresh: _loadHome,
      child: AnimatedBuilder(
        animation: scope.storage,
        builder: (context, _) {
          final history = scope.storage.history;
          return ListView(
            padding: EdgeInsets.only(bottom: spacious ? 40 : 24),
            children: [
              if (currentHero != null) _buildHeroBanner(currentHero, heroItems, isTv: isTv, spacious: spacious),
              if (history.isNotEmpty) _buildContinueWatching(history, isTv: isTv, isWide: isWide),
              for (final section in _sections) _buildSectionRow(section, isTv: isTv, isWide: isWide),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeroBanner(
    FilmSummary hero,
    List<FilmSummary> heroItems, {
    required bool isTv,
    required bool spacious,
  }) {
    return Container(
      height: spacious ? 360 : 310,
      margin: EdgeInsets.fromLTRB(spacious ? 28 : 14, spacious ? 16 : 8, spacious ? 28 : 14, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FilmPosterImage(
              primaryUrl: hero.preferredPoster,
              fallbackUrl: hero.preferredThumb,
              borderRadius: BorderRadius.zero,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    const Color(0xFF0B0D14).withValues(alpha: 0.94),
                    const Color(0xFF0B0D14).withValues(alpha: 0.65),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    const Color(0xFF0B0D14).withValues(alpha: 0.92),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(spacious ? 28 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      if (hero.quality.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE50914),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            hero.quality,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (hero.year.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(hero.year, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                      if (hero.language.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text('· ${hero.language}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hero.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: spacious ? 28 : 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (hero.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      width: spacious ? 540 : double.infinity,
                      child: Text(
                        hero.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      TvFocusable(
                        autofocus: isTv,
                        onPressed: () => _openDetail(hero),
                        child: ElevatedButton.icon(
                          onPressed: () => _openDetail(hero),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFE50914),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Xem phim', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (heroItems.length > 1)
                        TvFocusable(
                          onPressed: () => setState(() => _heroIndex = (_heroIndex + 1) % heroItems.length),
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _heroIndex = (_heroIndex + 1) % heroItems.length),
                            icon: const Icon(Icons.swap_horiz),
                            label: const Text('Phim nổi bật khác'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContinueWatching(
    List<WatchHistoryEntry> history, {
    required bool isTv,
    required bool isWide,
  }) {
    final spacious = isTv || isWide;
    final cardWidth = spacious ? 156.0 : 120.0;
    final recent = history.take(12).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(spacious ? 28 : 14, 12, spacious ? 28 : 14, 10),
          child: const Text(
            'Tiếp tục xem',
            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        _HorizontalFilmRow(
          height: spacious ? 268 : 222,
          horizontalPadding: spacious ? 28 : 14,
          spacing: spacious ? 16 : 10,
          showScrollArrows: isWide && !isTv,
          itemCount: recent.length,
          itemBuilder: (context, index) {
            final entry = recent[index];
            final summary = FilmSummary(
              name: entry.name,
              originalName: entry.originalName,
              slug: entry.slug,
              year: '',
              description: '',
              totalEpisodes: 1,
              currentEpisode: entry.episodeName,
              time: '',
              quality: '',
              language: entry.serverName,
              director: '',
              casts: '',
              thumbUrl: entry.thumbUrl,
              thumbUrlWebp: entry.thumbUrl,
              posterUrl: entry.posterUrl,
              posterUrlWebp: entry.posterUrl,
              tmdb: const ExternalLinkInfo(),
              imdb: const ExternalLinkInfo(),
            );
            return FilmCard(
              film: summary,
              width: cardWidth,
              subtitleOverride: 'Tập ${entry.episodeName} · ${entry.serverName}',
              onTap: () => _openDetail(summary),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectionRow(
    _HomeSectionData section, {
    required bool isTv,
    required bool isWide,
  }) {
    final spacious = isTv || isWide;
    final cardWidth = spacious ? 156.0 : 120.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(spacious ? 28 : 14, 14, spacious ? 28 : 14, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                section.filter.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TvFocusable(
                onPressed: () => _openCategory(section.filter),
                borderRadius: BorderRadius.circular(18),
                child: TextButton.icon(
                  onPressed: () => _openCategory(section.filter),
                  icon: const Text('Xem tất cả'),
                  label: const Icon(Icons.chevron_right, size: 18),
                ),
              ),
            ],
          ),
        ),
        _HorizontalFilmRow(
          height: spacious ? 268 : 222,
          horizontalPadding: spacious ? 28 : 14,
          spacing: spacious ? 16 : 10,
          showScrollArrows: isWide && !isTv,
          itemCount: section.items.length,
          itemBuilder: (context, index) {
            final film = section.items[index];
            return FilmCard(
              film: film,
              width: cardWidth,
              onTap: () => _openDetail(film),
            );
          },
        ),
      ],
    );
  }
}

class _MouseDragScrollBehavior extends MaterialScrollBehavior {
  const _MouseDragScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
}

class _HorizontalFilmRow extends StatefulWidget {
  final double height;
  final double horizontalPadding;
  final double spacing;
  final bool showScrollArrows;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const _HorizontalFilmRow({
    required this.height,
    required this.horizontalPadding,
    required this.spacing,
    required this.showScrollArrows,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<_HorizontalFilmRow> createState() => _HorizontalFilmRowState();
}

class _HorizontalFilmRowState extends State<_HorizontalFilmRow> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final target = (_scrollController.offset + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ScrollConfiguration(
      behavior: const _MouseDragScrollBehavior(),
      child: ListView.separated(
        controller: _scrollController,
        padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
        scrollDirection: Axis.horizontal,
        itemCount: widget.itemCount,
        separatorBuilder: (_, __) => SizedBox(width: widget.spacing),
        itemBuilder: widget.itemBuilder,
      ),
    );

    if (!widget.showScrollArrows) {
      return SizedBox(height: widget.height, child: list);
    }

    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          list,
          Positioned(
            left: 4,
            top: 0,
            bottom: 40,
            child: Center(
              child: _arrowButton(
                icon: Icons.chevron_left_rounded,
                onTap: () => _scrollBy(-480),
              ),
            ),
          ),
          Positioned(
            right: 4,
            top: 0,
            bottom: 40,
            child: Center(
              child: _arrowButton(
                icon: Icons.chevron_right_rounded,
                onTap: () => _scrollBy(480),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _arrowButton({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.black.withValues(alpha: 0.65),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }
}
