import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/film.dart';
import '../services/app_scope.dart';

class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final ValueChanged<bool>? onFocusChanged;
  final bool autofocus;
  final FocusNode? focusNode;
  final BorderRadius borderRadius;
  final double focusScale;
  final Color focusColor;
  final EdgeInsetsGeometry padding;

  const TvFocusable({
    super.key,
    required this.child,
    this.onPressed,
    this.onFocusChanged,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.focusScale = 1.05,
    this.focusColor = const Color(0xFFE50914),
    this.padding = EdgeInsets.zero,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.gameButtonA) {
        widget.onPressed?.call();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isTv = AppScope.maybeOf(context)?.isTvMode ?? false;
    if (!isTv) {
      // On Mobile/iOS/DeX, keep the child completely undecorated (no Focus ring, no scale, no double border).
      if (widget.onPressed == null) {
        return widget.child;
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: widget.child,
      );
    }

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (hasFocus) {
        if (_focused != hasFocus) {
          setState(() => _focused = hasFocus);
          widget.onFocusChanged?.call(hasFocus);
        }
      },
      onKeyEvent: _handleKey,
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _focused ? widget.focusScale : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: widget.padding,
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              border: Border.all(
                color: _focused ? widget.focusColor : Colors.transparent,
                width: _focused ? 2.5 : 0,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: widget.focusColor.withValues(alpha: 0.45),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: ExcludeFocus(child: widget.child),
          ),
        ),
      ),
    );
  }
}

class FilmPosterImage extends StatelessWidget {
  final String primaryUrl;
  final String fallbackUrl;
  final BoxFit fit;
  final BorderRadius borderRadius;

  const FilmPosterImage({
    super.key,
    required this.primaryUrl,
    this.fallbackUrl = '',
    this.fit = BoxFit.cover,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  @override
  Widget build(BuildContext context) {
    final url = primaryUrl.isNotEmpty ? primaryUrl : fallbackUrl;
    if (url.isEmpty) {
      return _placeholder();
    }
    return ClipRRect(
      borderRadius: borderRadius,
      child: CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        placeholder: (_, __) => _placeholder(),
        errorWidget: (_, __, ___) {
          if (fallbackUrl.isNotEmpty && fallbackUrl != url) {
            return CachedNetworkImage(
              imageUrl: fallbackUrl,
              fit: fit,
              placeholder: (_, __) => _placeholder(),
              errorWidget: (_, __, ___) => _placeholder(icon: Icons.broken_image_outlined),
            );
          }
          return _placeholder(icon: Icons.movie_outlined);
        },
      ),
    );
  }

  Widget _placeholder({IconData icon = Icons.movie_creation_outlined}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2E),
        borderRadius: borderRadius,
      ),
      child: Center(
        child: Icon(icon, color: Colors.white24, size: 32),
      ),
    );
  }
}

class FilmCard extends StatefulWidget {
  final FilmSummary film;
  final VoidCallback onTap;
  final double? width;
  final bool autofocus;
  final String? subtitleOverride;

  const FilmCard({
    super.key,
    required this.film,
    required this.onTap,
    this.width,
    this.autofocus = false,
    this.subtitleOverride,
  });

  @override
  State<FilmCard> createState() => _FilmCardState();
}

class _FilmCardState extends State<FilmCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.maybeOf(context);
    final isTv = scope?.isTvMode ?? false;
    final isWide = scope?.isWideLayout(context) ?? false;
    final film = widget.film;

    final badgeText = [
      if (film.quality.isNotEmpty) film.quality,
      if (film.currentEpisode.isNotEmpty) film.currentEpisode,
    ].join(' · ');

    Widget cardContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: (!isTv && isWide && _hovered)
                    ? Colors.white54
                    : Colors.transparent,
                width: (!isTv && isWide && _hovered) ? 1.5 : 0,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FilmPosterImage(
                  primaryUrl: film.preferredThumb,
                  fallbackUrl: film.preferredPoster,
                  borderRadius: BorderRadius.circular(10),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 54,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.82),
                        ],
                      ),
                    ),
                  ),
                ),
                if (badgeText.isNotEmpty)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE50914).withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                if (film.language.isNotEmpty)
                  Positioned(
                    bottom: 6,
                    left: 6,
                    right: 6,
                    child: Text(
                      film.language,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          film.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          widget.subtitleOverride ??
              [
                if (film.year.isNotEmpty) film.year,
                if (film.originalName.isNotEmpty) film.originalName,
              ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 11,
          ),
        ),
      ],
    );

    if (!isTv && isWide) {
      cardContent = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedScale(
          scale: _hovered ? 1.03 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: cardContent,
        ),
      );
    }

    return SizedBox(
      width: widget.width,
      child: TvFocusable(
        autofocus: isTv && widget.autofocus,
        onPressed: widget.onTap,
        borderRadius: BorderRadius.circular(12),
        child: cardContent,
      ),
    );
  }
}
