import 'package:flutter/material.dart';
import '../constants/nguonc_catalog.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'detail_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  int _groupIndex = 0;
  FilterOption _activeFilter = NguoncCatalog.categories.first;
  FilmListResponse? _response;
  bool _loading = true;
  String? _error;
  int _page = 1;

  static const List<String> _groups = [
    'Danh mục',
    'Thể loại',
    'Quốc gia',
    'Ngôn ngữ',
    'Năm phát hành',
  ];

  List<FilterOption> get _currentOptions {
    switch (_groupIndex) {
      case 0:
        return [NguoncCatalog.latestOption, ...NguoncCatalog.categories];
      case 1:
        return NguoncCatalog.genres;
      case 2:
        return NguoncCatalog.countries;
      case 3:
        return NguoncCatalog.languages;
      default:
        return NguoncCatalog.years;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_response == null && _loading && _error == null) {
      _load(_activeFilter, 1);
    }
  }

  Future<void> _load(FilterOption filter, int page) async {
    setState(() {
      _activeFilter = filter;
      _page = page;
      _loading = true;
      _error = null;
    });
    try {
      final res = await AppScope.of(context).api.getFilms(filter, page: page);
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(spacious ? 28 : 14, 12, spacious ? 28 : 14, 8),
          child: SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _groups.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final selected = idx == _groupIndex;
                return TvFocusable(
                  onPressed: () {
                    setState(() => _groupIndex = idx);
                    final firstOpt = _currentOptions.first;
                    _load(firstOpt, 1);
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: ChoiceChip(
                    label: Text(_groups[idx]),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _groupIndex = idx);
                      final firstOpt = _currentOptions.first;
                      _load(firstOpt, 1);
                    },
                  ),
                );
              },
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14),
            scrollDirection: Axis.horizontal,
            itemCount: _currentOptions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final opt = _currentOptions[idx];
              final selected = opt.slug == _activeFilter.slug && opt.type == _activeFilter.type;
              return TvFocusable(
                onPressed: () => _load(opt, 1),
                borderRadius: BorderRadius.circular(18),
                child: FilterChip(
                  label: Text(opt.label),
                  selected: selected,
                  onSelected: (_) => _load(opt, 1),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _buildGrid(crossAxisCount, spacious)),
      ],
    );
  }

  Widget _buildGrid(int crossAxisCount, bool spacious) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => _load(_activeFilter, _page),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    final items = _response?.items ?? const [];
    final paginate = _response?.paginate;
    if (items.isEmpty) {
      return const Center(
        child: Text('Không tìm thấy phim phù hợp.', style: TextStyle(color: Colors.white60)),
      );
    }

    return Column(
      children: [
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14, vertical: 10),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: spacious ? 18 : 10,
              mainAxisSpacing: spacious ? 18 : 12,
              childAspectRatio: 0.54,
            ),
            itemCount: items.length,
            itemBuilder: (context, idx) {
              final film = items[idx];
              return FilmCard(
                film: film,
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: const Color(0xFF111522),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TvFocusable(
                  onPressed: _page > 1 ? () => _load(_activeFilter, _page - 1) : null,
                  child: OutlinedButton.icon(
                    onPressed: _page > 1 ? () => _load(_activeFilter, _page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Trước'),
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  '${paginate.currentPage} / ${paginate.totalPage}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 14),
                TvFocusable(
                  onPressed: paginate.hasNextPage ? () => _load(_activeFilter, _page + 1) : null,
                  child: OutlinedButton.icon(
                    onPressed: paginate.hasNextPage ? () => _load(_activeFilter, _page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Sau'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
