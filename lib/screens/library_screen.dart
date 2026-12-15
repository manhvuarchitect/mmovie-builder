import 'package:flutter/material.dart';
import '../services/app_scope.dart';
import '../services/storage_service.dart';
import '../widgets/tv_focusable.dart';
import 'detail_screen.dart';
import 'diagnostics_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final isTv = scope.isTvMode;
    final spacious = isTv || scope.isWideLayout(context);

    return AnimatedBuilder(
      animation: Listenable.merge([
        scope.storage,
        if (scope.playerLogs != null) scope.playerLogs!,
      ]),
      builder: (context, _) {
        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(spacious ? 28 : 14, 14, spacious ? 28 : 14, 8),
              child: Row(
                children: [
                  _tabChip('Lịch sử xem (${scope.storage.history.length})', 0),
                  const SizedBox(width: 10),
                  _tabChip('Yêu thích (${scope.storage.favorites.length})', 1),
                  const SizedBox(width: 10),
                  _tabChip('Cài đặt', 2),
                ],
              ),
            ),
            Expanded(
              child: _tabIndex == 0
                  ? _buildHistory(scope, spacious)
                  : _tabIndex == 1
                      ? _buildFavorites(scope, isTv: isTv, spacious: spacious)
                      : _buildSettings(scope, spacious),
            ),
          ],
        );
      },
    );
  }

  Widget _tabChip(String label, int index) {
    return TvFocusable(
      onPressed: () => setState(() => _tabIndex = index),
      borderRadius: BorderRadius.circular(20),
      child: ChoiceChip(
        label: Text(label),
        selected: _tabIndex == index,
        onSelected: (_) => setState(() => _tabIndex = index),
      ),
    );
  }

  Widget _buildHistory(AppScope scope, bool spacious) {
    final history = scope.storage.history;
    if (history.isEmpty) {
      return const Center(
        child: Text('Chưa có lịch sử xem phim.', style: TextStyle(color: Colors.white54)),
      );
    }

    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14),
            child: TextButton.icon(
              onPressed: scope.storage.clearHistory,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Xóa tất cả'),
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14, vertical: 8),
            itemCount: history.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final item = history[idx];
              return TvFocusable(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => DetailScreen(slug: item.slug)),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141824),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        height: 92,
                        child: FilmPosterImage(
                          primaryUrl: item.thumbUrl,
                          fallbackUrl: item.posterUrl,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (item.originalName.isNotEmpty)
                              Text(
                                item.originalName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                            const SizedBox(height: 6),
                            Text(
                              'Đã xem: Tập ${item.episodeName} · ${item.serverName}',
                              style: const TextStyle(color: Color(0xFFFF6B73), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => scope.storage.removeHistoryItem(item.slug),
                        icon: const Icon(Icons.close, color: Colors.white38),
                        tooltip: 'Xóa',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFavorites(AppScope scope, {required bool isTv, required bool spacious}) {
    final favs = scope.storage.favorites;
    if (favs.isEmpty) {
      return const Center(
        child: Text('Danh sách yêu thích đang trống.', style: TextStyle(color: Colors.white54)),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = isTv || width >= 1000
        ? 5
        : width >= 720
            ? 4
            : 3;

    return GridView.builder(
      padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 14, vertical: 12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: spacious ? 18 : 10,
        mainAxisSpacing: spacious ? 18 : 12,
        childAspectRatio: 0.54,
      ),
      itemCount: favs.length,
      itemBuilder: (context, idx) {
        final film = favs[idx];
        return FilmCard(
          film: film,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => DetailScreen(slug: film.slug, preview: film)),
            );
          },
        );
      },
    );
  }

  Widget _buildSettings(AppScope scope, bool spacious) {
    final mode = scope.storage.layoutMode;
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 16, vertical: 16),
      children: [
        const Text(
          'Chế độ giao diện',
          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _modeTile(scope, UiLayoutMode.auto, 'Tự động (theo thiết bị)', mode),
            _modeTile(scope, UiLayoutMode.mobile, 'Giao diện Mobile', mode),
            _modeTile(scope, UiLayoutMode.tv, 'Giao diện Android TV (D-Pad)', mode),
          ],
        ),
        const SizedBox(height: 24),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Tự động bỏ qua quảng cáo (thử nghiệm)'),
          subtitle: const Text(
            'Mặc định tắt; chỉ bấm nút bỏ qua đang hiển thị trên trang phát.',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
          value: scope.storage.autoSkipAdsEnabled,
          onChanged: scope.storage.setAutoSkipAdsEnabled,
        ),
        const SizedBox(height: 24),
        const Divider(color: Colors.white12),
        const SizedBox(height: 12),
        TvFocusable(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DiagnosticsScreen()),
            );
          },
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            tileColor: const Color(0xFF141824),
            leading: const Icon(Icons.bug_report_outlined, color: Colors.white70),
            title: const Text('Chẩn đoán', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Text(
              'Xem 50 dòng log [PlayerJS] gần nhất (${scope.playerLogs?.entries.length ?? 0} dòng)',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right, color: Colors.white54),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'mMovie@midar.vn',
          style: TextStyle(color: Colors.white60, fontSize: 13),
        ),
      ],
    );
  }

  Widget _modeTile(AppScope scope, UiLayoutMode target, String label, UiLayoutMode current) {
    return TvFocusable(
      onPressed: () => scope.storage.setLayoutMode(target),
      borderRadius: BorderRadius.circular(20),
      child: ChoiceChip(
        label: Text(label),
        selected: current == target,
        onSelected: (_) => scope.storage.setLayoutMode(target),
      ),
    );
  }
}
