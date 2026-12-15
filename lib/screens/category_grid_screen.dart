import 'package:flutter/material.dart';
import '../constants/nguonc_catalog.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'detail_screen.dart';

class CategoryGridScreen extends StatefulWidget {
  final FilterOption filter;

  const CategoryGridScreen({super.key, required this.filter});

  @override
  State<CategoryGridScreen> createState() => _CategoryGridScreenState();
}

class _CategoryGridScreenState extends State<CategoryGridScreen> {
  FilmListResponse? _response;
  String? _error;
  bool _loading = true;
  int _page = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_response == null && _loading && _error == null) {
      _loadPage(1);
    }
  }

  Future<void> _loadPage(int page) async {
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      final res = await AppScope.of(context).api.getFilms(widget.filter, page: page);
      if (!mounted) return;
      setState(() {
        _response = res;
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

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final isTv = scope.isTvMode;
    final isWide = scope.isWideLayout(context);
    final spacious = isTv || isWide;
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = isTv || width >= 1000
        ? 5
        : width >= 720
            ? 4
            : 3;

    Widget body = _buildBody(crossAxisCount, isTv: isTv, spacious: spacious);
    if (isWide) {
      body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppScope.maxContentWidth),
          child: body,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_response?.categoryName ?? widget.filter.label),
      ),
      body: body,
    );
  }

  Widget _buildBody(int crossAxisCount, {required bool isTv, required bool spacious}) {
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
              const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.white38),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              TvFocusable(
                autofocus: isTv,
                onPressed: () => _loadPage(_page),
                child: ElevatedButton.icon(
                  onPressed: () => _loadPage(_page),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử lại'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final items = _response?.items ?? const [];
    final paginate = _response?.paginate;

    if (items.isEmpty) {
      return const Center(
        child: Text('Không có phim nào trong mục này.', style: TextStyle(color: Colors.white60)),
      );
    }

    return Column(
      children: [
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14, vertical: 14),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: spacious ? 18 : 10,
              mainAxisSpacing: spacious ? 18 : 12,
              childAspectRatio: 0.54,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final film = items[index];
              return FilmCard(
                film: film,
                autofocus: isTv && index == 0,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => DetailScreen(slug: film.slug, preview: film)),
                  );
                },
              );
            },
          ),
        ),
        if (paginate != null && paginate.totalPage > 1)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFF111522),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TvFocusable(
                  onPressed: _page > 1 ? () => _loadPage(_page - 1) : null,
                  child: OutlinedButton.icon(
                    onPressed: _page > 1 ? () => _loadPage(_page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Trang trước'),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  'Trang ${paginate.currentPage} / ${paginate.totalPage}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 16),
                TvFocusable(
                  onPressed: paginate.hasNextPage ? () => _loadPage(_page + 1) : null,
                  child: OutlinedButton.icon(
                    onPressed: paginate.hasNextPage ? () => _loadPage(_page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Trang sau'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
