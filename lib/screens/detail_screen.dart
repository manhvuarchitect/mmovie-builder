import 'package:flutter/material.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'player_screen.dart';

class DetailScreen extends StatefulWidget {
  final String slug;
  final FilmSummary? preview;

  const DetailScreen({
    super.key,
    required this.slug,
    this.preview,
  });

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  FilmDetail? _detail;
  String? _error;
  bool _loading = true;
  int _selectedServerIndex = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_detail == null && _loading && _error == null) {
      _loadDetail();
    }
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scope = AppScope.of(context);
      final detail = await scope.api.getFilmDetail(widget.slug);
      if (!mounted) return;
      final history = scope.storage.getHistoryForFilm(widget.slug);
      var serverIdx = 0;
      if (history != null) {
        final foundIdx = detail.episodes.indexWhere((s) => s.serverName == history.serverName);
        if (foundIdx >= 0) serverIdx = foundIdx;
      }
      setState(() {
        _detail = detail;
        _selectedServerIndex = serverIdx;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openPlayer({required int serverIndex, required int episodeIndex}) {
    final detail = _detail;
    if (detail == null || detail.episodes.isEmpty) return;
    final session = AppScope.of(context).playerSession;
    if (session != null) {
      session.open(
        film: detail,
        serverIndex: serverIndex,
        episodeIndex: episodeIndex,
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          film: detail,
          initialServerIndex: serverIndex,
          initialEpisodeIndex: episodeIndex,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final isTv = scope.isTvMode;
    final isWide = scope.isWideLayout(context);
    final spacious = isTv || isWide;
    final summary = _detail?.summary ?? widget.preview;

    Widget detailContent = Padding(
      padding: EdgeInsets.symmetric(horizontal: spacious ? 36 : 16, vertical: 16),
      child: _buildContent(context, scope, isTv: isTv, spacious: spacious),
    );
    if (isWide) {
      detailContent = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppScope.maxContentWidth),
          child: detailContent,
        ),
      );
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: spacious ? 300 : 240,
            pinned: true,
            title: Text(summary?.name ?? 'Chi tiết phim'),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (summary != null)
                    FilmPosterImage(
                      primaryUrl: summary.preferredPoster,
                      fallbackUrl: summary.preferredThumb,
                      borderRadius: BorderRadius.zero,
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.3),
                          const Color(0xFF0B0D14),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: detailContent,
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppScope scope, {
    required bool isTv,
    required bool spacious,
  }) {
    if (_loading && widget.preview == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final summary = _detail?.summary ?? widget.preview;
    if (summary == null) {
      return Center(
        child: Column(
          children: [
            Text(_error ?? 'Không tải được dữ liệu phim.', style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _loadDetail, child: const Text('Thử lại')),
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: scope.storage,
      builder: (context, _) {
        final isFav = scope.storage.isFavorite(summary.slug);
        final history = scope.storage.getHistoryForFilm(summary.slug);
        final servers = _detail?.episodes ?? const <EpisodeServer>[];
        final activeServer = servers.isNotEmpty && _selectedServerIndex < servers.length
            ? servers[_selectedServerIndex]
            : null;

        int resumeEpisodeIdx = 0;
        if (activeServer != null && history != null) {
          final idx = activeServer.items.indexWhere((e) => e.slug == history.episodeSlug);
          if (idx >= 0) resumeEpisodeIdx = idx;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: spacious ? 160 : 112,
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: FilmPosterImage(
                      primaryUrl: summary.preferredThumb,
                      fallbackUrl: summary.preferredPoster,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary.name,
                        style: TextStyle(
                          fontSize: spacious ? 26 : 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      if (summary.originalName.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          summary.originalName,
                          style: const TextStyle(fontSize: 14, color: Colors.white60),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (summary.year.isNotEmpty) _badge(summary.year),
                          if (summary.quality.isNotEmpty) _badge(summary.quality, accent: true),
                          if (summary.language.isNotEmpty) _badge(summary.language),
                          if (summary.time.isNotEmpty) _badge(summary.time),
                          if (summary.currentEpisode.isNotEmpty) _badge(summary.currentEpisode),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (activeServer != null && activeServer.items.isNotEmpty)
                            TvFocusable(
                              autofocus: isTv,
                              onPressed: () => _openPlayer(
                                serverIndex: _selectedServerIndex,
                                episodeIndex: resumeEpisodeIdx,
                              ),
                              child: ElevatedButton.icon(
                                onPressed: () => _openPlayer(
                                  serverIndex: _selectedServerIndex,
                                  episodeIndex: resumeEpisodeIdx,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFE50914),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                ),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: Text(
                                  history != null
                                      ? 'Tiếp tục (${activeServer.items[resumeEpisodeIdx].name})'
                                      : 'Xem ngay',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          TvFocusable(
                            onPressed: () => scope.storage.toggleFavorite(summary),
                            child: OutlinedButton.icon(
                              onPressed: () => scope.storage.toggleFavorite(summary),
                              icon: Icon(
                                isFav ? Icons.favorite : Icons.favorite_border,
                                color: isFav ? const Color(0xFFE50914) : Colors.white,
                              ),
                              label: Text(isFav ? 'Đã thích' : 'Yêu thích'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    Expanded(child: Text(_error!, style: const TextStyle(color: Colors.amberAccent))),
                    TextButton(onPressed: _loadDetail, child: const Text('Tải lại tập')),
                  ],
                ),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: LinearProgressIndicator(),
              ),
            if (_detail != null) ...[
              if (_detail!.genres.isNotEmpty || _detail!.countries.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ..._detail!.genres.map((g) => _tagChip(g)),
                      ..._detail!.countries.map((c) => _tagChip(c, icon: Icons.public)),
                      if (summary.tmdb.id != null) _tagChip('TMDB #${summary.tmdb.id}'),
                      if (summary.imdb.id != null) _tagChip('IMDb ${summary.imdb.id}'),
                    ],
                  ),
                ),
            ],
            if (summary.description.isNotEmpty) ...[
              const Text(
                'Nội dung phim',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const SizedBox(height: 6),
              Text(
                summary.description,
                style: const TextStyle(fontSize: 14, height: 1.5, color: Colors.white70),
              ),
              const SizedBox(height: 12),
            ],
            if (summary.director.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Đạo diễn: ${summary.director}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ),
            if (summary.casts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Diễn viên: ${summary.casts}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ),
            if (servers.isNotEmpty) ...[
              const Divider(color: Colors.white12),
              const SizedBox(height: 10),
              const Text(
                'Danh sách máy chủ & tập phim',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(servers.length, (i) {
                  final selected = i == _selectedServerIndex;
                  return TvFocusable(
                    onPressed: () => setState(() => _selectedServerIndex = i),
                    borderRadius: BorderRadius.circular(20),
                    child: ChoiceChip(
                      label: Text(servers[i].serverName),
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedServerIndex = i),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 14),
              if (activeServer != null)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: List.generate(activeServer.items.length, (epIdx) {
                    final ep = activeServer.items[epIdx];
                    final isLastWatched = history?.episodeSlug == ep.slug &&
                        history?.serverName == activeServer.serverName;
                    return TvFocusable(
                      onPressed: () => _openPlayer(
                        serverIndex: _selectedServerIndex,
                        episodeIndex: epIdx,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 72),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isLastWatched
                              ? const Color(0xFFE50914)
                              : const Color(0xFF1A2030),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isLastWatched ? Colors.white54 : Colors.white12,
                          ),
                        ),
                        child: Text(
                          ep.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
            ],
            const SizedBox(height: 40),
          ],
        );
      },
    );
  }

  Widget _badge(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? const Color(0xFFE50914) : const Color(0xFF1E2538),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _tagChip(String text, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161B29),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: Colors.white60),
            const SizedBox(width: 4),
          ],
          Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }
}
