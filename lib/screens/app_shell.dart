import 'package:flutter/material.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';
import 'explore_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  static const List<_NavDestination> _destinations = [
    _NavDestination(label: 'Trang chủ', icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
    _NavDestination(label: 'Khám phá', icon: Icons.explore_outlined, activeIcon: Icons.explore_rounded),
    _NavDestination(label: 'Tìm kiếm', icon: Icons.search_rounded, activeIcon: Icons.search_rounded),
    _NavDestination(label: 'Thư viện', icon: Icons.video_library_outlined, activeIcon: Icons.video_library_rounded),
  ];

  static const List<Widget> _pages = [
    HomeScreen(),
    ExploreScreen(),
    SearchScreen(),
    LibraryScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        scope.storage,
        if (scope.playerSession != null) scope.playerSession!,
      ]),
      builder: (context, _) {
        final isTv = scope.isTvMode;
        final isWide = scope.isWideLayout(context);
        final useSideRail = isTv || isWide;
        final canPopRoot = !(scope.playerSession?.isExpanded ?? false);
        if (useSideRail) {
          Widget bodyContent = IndexedStack(
            index: _selectedIndex,
            children: _pages,
          );
          if (isWide) {
            bodyContent = Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppScope.maxContentWidth),
                child: bodyContent,
              ),
            );
          }
          return PopScope(
            canPop: canPopRoot,
            child: Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    _buildSideRail(isTv: isTv),
                    Expanded(child: bodyContent),
                  ],
                ),
              ),
            ),
          );
        }

        return PopScope(
          canPop: canPopRoot,
          child: Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Image.asset(
                  'assets/mMovie_logo_trim.png',
                  height: 34,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 10),
                const Text('m.Movie', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          body: IndexedStack(
            index: _selectedIndex,
            children: _pages,
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
            backgroundColor: const Color(0xFF111522),
            indicatorColor: const Color(0xFFE50914).withValues(alpha: 0.25),
            destinations: _destinations
                .map(
                  (d) => NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.activeIcon, color: const Color(0xFFE50914)),
                    label: d.label,
                  ),
                )
                .toList(),
          ),
        ),
        );
      },
    );
  }

  Widget _buildSideRail({required bool isTv}) {
    return Container(
      width: 210,
      color: const Color(0xFF10131F),
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Image.asset(
                  'assets/mMovie_logo_trim.png',
                  height: 36,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isTv ? 'm.Movie TV' : 'm.Movie',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          for (int i = 0; i < _destinations.length; i++) ...[
            _buildRailItem(i, _destinations[i], isTv: isTv),
            const SizedBox(height: 8),
          ],
          const Spacer(),
          if (isTv)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'D-Pad: Điều hướng\nOK: Chọn phim',
                style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRailItem(int index, _NavDestination dest, {required bool isTv}) {
    final selected = _selectedIndex == index;
    final tile = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFE50914).withValues(alpha: 0.22) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            selected ? dest.activeIcon : dest.icon,
            color: selected ? const Color(0xFFE50914) : Colors.white70,
          ),
          const SizedBox(width: 12),
          Text(
            dest.label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white70,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    if (isTv) {
      return TvFocusable(
        onPressed: () => setState(() => _selectedIndex = index),
        borderRadius: BorderRadius.circular(12),
        child: tile,
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedIndex = index),
        borderRadius: BorderRadius.circular(12),
        child: tile,
      ),
    );
  }
}

class _NavDestination {
  final String label;
  final IconData icon;
  final IconData activeIcon;

  const _NavDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}
