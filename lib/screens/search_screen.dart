import 'package:flutter/material.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'detail_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  FilmListResponse? _response;
  bool _loading = false;
  String? _error;
  String _lastQuery = '';
  int _page = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _controller.text = trimmed;
    final scope = AppScope.of(context);
    await scope.storage.addSearchKeyword(trimmed);
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = trimmed;
      _page = page;
    });
    try {
      final res = await scope.api.searchFilms(trimmed, page: page);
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
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(spacious ? 28 : 14, 14, spacious ? 28 : 14, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (val) => _search(val),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên phim tiếng Việt hoặc tên gốc...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _controller.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _controller.clear();
                              setState(() {
                                _response = null;
                                _lastQuery = '';
                                _error = null;
                              });
                            },
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFF161B29),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TvFocusable(
                onPressed: () => _search(_controller.text),
                child: ElevatedButton(
                  onPressed: () => _search(_controller.text),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE50914),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  ),
                  child: const Text('Tìm'),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _buildResults(scope, crossAxisCount, spacious)),
      ],
    );
  }

  Widget _buildResults(AppScope scope, int crossAxisCount, bool spacious) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => _search(_lastQuery, page: _page),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }

    if (_response == null) {
      return AnimatedBuilder(
        animation: scope.storage,
        builder: (context, _) {
          final recents = scope.storage.recentSearches;
          if (recents.isEmpty) {
            return const Center(
              child: Text(
                'Nhập từ khóa để tìm kiếm phim.',
                style: TextStyle(color: Colors.white54),
              ),
            );
          }
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Tìm kiếm gần đây',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    TextButton(
                      onPressed: scope.storage.clearSearches,
                      child: const Text('Xóa lịch sử'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: recents.map((kw) {
                    return TvFocusable(
                      onPressed: () => _search(kw),
                      borderRadius: BorderRadius.circular(20),
                      child: ActionChip(
                        avatar: const Icon(Icons.history, size: 16),
                        label: Text(kw),
                        onPressed: () => _search(kw),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          );
        },
      );
    }

    final items = _response!.items;
    if (items.isEmpty) {
      return Center(
        child: Text(
          'Không tìm thấy phim khớp với "$_lastQuery".',
          style: const TextStyle(color: Colors.white60),
        ),
      );
    }

    final paginate = _response!.paginate;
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
        if (paginate.totalPage > 1)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: const Color(0xFF111522),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: _page > 1 ? () => _search(_lastQuery, page: _page - 1) : null,
                  child: const Text('Trang trước'),
                ),
                const SizedBox(width: 14),
                Text(
                  '${paginate.currentPage} / ${paginate.totalPage}',
                  style: const TextStyle(color: Colors.white),
                ),
                const SizedBox(width: 14),
                OutlinedButton(
                  onPressed: paginate.hasNextPage ? () => _search(_lastQuery, page: _page + 1) : null,
                  child: const Text('Trang sau'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
