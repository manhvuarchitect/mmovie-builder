import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import '../models/film.dart';
import '../services/app_scope.dart';
import '../services/player_log_service.dart';
import '../services/player_session.dart';
import '../widgets/tv_focusable.dart';

/// App-level overlay host that keeps [PlayerScreen] and its WebView mounted
/// across routes when the user collapses playback into Mini-player mode.
class PlayerOverlayHost extends StatefulWidget {
  final PlayerSessionController session;

  const PlayerOverlayHost({super.key, required this.session});

  @override
  State<PlayerOverlayHost> createState() => PlayerOverlayHostState();
}

class PlayerOverlayHostState extends State<PlayerOverlayHost> {
  final GlobalKey<_PlayerScreenState> _playerKey = GlobalKey<_PlayerScreenState>();

  bool handleSystemBack() {
    if (!widget.session.isExpanded) return false;
    return _playerKey.currentState?._handleExternalBack() ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.session,
      builder: (context, _) {
        final film = widget.session.film;
        if (!widget.session.isActive || film == null) {
          return const SizedBox.shrink();
        }
        return PlayerScreen(
          key: _playerKey,
          film: film,
          initialServerIndex: widget.session.serverIndex,
          initialEpisodeIndex: widget.session.episodeIndex,
          session: widget.session,
        );
      },
    );
  }
}

class PlayerScreen extends StatefulWidget {
  final FilmDetail film;
  final int initialServerIndex;
  final int initialEpisodeIndex;
  final PlayerSessionController? session;

  const PlayerScreen({
    super.key,
    required this.film,
    required this.initialServerIndex,
    required this.initialEpisodeIndex,
    this.session,
  });

  /// Vertical swipe distance threshold (32dp in fullscreen/landscape, 48dp in portrait).
  static double verticalSwipeThreshold({
    required bool isFullscreen,
    required Orientation orientation,
  }) {
    return (isFullscreen || orientation == Orientation.landscape) ? 32.0 : 48.0;
  }

  static bool isIntentionalVerticalSwipe({
    required double dx,
    required double dy,
    required double threshold,
  }) {
    return dy.abs() > threshold && dy.abs() > dx.abs() * 1.35;
  }

  /// Pure state reducer for [PlayerBridge] diagnostic/state messages.
  static ({bool pageDialogVisible, bool canControlVideo})? reduceBridgeMessage({
    required String msg,
    required bool pageDialogVisible,
    required bool canControlVideo,
  }) {
    if (msg == 'resume-popup: shown') {
      return (pageDialogVisible: true, canControlVideo: canControlVideo);
    }
    if (msg == 'resume-popup: hidden') {
      return (pageDialogVisible: false, canControlVideo: canControlVideo);
    }
    if (msg == 'control-probe: ok') {
      return (pageDialogVisible: pageDialogVisible, canControlVideo: true);
    }
    if (msg == 'control-probe: no-video' || msg.startsWith('control-probe: error')) {
      return (pageDialogVisible: pageDialogVisible, canControlVideo: false);
    }
    return null;
  }

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  WebViewController? _controller;
  final GlobalKey _webViewKey = GlobalKey();
  final GlobalKey _videoStageKey = GlobalKey();
  final FocusNode _playerFocusNode = FocusNode(debugLabel: 'player-stage');
  final FocusNode _controlsBackFocusNode = FocusNode(debugLabel: 'player-controls-back');
  PlayerLogService? _playerLogs;
  late int _serverIndex;
  late int _episodeIndex;

  bool _drawerOpen = false;
  bool _pageDialogVisible = false;
  Timer? _pageDialogSafetyTimer;
  bool _canControlVideo = false;
  bool _isLoadingPage = true;
  bool _isExiting = false;
  bool _isFullscreen = false;
  bool _fullscreenControlsVisible = true;
  bool _initializedLayout = false;
  bool _isTv = false;
  int _autoSkipSessionClickCount = 0;
  final Map<String, int> _autoSkipEpisodeClickCounts = {};
  bool _isPhone = true;
  Orientation? _lastLoggedOrientation;
  Timer? _orientRestoreTimer;
  Timer? _fullscreenControlsTimer;

  Widget? _customFullscreenWidget;
  void Function()? _onCustomWidgetHidden;
  _ArtworkPayload? _cachedArtwork;

  int? _verticalSwipePointer;
  Offset? _verticalSwipeStart;
  bool _verticalSwipeHadMultiplePointers = false;

  int _progress = 0;
  String? _statusToast;
  Timer? _toastTimer;
  bool _historySaved = false;
  int _lastSessionRevision = -1;

  EpisodeServer get _currentServer => widget.film.episodes[_serverIndex];
  EpisodeItem get _currentEpisode => _currentServer.items[_episodeIndex];

  bool get _hasPrev => _episodeIndex > 0;
  bool get _hasNext => _episodeIndex + 1 < _currentServer.items.length;

  @override
  void initState() {
    super.initState();
    _serverIndex = widget.initialServerIndex.clamp(0, widget.film.episodes.length - 1);
    _episodeIndex = widget.initialEpisodeIndex.clamp(0, _currentServer.items.length - 1);
    _lastSessionRevision = widget.session?.loadRevision ?? -1;

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      // iOS limitation: allowsInlineMediaPlayback keeps inline video inside Flutter's layout,
      // but webview_flutter_wkwebview has no custom fullscreen callback; if the user taps the
      // embed's native fullscreen button on iOS, WKWebView opens Apple's native AVPlayer modal
      // which controls orientation independently of Flutter's _isFullscreen state.
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final controller = WebViewController.fromPlatformCreationParams(params);
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'PlayerBridge',
        onMessageReceived: (JavaScriptMessage message) {
          _handlePlayerBridgeMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted || _isExiting) return;
            setState(() => _progress = progress);
          },
          onPageStarted: (url) {
            debugPrint('[PlayerNav] Page started: ${_urlForLog(url)}');
            if (!mounted || _isExiting) return;
            _pageDialogSafetyTimer?.cancel();
            setState(() {
              _isLoadingPage = true;
              _pageDialogVisible = false;
              _canControlVideo = false;
            });
            _logPlayerState('page-load-start');
          },
          onPageFinished: (url) {
            debugPrint('[PlayerNav] Page finished: ${_urlForLog(url)}');
            if (!mounted || _isExiting) return;
            setState(() => _isLoadingPage = false);
            _logPlayerState('page-load-finished');
            if (url != 'about:blank') {
              // Inject resume-popup & video observers immediately without waiting on artwork HTTP requests.
              unawaited(_injectCoreHelpers());
              unawaited(_injectMediaSessionWithArtwork());
            }
          },
          onNavigationRequest: (request) => _handleNavigationRequest(request),
        ),
      );

    if (!kIsWeb && controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setMediaPlaybackRequiresUserGesture(false);
      // Sync Android WebView HTML5 fullscreen (onShowCustomView / onHideCustomView)
      // with Flutter's single _isFullscreen state instead of letting the embed change orientation alone.
      androidController.setCustomWidgetCallbacks(
        onShowCustomWidget: (Widget customWidget, void Function() onCustomWidgetHidden) {
          debugPrint('[PlayerFS] Android WebView onShowCustomWidget');
          if (!mounted || _isExiting) {
            onCustomWidgetHidden();
            return;
          }
          _customFullscreenWidget = customWidget;
          _onCustomWidgetHidden = onCustomWidgetHidden;
          if (_isTv) {
            setState(() {});
          } else {
            _setFullscreen(true, reason: 'WebView.onShowCustomWidget');
          }
        },
        onHideCustomWidget: () {
          debugPrint('[PlayerFS] Android WebView onHideCustomWidget');
          if (!mounted) return;
          _customFullscreenWidget = null;
          _onCustomWidgetHidden = null;
          if (_isTv) {
            setState(() {});
          } else {
            _setFullscreen(false, reason: 'WebView.onHideCustomWidget');
          }
        },
      );
    }

    _controller = controller;
    _loadCurrentEpisode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    final isTv = scope.isTvMode;
    if (!identical(_playerLogs, scope.playerLogs)) {
      _playerLogs?.touchTraceEnabled.removeListener(_onTouchTraceChanged);
      _playerLogs = scope.playerLogs;
      _playerLogs?.touchTraceEnabled.addListener(_onTouchTraceChanged);
    }
    _isPhone = MediaQuery.sizeOf(context).shortestSide < 600;
    if (!_initializedLayout) {
      _initializedLayout = true;
      _isTv = isTv;
      if (_isTv) {
        // Keep Android TV in fullscreen landscape mode.
        _isFullscreen = true;
        debugPrint('[PlayerFS] Initial TV mode: _isFullscreen=true');
        unawaited(_applySystemUiForState(fullscreen: true, reason: 'initTV'));
      } else {
        // On Mobile/Tablet, do NOT force orientation on entry; allow all orientations.
        _isFullscreen = false;
        debugPrint('[PlayerFS] Initial Mobile mode: _isFullscreen=false');
        unawaited(_applySystemUiForState(fullscreen: false, reason: 'initMobile'));
      }
    }

    if (!_historySaved) {
      _historySaved = true;
      _recordHistory();
    }
  }

  Future<void> _applySystemUiForState({required bool fullscreen, required String reason}) async {
    _orientRestoreTimer?.cancel();
    _orientRestoreTimer = null;
    final forcePortraitPulse = !fullscreen &&
        !_isExiting &&
        _isPhone &&
        reason != 'initMobile' &&
        reason != 'dispose' &&
        reason != 'exitPlayer' &&
        reason != 'gesture:swipe-down-close';

    try {
      if (fullscreen) {
        debugPrint('[PlayerOrient] ($reason) -> landscapeLeft/landscapeRight + immersiveSticky');
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else if (forcePortraitPulse) {
        // Momentarily prefer portraitUp when exiting fullscreen on phones so landscape locks
        // release even if system Auto-Rotate is disabled, then unlock all orientations again.
        debugPrint('[PlayerOrient] ($reason) -> portraitUp pulse then DeviceOrientation.values + edgeToEdge');
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
        _orientRestoreTimer = Timer(const Duration(milliseconds: 450), () {
          if (mounted && !_isFullscreen && !_isExiting) {
            unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
          }
        });
      } else {
        debugPrint('[PlayerOrient] ($reason) -> DeviceOrientation.values + edgeToEdge');
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    } catch (e) {
      debugPrint('[PlayerOrient] SystemChrome error ($reason): $e');
    }
  }

  Future<void> _setFullscreen(bool value, {required String reason}) async {
    if (_isTv) {
      debugPrint('[PlayerFS] Ignored _setFullscreen($value) on TV mode (reason=$reason)');
      return;
    }

    final changed = _isFullscreen != value;
    debugPrint('[PlayerFS] _isFullscreen: $_isFullscreen -> $value (reason=$reason, changed=$changed)');

    if (!value && _onCustomWidgetHidden != null) {
      final hideCallback = _onCustomWidgetHidden;
      _onCustomWidgetHidden = null;
      _customFullscreenWidget = null;
      try {
        debugPrint('[PlayerFS] Closing Android WebView custom fullscreen widget.');
        hideCallback?.call();
      } catch (e) {
        debugPrint('[PlayerFS] onCustomWidgetHidden error: $e');
      }
    }

    if (mounted) {
      setState(() {
        _isFullscreen = value;
        _fullscreenControlsVisible = true;
        if (!value) _drawerOpen = false;
      });
    } else {
      _isFullscreen = value;
    }

    if (changed || !value) {
      await _applySystemUiForState(fullscreen: value, reason: reason);
    }
    if (value) {
      _scheduleFullscreenControlsHide();
    } else {
      _fullscreenControlsTimer?.cancel();
      _fullscreenControlsTimer = null;
    }
  }

  NavigationDecision _handleNavigationRequest(NavigationRequest request) {
    final url = request.url;
    if (url == 'about:blank') {
      return _logNavigationDecision(request, NavigationDecision.navigate);
    }

    // Reverted to original whitelist behavior (allowing all sub-frame loads, only blocking
    // unexpected top-level redirects) based on the hypothesis that blocking ad sub-frames
    // triggered the embed's "Có dấu hiệu chặn quảng cáo" detector.
    if (!request.isMainFrame) {
      return _logNavigationDecision(request, NavigationDecision.navigate);
    }

    final uri = Uri.tryParse(url);
    if (uri == null) {
      return _logNavigationDecision(request, NavigationDecision.prevent);
    }

    final host = uri.host.toLowerCase();
    final currentHost = (Uri.tryParse(_currentEpisode.embed)?.host ?? '').toLowerCase();

    if ((currentHost.isNotEmpty && host == currentHost) ||
        host == 'streamc.xyz' ||
        host.endsWith('.streamc.xyz') ||
        host == 'nguonc.com' ||
        host.endsWith('.nguonc.com') ||
        host == 'cloudflare.com' ||
        host.endsWith('.cloudflare.com') ||
        host == 'challenges.cloudflare.com') {
      return _logNavigationDecision(request, NavigationDecision.navigate);
    }

    return _logNavigationDecision(request, NavigationDecision.prevent);
  }

  NavigationDecision _logNavigationDecision(
    NavigationRequest request,
    NavigationDecision decision,
  ) {
    final uri = Uri.tryParse(request.url);
    final rawPath = uri?.path ?? '';
    final path = rawPath.length > 60 ? '${rawPath.substring(0, 57)}...' : rawPath;
    final outcome = decision == NavigationDecision.navigate ? 'allow' : 'block';
    _logDiagnostic(
      'navigation: $outcome isMainFrame=${request.isMainFrame} '
      'host=${uri?.host ?? ''} path=$path',
    );
    return decision;
  }

  String _urlForLog(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return rawUrl.split('?').first;
    final path = uri.path.length > 60 ? '${uri.path.substring(0, 57)}...' : uri.path;
    return 'host=${uri.host} path=$path';
  }

  void _onTouchTraceChanged() {
    if (mounted) setState(() {});
  }

  void _onTraceTouch(PointerDownEvent event, String mode) {
    final stageSize = _videoStageKey.currentContext?.size;
    if (stageSize == null || stageSize.width <= 0 || stageSize.height <= 0) return;

    final rx = (event.localPosition.dx / stageSize.width).clamp(0.0, 1.0);
    final ry = (event.localPosition.dy / stageSize.height).clamp(0.0, 1.0);
    final inBottomZone = ry >= 0.75;
    final inCenterBox =
        rx >= 0.35 && rx <= 0.65 && ry >= 0.35 && ry <= 0.65;
    final region = inBottomZone ? 'bottom-25' : (inCenterBox ? 'center-box' : 'other');
    _logDiagnostic(
      'touch: rx=${rx.toStringAsFixed(3)} ry=${ry.toStringAsFixed(3)} '
      'region=$region mode=$mode',
    );

    final controller = _controller;
    if (controller == null) return;
    unawaited(
      controller
          .runJavaScript(
            'if (window.__ncTraceTouch) window.__ncTraceTouch($rx, $ry);',
          )
          .catchError((_) {}),
    );
  }

  void _logPlayerState(String reason) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isExiting) return;
      final renderObject = _webViewKey.currentContext?.findRenderObject();
      var rect = 'unavailable';
      if (renderObject is RenderBox && renderObject.hasSize) {
        final origin = renderObject.localToGlobal(Offset.zero);
        rect = Rect.fromLTWH(
          origin.dx,
          origin.dy,
          renderObject.size.width,
          renderObject.size.height,
        ).toString();
      }
      final mode = widget.session?.isMini == true
          ? 'mini'
          : (_isFullscreen ? 'fullscreen' : 'normal');
      final gestureIgnore = _drawerOpen ||
          _pageDialogVisible ||
          (_playerLogs?.touchTraceEnabled.value ?? false);
      _logDiagnostic(
        'player-state: $reason pageDialogVisible=$_pageDialogVisible '
        'gestureIgnore=$gestureIgnore '
        'playerMode=$mode episodeIndex=$_episodeIndex webViewRect=$rect',
      );
    });
  }

  @override
  void dispose() {
    debugPrint('[PlayerDispose] Cleaning up PlayerScreen (isExiting=$_isExiting, isFullscreen=$_isFullscreen)...');
    _toastTimer?.cancel();
    _fullscreenControlsTimer?.cancel();
    _orientRestoreTimer?.cancel();
    _pageDialogSafetyTimer?.cancel();
    final touchTrace = _playerLogs?.touchTraceEnabled;
    touchTrace?.removeListener(_onTouchTraceChanged);
    if (touchTrace?.value ?? false) touchTrace!.value = false;
    _playerLogs = null;
    if (_onCustomWidgetHidden != null) {
      try {
        _onCustomWidgetHidden?.call();
      } catch (_) {}
      _onCustomWidgetHidden = null;
      _customFullscreenWidget = null;
    }
    final controller = _controller;
    if (controller != null && !_isExiting) {
      unawaited(
        controller
            .runJavaScript(
              'try { if (window.__ncAdTimer) clearInterval(window.__ncAdTimer); if (window.__ncMediaTimer) clearInterval(window.__ncMediaTimer); if (window.__ncVideoTimer) clearInterval(window.__ncVideoTimer); if (window.__ncAdObserver) window.__ncAdObserver.disconnect(); document.querySelectorAll("video,audio").forEach(function(m){ m.pause(); m.muted = true; m.src = ""; }); } catch(e) {}',
            )
            .catchError((_) {}),
      );
      unawaited(controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}));
    }
    unawaited(_applySystemUiForState(fullscreen: false, reason: 'dispose'));
    _playerFocusNode.dispose();
    _controlsBackFocusNode.dispose();
    super.dispose();
  }

  Future<void> _exitPlayer({required String source}) async {
    if (_isExiting) {
      debugPrint('[PlayerExit] Exit already in progress (ignored source=$source).');
      return;
    }
    _isExiting = true;
    debugPrint('[PlayerExit] Triggered from $source.');
    _toastTimer?.cancel();
    _fullscreenControlsTimer?.cancel();
    _orientRestoreTimer?.cancel();
    _pageDialogSafetyTimer?.cancel();

    if (_onCustomWidgetHidden != null) {
      try {
        _onCustomWidgetHidden?.call();
      } catch (_) {}
      _onCustomWidgetHidden = null;
      _customFullscreenWidget = null;
    }

    final controller = _controller;
    if (controller != null) {
      try {
        await controller
            .runJavaScript(
              'try { if (window.__ncAdTimer) clearInterval(window.__ncAdTimer); if (window.__ncMediaTimer) clearInterval(window.__ncMediaTimer); if (window.__ncVideoTimer) clearInterval(window.__ncVideoTimer); if (window.__ncAdObserver) window.__ncAdObserver.disconnect(); document.querySelectorAll("video,audio").forEach(function(m){ m.pause(); m.muted = true; m.src = ""; }); } catch(e) {}',
            )
            .timeout(const Duration(milliseconds: 350));
        debugPrint('[PlayerExit] Stopped media via JS.');
      } catch (e) {
        debugPrint('[PlayerExit] JS stop skipped/failed: $e');
      }

      try {
        // Do not await full navigation lifecycle so Back exits immediately; never navigate WebView history.
        unawaited(controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}));
        debugPrint('[PlayerExit] Requested WebView load about:blank.');
      } catch (e) {
        debugPrint('[PlayerExit] about:blank error: $e');
      }
    }

    unawaited(_applySystemUiForState(fullscreen: false, reason: 'exitPlayer'));

    if (widget.session != null) {
      debugPrint('[PlayerExit] Closing PlayerSessionController.');
      widget.session!.close();
    } else if (mounted) {
      debugPrint('[PlayerExit] Calling Navigator.of(context).pop().');
      Navigator.of(context).pop();
    } else {
      debugPrint('[PlayerExit] Widget unmounted before pop.');
    }
  }

  @override
  void didUpdateWidget(covariant PlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final session = widget.session;
    if (session != null && session.loadRevision != _lastSessionRevision) {
      _lastSessionRevision = session.loadRevision;
      _pageDialogSafetyTimer?.cancel();
      _serverIndex = session.serverIndex.clamp(0, widget.film.episodes.length - 1);
      _episodeIndex = session.episodeIndex.clamp(0, _currentServer.items.length - 1);
      _drawerOpen = false;
      _pageDialogVisible = false;
      _canControlVideo = false;
      _isLoadingPage = true;
      _progress = 0;
      if (widget.film.summary.slug != oldWidget.film.summary.slug) {
        _cachedArtwork = null;
      }
      _recordHistory();
      _loadCurrentEpisode();
    }
  }

  bool _handleExternalBack() {
    if (_isExiting) return true;
    final session = widget.session;
    if (session != null && !session.isExpanded) return false;
    _handleBackAction(source: 'SystemBack');
    return true;
  }

  void _minimizeToMini({required String source}) {
    final session = widget.session;
    if (session == null || _isTv || _isExiting) {
      _exitPlayer(source: source);
      return;
    }
    if (session.isMini) return;
    debugPrint('[PlayerMini] Minimizing to mini-player (source=$source).');
    _toastTimer?.cancel();
    _fullscreenControlsTimer?.cancel();
    _pageDialogSafetyTimer?.cancel();
    if (_onCustomWidgetHidden != null) {
      try {
        _onCustomWidgetHidden?.call();
      } catch (_) {}
      _onCustomWidgetHidden = null;
      _customFullscreenWidget = null;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final wasFullscreen = _isFullscreen;
    setState(() {
      _isFullscreen = false;
      _drawerOpen = false;
      _pageDialogVisible = false;
    });
    if (wasFullscreen) {
      unawaited(_applySystemUiForState(fullscreen: false, reason: 'minimize'));
    }
    session.minimize();
    _logDiagnostic('player-mode: mini ($source)');
  }

  void _expandFromMini() {
    final session = widget.session;
    if (session == null || !session.isMini) return;
    debugPrint('[PlayerMini] Expanding from mini-player.');
    session.expand();
    _logDiagnostic('player-mode: expanded');
  }

  void _handleBackAction({required String source}) {
    debugPrint('[PlayerBack] source=$source, drawer=$_drawerOpen, isTv=$_isTv, isFullscreen=$_isFullscreen, exiting=$_isExiting');
    if (_isExiting) return;
    if (_drawerOpen) {
      debugPrint('[PlayerBack] Closing episode drawer first.');
      setState(() => _drawerOpen = false);
      _scheduleFullscreenControlsHide();
      return;
    }
    if (!_isTv && _isFullscreen) {
      debugPrint('[PlayerBack] Exiting fullscreen before minimizing.');
      _setFullscreen(false, reason: source);
      return;
    }
    if (widget.session != null && !_isTv) {
      _minimizeToMini(source: source);
      return;
    }
    _exitPlayer(source: source);
  }

  void _recordHistory() {
    final s = widget.film.summary;
    AppScope.of(context).storage.saveWatchHistory(
          WatchHistoryEntry(
            slug: s.slug,
            name: s.name,
            originalName: s.originalName,
            thumbUrl: s.preferredThumb,
            posterUrl: s.preferredPoster,
            episodeName: _currentEpisode.name,
            episodeSlug: _currentEpisode.slug,
            serverName: _currentServer.serverName,
            embedUrl: _currentEpisode.embed,
            watchedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }

  void _loadCurrentEpisode() {
    final controller = _controller;
    if (controller == null) return;
    final uri = Uri.parse(_currentEpisode.embed);
    controller.loadRequest(
      uri,
      headers: const {
        'Referer': 'https://phim.nguonc.com/',
      },
    );
    _logPlayerState('episode-load');
  }

  void _logDiagnostic(String entry) {
    debugPrint('[PlayerDiag] $entry');
    if (mounted) {
      AppScope.maybeOf(context)?.playerLogs?.add(entry);
    }
  }

  void _setPageDialogVisible(bool visible, {required String logEvent}) {
    _pageDialogSafetyTimer?.cancel();
    _pageDialogSafetyTimer = null;
    if (mounted && !_isExiting) {
      if (_pageDialogVisible != visible) {
        setState(() => _pageDialogVisible = visible);
      }
      _logDiagnostic(logEvent);
      if (visible) {
        _pageDialogSafetyTimer = Timer(const Duration(seconds: 60), () {
          if (mounted && !_isExiting && _pageDialogVisible) {
            setState(() => _pageDialogVisible = false);
            _logDiagnostic('resume-popup: safety-timeout-60s');
          }
        });
      }
    }
  }

  void _handlePlayerBridgeMessage(String msg) {
    debugPrint('[PlayerJS] $msg');
    if (!mounted || _isExiting) return;
    if (msg.startsWith('auto-skip:clicked|')) {
      final parts = msg.split('|');
      if (parts.length == 4 &&
          parts[1].startsWith('${widget.film.summary.slug}:')) {
        final sessionCount = int.tryParse(parts[2]);
        final episodeCount = int.tryParse(parts[3]);
        if (sessionCount != null && sessionCount > _autoSkipSessionClickCount) {
          _autoSkipSessionClickCount = sessionCount;
        }
        if (episodeCount != null &&
            episodeCount > (_autoSkipEpisodeClickCounts[parts[1]] ?? 0)) {
          _autoSkipEpisodeClickCounts[parts[1]] = episodeCount;
        }
      }
      return;
    }
    if (msg == 'auto-skip:disable-session') {
      AppScope.maybeOf(context)?.storage.suppressAutoSkipAdsForSession();
      _logDiagnostic('auto-skip: disabled for this app session');
      return;
    }
    final next = PlayerScreen.reduceBridgeMessage(
      msg: msg,
      pageDialogVisible: _pageDialogVisible,
      canControlVideo: _canControlVideo,
    );
    if (next != null) {
      if (next.pageDialogVisible != _pageDialogVisible) {
        _setPageDialogVisible(next.pageDialogVisible, logEvent: msg);
      } else {
        if (next.canControlVideo != _canControlVideo) {
          setState(() => _canControlVideo = next.canControlVideo);
        }
        _logDiagnostic(msg);
      }
      return;
    }
    AppScope.maybeOf(context)?.playerLogs?.add('[PlayerJS] $msg');
    if (msg == 'media-action:previoustrack' && _hasPrev) {
      _switchEpisode(_serverIndex, _episodeIndex - 1);
    } else if (msg == 'media-action:nexttrack' && _hasNext) {
      _switchEpisode(_serverIndex, _episodeIndex + 1);
    }
  }

  void _switchEpisode(int serverIndex, int episodeIndex) {
    _pageDialogSafetyTimer?.cancel();
    final session = widget.session;
    if (session != null) {
      session.updateEpisode(serverIndex, episodeIndex);
      _lastSessionRevision = session.loadRevision;
    }
    setState(() {
      _serverIndex = serverIndex;
      _episodeIndex = episodeIndex;
      _drawerOpen = false;
      _pageDialogVisible = false;
      _canControlVideo = false;
      _isLoadingPage = true;
      _progress = 0;
    });
    _recordHistory();
    _loadCurrentEpisode();
  }

  String _resolveAbsoluteHttpsPoster() {
    final s = widget.film.summary;
    for (final candidate in [s.posterUrl, s.posterUrlWebp, s.thumbUrl, s.thumbUrlWebp]) {
      final trimmed = candidate.trim();
      if (trimmed.startsWith('https://')) return trimmed;
      if (trimmed.startsWith('http://')) {
        return 'https://${trimmed.substring(7)}';
      }
    }
    return '';
  }

  Future<_ArtworkPayload> _getArtworkPayload() async {
    if (_cachedArtwork != null) return _cachedArtwork!;

    final s = widget.film.summary;
    final nonWebpCandidates = <String>[];
    for (final raw in [s.posterUrl, s.thumbUrl]) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final httpsUrl = trimmed.startsWith('http://')
          ? 'https://${trimmed.substring(7)}'
          : trimmed;
      if (!httpsUrl.startsWith('https://')) continue;
      final pathLower = Uri.tryParse(httpsUrl)?.path.toLowerCase() ?? '';
      if (pathLower.endsWith('.webp')) continue;
      nonWebpCandidates.add(httpsUrl);
    }

    for (final url in nonWebpCandidates) {
      try {
        final response = await http
            .get(
              Uri.parse(url),
              headers: const {
                'Referer': 'https://phim.nguonc.com/',
                'User-Agent': 'Mozilla/5.0',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200 &&
            response.bodyBytes.isNotEmpty &&
            response.bodyBytes.length <= 1572864) {
          final rawType = (response.headers['content-type'] ?? '')
              .split(';')
              .first
              .trim()
              .toLowerCase();
          if (rawType == 'image/jpeg' || rawType == 'image/png') {
            final payload = _ArtworkPayload(
              src: 'data:$rawType;base64,${base64Encode(response.bodyBytes)}',
              mode: 'data',
              bytes: response.bodyBytes.length,
              mimeType: rawType,
            );
            _cachedArtwork = payload;
            return payload;
          }
        }
      } catch (e) {
        debugPrint('[PlayerArtwork] Download failed ($url): $e');
      }
    }

    final fallbackUrl = nonWebpCandidates.isNotEmpty
        ? nonWebpCandidates.first
        : _resolveAbsoluteHttpsPoster();
    final lowerPath = Uri.tryParse(fallbackUrl)?.path.toLowerCase() ?? '';
    final fallbackType = lowerPath.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final fallbackPayload = _ArtworkPayload(
      src: fallbackUrl,
      mode: 'url',
      bytes: 0,
      mimeType: fallbackType,
    );
    _cachedArtwork = fallbackPayload;
    return fallbackPayload;
  }

  Future<void> _injectCoreHelpers() async {
    // Android note: Real-device diagnostics on Samsung confirmed `mediasession-supported: false`
    // because Android WebView does not expose navigator.mediaSession. Showing film title and
    // lock-screen artwork on Android will require a native MediaSession integration in a future step.
    final controller = _controller;
    if (controller == null || !mounted || _isExiting) return;

    final metaJson = jsonEncode({
      'title': widget.film.summary.name,
      'episode': _currentEpisode.name,
      'server': _currentServer.serverName,
      'loadKey': '${widget.film.summary.slug}:$_serverIndex:$_episodeIndex',
      'episodeKey': '${widget.film.summary.slug}:$_episodeIndex',
      'autoSkipEnabled': AppScope.maybeOf(context)?.storage.autoSkipAdsEnabled ?? false,
      'autoSkipSessionClicks': _autoSkipSessionClickCount,
      'autoSkipEpisodeClicks':
          _autoSkipEpisodeClickCounts['${widget.film.summary.slug}:$_episodeIndex'] ?? 0,
      'artworkSrc': _cachedArtwork?.src ?? '',
      'artworkType': _cachedArtwork?.mimeType ?? 'image/jpeg',
    });

    final js = '''
      (function() {
        var meta = $metaJson;
        if (window.__ncCoreLoadKey === meta.loadKey) return;
        window.__ncCoreLoadKey = meta.loadKey;
        window.__ncMeta = meta;
        function log(msg) {
          try {
            if (window.PlayerBridge && window.PlayerBridge.postMessage) {
              window.PlayerBridge.postMessage(String(msg));
            }
          } catch (_) {}
        }

        try {
          if (!window.__ncWindowOpenWrapped && typeof window.open === 'function') {
            var originalWindowOpen = window.open;
            var wrappedWindowOpen = function() {
              var target = '';
              try {
                var targetUrl = new URL(String(arguments[0] || ''), location.href);
                var targetPath = targetUrl.pathname || '';
                if (targetPath.length > 60) targetPath = targetPath.substring(0, 57) + '...';
                target = targetUrl.host + targetPath;
              } catch (_) {}
              log('window.open: ' + target);
              return originalWindowOpen.apply(this, arguments);
            };
            window.__ncWindowOpenWrapped = true;
            window.open = wrappedWindowOpen;
          }
        } catch (_) {}

        window.__ncTraceTouch = function(rx, ry) {
          try {
            var x = Math.max(0, Math.min(1, Number(rx) || 0)) * window.innerWidth;
            var y = Math.max(0, Math.min(1, Number(ry) || 0)) * window.innerHeight;
            var el = document.elementFromPoint(x, y);
            while (el && el.shadowRoot && el.shadowRoot.elementFromPoint) {
              var inner = el.shadowRoot.elementFromPoint(x, y);
              if (!inner || inner === el) break;
              el = inner;
            }
            function shortValue(value, maxLength) {
              return String(value || '').replace(/\\s+/g, ' ').trim().slice(0, maxLength);
            }
            var tag = el && el.tagName ? el.tagName : 'none';
            var id = el && el.id ? el.id : '';
            var className = '';
            if (el) {
              className = typeof el.className === 'string'
                ? el.className
                : (el.getAttribute ? el.getAttribute('class') : '');
            }
            var text = el ? (el.innerText || el.textContent || '') : '';
            log(
              'touch-target: tag=' + shortValue(tag, 40) +
              ' id=' + shortValue(id, 40) +
              ' class=' + shortValue(className, 40) +
              ' text=' + shortValue(text, 20)
            );
          } catch (_) {
            log('touch-target: unavailable');
          }
        };

        try {
          if (window.__ncAdTimer) clearInterval(window.__ncAdTimer);
          if (window.__ncMediaTimer) clearInterval(window.__ncMediaTimer);
          if (window.__ncVideoTimer) clearInterval(window.__ncVideoTimer);
          if (window.__ncAdObserver) window.__ncAdObserver.disconnect();
        } catch (_) {}

        var rawEp = (meta.episode || '').trim();
        var epLabel = rawEp ? (/^tập\\b/i.test(rawEp) ? rawEp : ('Tập ' + rawEp)) : '';
        var fullTitle = epLabel ? (meta.title + ' - ' + epLabel) : meta.title;
        var artistText = [epLabel, meta.server].filter(Boolean).join(' · ');

        var reportedContext = false;
        var reportedCrossOriginPopup = false;
        var reportedMediaSupport = false;
        var metadataSetCount = 0;
        var handlersRegistered = false;
        var lastDomSig = '';
        var lastProbeStatus = '';
        var probedVideos = [];
        var startedAt = Date.now();
        var maxSkipMs = 90000;
        var maxMediaMs = 60000;
        var autoSkipStartedAt = window.performance && typeof window.performance.timeOrigin === 'number'
          ? window.performance.timeOrigin
          : Date.now();
        var autoSkipStableMs = 2000;
        var autoSkipPageGraceMs = 10000;
        var autoSkipMaxPerEpisode = 2;
        var autoSkipMaxPerSession = 4;
        if (meta.autoSkipEnabled) window.__ncAutoSkipSessionStopped = false;
        window.__ncAutoSkipSessionClicks = Math.max(
          Number(window.__ncAutoSkipSessionClicks) || 0,
          Number(meta.autoSkipSessionClicks) || 0
        );
        window.__ncAutoSkipEpisodeClicks = window.__ncAutoSkipEpisodeClicks || Object.create(null);
        var autoSkipEpisodeKey = String(meta.episodeKey || meta.loadKey);
        window.__ncAutoSkipEpisodeClicks[autoSkipEpisodeKey] = Math.max(
          Number(window.__ncAutoSkipEpisodeClicks[autoSkipEpisodeKey]) || 0,
          Number(meta.autoSkipEpisodeClicks) || 0
        );
        var autoSkipEpisodeClicks = window.__ncAutoSkipEpisodeClicks[autoSkipEpisodeKey];
        var autoSkipDone = !meta.autoSkipEnabled || !!window.__ncAutoSkipSessionStopped;
        var autoSkipCountdownLogged = false;
        var autoSkipCandidate = null;
        var autoSkipCandidateSince = 0;
        window.__ncAutoSkipClickedButtons = window.__ncAutoSkipClickedButtons ||
          (typeof WeakSet === 'function' ? new WeakSet() : []);
        var clickedSkipButtons = window.__ncAutoSkipClickedButtons;

        function wasSkipButtonClicked(button) {
          return clickedSkipButtons instanceof Array
            ? clickedSkipButtons.indexOf(button) !== -1
            : clickedSkipButtons.has(button);
        }

        function markSkipButtonClicked(button) {
          if (clickedSkipButtons instanceof Array) clickedSkipButtons.push(button);
          else clickedSkipButtons.add(button);
        }

        function autoSkipElapsedMs() {
          return Math.max(0, Math.round(Date.now() - autoSkipStartedAt));
        }

        function logAutoSkip(status) {
          log('auto-skip: ' + status + ' elapsed=' + autoSkipElapsedMs() + 'ms');
        }

        function normalizeText(str) {
          try {
            return String(str || '')
              .toLowerCase()
              .normalize('NFD')
              .replace(/[\\u0300-\\u036f]/g, '')
              .replace(/đ/g, 'd')
              .replace(/\\s+/g, ' ')
              .trim();
          } catch (_) {
            return String(str || '').toLowerCase().trim();
          }
        }

        function collectDomInfo() {
          var docVideos = 0;
          var shadowVideos = 0;
          var shadowRoots = 0;
          var iframesCount = 0;
          var blockedCount = 0;
          var canvasCount = 0;
          var primaryVideo = null;
          var hintSet = {};
          var hintRe = /\\b(jw[a-z0-9_-]*|plyr[a-z0-9_-]*|art[-_a-z0-9]*|video-js|vjs[-_a-z0-9]*|dplayer[a-z0-9_-]*|hls[a-z0-9_-]*|shaka[a-z0-9_-]*|dash[a-z0-9_-]*|xgplayer[a-z0-9_-]*|clappr[a-z0-9_-]*|flowplayer[a-z0-9_-]*)\\b/i;

          function scanHint(text) {
            if (!text) return;
            var m = String(text).match(hintRe);
            if (m && m[1]) {
              hintSet[m[1].toLowerCase().slice(0, 24)] = true;
            }
          }

          function walkRoot(root, inShadow) {
            if (!root || !root.querySelectorAll) return;
            try {
              var vids = root.querySelectorAll('video');
              if (inShadow) shadowVideos += vids.length;
              else docVideos += vids.length;
              if (!primaryVideo && vids.length > 0) primaryVideo = vids[0];

              canvasCount += root.querySelectorAll('canvas').length;

              var allEls = root.querySelectorAll('*');
              for (var i = 0; i < allEls.length; i++) {
                var el = allEls[i];
                if (el.tagName) scanHint(el.tagName);
                if (el.id) scanHint(el.id);
                if (typeof el.className === 'string' && el.className) scanHint(el.className);
                if (el.shadowRoot) {
                  shadowRoots += 1;
                  walkRoot(el.shadowRoot, true);
                }
              }

              var frames = root.querySelectorAll('iframe');
              iframesCount += frames.length;
              for (var f = 0; f < frames.length; f++) {
                try {
                  var cd = frames[f].contentDocument;
                  if (cd) {
                    walkRoot(cd, inShadow);
                  } else {
                    blockedCount += 1;
                  }
                } catch (_) {
                  blockedCount += 1;
                }
              }
            } catch (_) {}
          }

          walkRoot(document, false);
          var hintsList = Object.keys(hintSet).slice(0, 6);
          return {
            primaryVideo: primaryVideo,
            docVideos: docVideos,
            shadowVideos: shadowVideos,
            shadowRoots: shadowRoots,
            iframesCount: iframesCount,
            blockedCount: blockedCount,
            hasCanvas: canvasCount > 0,
            canvasCount: canvasCount,
            hints: hintsList.length > 0 ? hintsList.join(',') : 'none',
            title: String(document.title || '').replace(/\\s+/g, ' ').trim().slice(0, 60)
          };
        }

        function findPrimaryVideo(doc) {
          if (doc === document) return collectDomInfo().primaryVideo;
          var v = doc.querySelector('video');
          if (v) return v;
          var all = doc.querySelectorAll('*');
          for (var i = 0; i < all.length; i++) {
            if (all[i].shadowRoot) {
              var sv = findPrimaryVideo(all[i].shadowRoot);
              if (sv) return sv;
            }
          }
          var iframes = doc.querySelectorAll('iframe');
          for (var f = 0; f < iframes.length; f++) {
            try {
              var cd = iframes[f].contentDocument;
              if (cd) {
                var inner = findPrimaryVideo(cd);
                if (inner) return inner;
              }
            } catch (_) {}
          }
          return null;
        }
        window.__ncFindVideo = function() {
          return findPrimaryVideo(document);
        };

        function emitControlProbe(status) {
          if (status !== lastProbeStatus) {
            lastProbeStatus = status;
            log('control-probe: ' + status);
          }
        }

        function runControlProbe(video) {
          if (!video) {
            emitControlProbe('no-video');
            return;
          }
          if (probedVideos.indexOf(video) !== -1 && lastProbeStatus === 'ok') {
            return;
          }
          if (probedVideos.indexOf(video) !== -1 && lastProbeStatus && video.paused) {
            return;
          }
          if (probedVideos.indexOf(video) === -1) {
            probedVideos.push(video);
          }
          try {
            var wasPaused = !!video.paused;
            if (wasPaused) {
              var pr = video.play();
              if (pr && pr.then) {
                pr.then(function() {
                  try { if (wasPaused) video.pause(); } catch (_) {}
                  emitControlProbe('ok');
                }).catch(function() {
                  emitControlProbe('error');
                });
              } else {
                video.pause();
                emitControlProbe('ok');
              }
            } else {
              video.pause();
              var pr2 = video.play();
              if (pr2 && pr2.then) {
                pr2.then(function() {
                  emitControlProbe('ok');
                }).catch(function() {
                  emitControlProbe('error');
                });
              } else {
                emitControlProbe('ok');
              }
            }
          } catch (_) {
            emitControlProbe('error');
          }
        }

        function inspectVideoAndIframes(forceLog) {
          try {
            var info = collectDomInfo();
            var hasVideo = !!info.primaryVideo;
            var sig = [
              hasVideo,
              info.docVideos,
              info.shadowVideos,
              info.shadowRoots,
              info.iframesCount,
              info.blockedCount,
              info.hasCanvas,
              info.hints,
              info.title
            ].join('|');
            if (forceLog || sig !== lastDomSig) {
              lastDomSig = sig;
              log(
                'video-found: ' + hasVideo +
                ' (docVideos=' + info.docVideos +
                ', shadowVideos=' + info.shadowVideos +
                ', shadowRoots=' + info.shadowRoots +
                ', iframes=' + info.iframesCount +
                ', crossOriginBlocked=' + info.blockedCount +
                ', canvas=' + info.hasCanvas +
                ', hints=' + info.hints +
                ', title=' + info.title + ')'
              );
            }
            if (!reportedContext) {
              reportedContext = true;
              if (info.iframesCount > 0) {
                log('iframe-detected: true (count=' + info.iframesCount + ', crossOriginBlocked=' + info.blockedCount + '; outer JS cannot control cross-origin iframe video/mediaSession)');
              } else {
                log('iframe-detected: false');
              }
            }
            if (info.blockedCount > 0 && !reportedCrossOriginPopup) {
              reportedCrossOriginPopup = true;
              log('resume-popup: cross-origin-unknown');
            }
            runControlProbe(info.primaryVideo);
          } catch (_) {}
        }

        function applyMediaMetadata() {
          try {
            var activeMeta = window.__ncMeta || meta;
            if (document.title !== fullTitle) {
              document.title = fullTitle;
            }
            var supported = ('mediaSession' in navigator) && !!navigator.mediaSession;
            if (!reportedMediaSupport) {
              reportedMediaSupport = true;
              log('mediasession-supported: ' + supported);
            }
            if (!supported) return;

            var currentMeta = navigator.mediaSession.metadata;
            var needsUpdate = !currentMeta || currentMeta.title !== activeMeta.title || !!window.__ncForceArtworkRefresh;
            window.__ncForceArtworkRefresh = false;

            if (needsUpdate && typeof MediaMetadata !== 'undefined') {
              var artworkList = [];
              if (activeMeta.artworkSrc) {
                var sizes = [96, 128, 192, 256, 384, 512];
                for (var s = 0; s < sizes.length; s++) {
                  artworkList.push({
                    src: activeMeta.artworkSrc,
                    sizes: sizes[s] + 'x' + sizes[s],
                    type: activeMeta.artworkType
                  });
                }
              }
              navigator.mediaSession.metadata = new MediaMetadata({
                title: activeMeta.title,
                artist: artistText || epLabel || 'm.Movie',
                album: 'm.Movie',
                artwork: artworkList
              });
              metadataSetCount += 1;
              log('metadata-set: ' + fullTitle);
              log('metadata-set-count: ' + metadataSetCount);
            }

            if (!handlersRegistered) {
              handlersRegistered = true;
              var setHandler = function(action, fn) {
                try { navigator.mediaSession.setActionHandler(action, fn); } catch (_) {}
              };
              setHandler('play', function() {
                var v = findPrimaryVideo(document);
                if (v) {
                  var p = v.play();
                  if (p && p.catch) p.catch(function() {});
                }
                try { navigator.mediaSession.playbackState = 'playing'; } catch (_) {}
              });
              setHandler('pause', function() {
                var v = findPrimaryVideo(document);
                if (v) v.pause();
                try { navigator.mediaSession.playbackState = 'paused'; } catch (_) {}
              });
              setHandler('seekbackward', function(details) {
                var v = findPrimaryVideo(document);
                var offset = (details && details.seekOffset) ? details.seekOffset : 10;
                if (v) v.currentTime = Math.max(0, (v.currentTime || 0) - offset);
              });
              setHandler('seekforward', function(details) {
                var v = findPrimaryVideo(document);
                var offset = (details && details.seekOffset) ? details.seekOffset : 10;
                if (v) {
                  var maxT = isFinite(v.duration) ? v.duration : 1e9;
                  v.currentTime = Math.min(maxT, (v.currentTime || 0) + offset);
                }
              });
              setHandler('previoustrack', function() {
                log('media-action:previoustrack');
              });
              setHandler('nexttrack', function() {
                log('media-action:nexttrack');
              });
            }
          } catch (e) {
            log('mediasession-error: ' + e);
          }
        }
        window.__ncApplyMediaMetadata = applyMediaMetadata;

        function attachVideoListeners(doc) {
          try {
            var videos = doc.querySelectorAll('video');
            for (var i = 0; i < videos.length; i++) {
              var v = videos[i];
              if (!v.__ncMediaListenersAttached) {
                v.__ncMediaListenersAttached = true;
                v.addEventListener('play', function() { applyMediaMetadata(); });
                v.addEventListener('loadedmetadata', function() { applyMediaMetadata(); });
              }
            }
            var iframes = doc.querySelectorAll('iframe');
            for (var f = 0; f < iframes.length; f++) {
              try {
                if (iframes[f].contentDocument) attachVideoListeners(iframes[f].contentDocument);
              } catch (_) {}
            }
          } catch (_) {}
        }

        function isVisible(el) {
          if (!el || !el.getBoundingClientRect) return false;
          var r = el.getBoundingClientRect();
          if (r.width <= 0 || r.height <= 0) return false;
          var cs = window.getComputedStyle ? window.getComputedStyle(el) : null;
          return !cs || (cs.display !== 'none' && cs.visibility !== 'hidden' && cs.opacity !== '0');
        }

        function runAutoSkipScan() {
          if (!meta.autoSkipEnabled || autoSkipDone) return;
          var elapsed = autoSkipElapsedMs();
          if (elapsed > 60000) {
            autoSkipDone = true;
            logAutoSkip('not-found');
            return;
          }

          var warningFound = false;
          var playbackErrorFound = false;
          var crossOriginFrameFound = false;
          var countdownFound = false;
          var skipButton = null;
          var visitedRoots = [];
          var playbackErrorText = /(?:\\b(?:video unavailable|playback error|player error|error playing (?:this )?video|failed to load (?:the )?(?:video|media)|could not load (?:the )?(?:video|media)|access denied|403 forbidden)\\b|(?:this )?video (?:cannot|can't) be (?:played|loaded)|video (?:nay )?khong the phat|noi dung (?:nay )?(?:khong kha dung|khong ton tai|khong the phat)|khong the tai (?:video|media)|khong tim thay (?:video|noi dung)|loi phat video|phat video that bai|video khong ton tai|truy cap bi tu choi)/i;

          if (window.__ncAutoSkipSessionStopped) {
            autoSkipDone = true;
            return;
          }
          if (window.__ncAutoSkipSessionClicks >= autoSkipMaxPerSession) {
            autoSkipDone = true;
            logAutoSkip('session-limit');
            return;
          }
          if (autoSkipEpisodeClicks >= autoSkipMaxPerEpisode) {
            autoSkipDone = true;
            logAutoSkip('episode-limit');
            return;
          }
          var skipText = /^(bỏ qua|skip)( quảng cáo| ad)?\$/i;
          var countdownText = /^(bỏ qua|skip)( quảng cáo| ad)?\\b.*\\d+/i;
          var pageWarningText = /chặn quảng cáo|adblock/i;

          function isClickable(el) {
            var tag = String(el.tagName || '').toLowerCase();
            var role = String(el.getAttribute('role') || '').toLowerCase();
            var hasClickHandler = typeof el.onclick === 'function' ||
              (el.hasAttribute && el.hasAttribute('onclick'));
            var href = el.getAttribute ? el.getAttribute('href') : '';
            var win = el.ownerDocument && el.ownerDocument.defaultView;
            var style = win && win.getComputedStyle ? win.getComputedStyle(el) : null;
            return tag === 'button' ||
              (tag === 'a' && !!href) ||
              role === 'button' ||
              hasClickHandler ||
              !!(style && style.cursor === 'pointer');
          }

          function isSkipVisible(el) {
            if (!el || el.disabled === true || el.hidden ||
                el.getAttribute('disabled') !== null ||
                String(el.getAttribute('aria-disabled') || '').toLowerCase() === 'true') {
              return false;
            }
            if (!el.getBoundingClientRect || !el.getClientRects || el.getClientRects().length === 0) {
              return false;
            }
            var rect = el.getBoundingClientRect();
            if (rect.width <= 0 || rect.height <= 0) return false;
            var win = el.ownerDocument && el.ownerDocument.defaultView;
            var style = win && win.getComputedStyle ? win.getComputedStyle(el) : null;
            return !style ||
              (style.display !== 'none' && style.visibility !== 'hidden' && style.opacity !== '0');
          }

          function walk(root) {
            if (!root || !root.querySelectorAll || visitedRoots.indexOf(root) !== -1) return;
            visitedRoots.push(root);
            try {
              var rootText = root.body
                ? (root.body.innerText || root.body.textContent || '')
                : (root.textContent || '');
              if (pageWarningText.test(rootText)) warningFound = true;

              var elements = root.querySelectorAll('*');
              for (var i = 0; i < elements.length; i++) {
                var el = elements[i];
                var label = String(el.innerText || el.textContent || '')
                  .replace(/\\s+/g, ' ')
                  .trim();
                if (pageWarningText.test(label)) warningFound = true;
                if (label.length <= 180 &&
                    playbackErrorText.test(normalizeText(label)) &&
                    isVisible(el)) {
                  playbackErrorFound = true;
                }
                if (/^(bỏ qua|skip)\\b/i.test(label) && countdownText.test(label)) {
                  countdownFound = true;
                }

                // Text matching follows the embed UI and may fail if the source page changes.
                if (!skipButton && !wasSkipButtonClicked(el) &&
                    skipText.test(label) && isClickable(el) && isSkipVisible(el)) {
                  skipButton = el;
                }

                if (el.shadowRoot) walk(el.shadowRoot);
                if (String(el.tagName || '').toLowerCase() === 'iframe' && isVisible(el)) {
                  try {
                    var ownerLocation = el.ownerDocument.location;
                    var frameSrc = el.getAttribute('src') || '';
                    var frameUrl = new URL(frameSrc || 'about:blank', ownerLocation.href);
                    if (frameSrc && frameSrc !== 'about:blank' &&
                        frameUrl.origin !== ownerLocation.origin) {
                      crossOriginFrameFound = true;
                    } else if (el.contentDocument) {
                      walk(el.contentDocument);
                    }
                  } catch (_) {
                    crossOriginFrameFound = true;
                  }
                }
              }
            } catch (_) {}
          }

          walk(document);
          if (warningFound) {
            autoSkipDone = true;
            window.__ncAutoSkipSessionStopped = true;
            logAutoSkip('page-warning');
            log('auto-skip:disable-session');
            return;
          }
          if (playbackErrorFound) {
            autoSkipDone = true;
            window.__ncAutoSkipSessionStopped = true;
            logAutoSkip('player-error');
            log('auto-skip:disable-session');
            return;
          }
          if (skipButton) {
            if (skipButton !== autoSkipCandidate) {
              autoSkipCandidate = skipButton;
              autoSkipCandidateSince = Date.now();
            }
            if (elapsed < autoSkipPageGraceMs ||
                Date.now() - autoSkipCandidateSince < autoSkipStableMs) {
              return;
            }
            markSkipButtonClicked(skipButton);
            autoSkipEpisodeClicks += 1;
            window.__ncAutoSkipEpisodeClicks[autoSkipEpisodeKey] = autoSkipEpisodeClicks;
            window.__ncAutoSkipSessionClicks += 1;
            autoSkipCandidate = null;
            autoSkipCandidateSince = 0;
            log('auto-skip:clicked|' + autoSkipEpisodeKey + '|' +
              window.__ncAutoSkipSessionClicks + '|' + autoSkipEpisodeClicks);
            skipButton.click();
            logAutoSkip('clicked ' + autoSkipEpisodeClicks + '/' + autoSkipMaxPerEpisode +
              ' episode, ' + window.__ncAutoSkipSessionClicks + '/' + autoSkipMaxPerSession + ' session');
            return;
          }
          autoSkipCandidate = null;
          autoSkipCandidateSince = 0;
          if (crossOriginFrameFound) {
            autoSkipDone = true;
            logAutoSkip('cross-origin-unknown');
            return;
          }
          if (countdownFound && !autoSkipCountdownLogged) {
            autoSkipCountdownLogged = true;
            logAutoSkip('countdown');
          }
        }

        // Hypothesis: text-based resume popup detection relies on the embed player's current
        // Vietnamese UI copy ("tiếp tục xem" / "xem lại từ đầu") and visible DOM layout;
        // it can break if the embed page changes wording or renders inside a cross-origin iframe.
        var lastPopupState = false;
        function detectResumePopup(doc) {
          try {
            var els = doc.querySelectorAll('button, a, div, section, dialog, [role="dialog"], [class*="resume" i], [class*="continue" i]');
            for (var i = 0; i < els.length; i++) {
              var el = els[i];
              if (!isVisible(el)) continue;
              var norm = normalizeText(el.textContent);
              if (norm.length === 0 || norm.length > 350) continue;
              if (norm.indexOf('tiep tuc xem') !== -1 || norm.indexOf('xem lai tu dau') !== -1) {
                return true;
              }
            }
            var frames = doc.querySelectorAll('iframe');
            for (var f = 0; f < frames.length; f++) {
              try {
                if (frames[f].contentDocument && detectResumePopup(frames[f].contentDocument)) return true;
              } catch (_) {}
            }
          } catch (_) {}
          return false;
        }

        function checkPopupState() {
          var popupNow = detectResumePopup(document);
          if (popupNow !== lastPopupState) {
            lastPopupState = popupNow;
            log(popupNow ? 'resume-popup: shown' : 'resume-popup: hidden');
          }
        }

        function tickSkip() {
          if (Date.now() - startedAt > maxSkipMs) {
            try {
              if (window.__ncAdTimer) clearInterval(window.__ncAdTimer);
              if (window.__ncAdObserver) window.__ncAdObserver.disconnect();
            } catch (_) {}
            return;
          }
          runAutoSkipScan();
          attachVideoListeners(document);
          checkPopupState();
        }

        inspectVideoAndIframes(true);
        applyMediaMetadata();
        tickSkip();
        window.__ncVideoTimer = setInterval(function() {
          if (Date.now() - startedAt > maxMediaMs) {
            try { if (window.__ncVideoTimer) clearInterval(window.__ncVideoTimer); } catch (_) {}
            return;
          }
          inspectVideoAndIframes(false);
        }, 2000);
        window.__ncMediaTimer = setInterval(function() {
          if (Date.now() - startedAt > maxMediaMs) {
            try { if (window.__ncMediaTimer) clearInterval(window.__ncMediaTimer); } catch (_) {}
            return;
          }
          applyMediaMetadata();
          attachVideoListeners(document);
        }, 2000);
        window.__ncAdTimer = setInterval(tickSkip, 1000);
        if (meta.autoSkipEnabled) logAutoSkip('waiting');
        if (window.MutationObserver && document.documentElement) {
          window.__ncAdObserver = new MutationObserver(function() {
            runAutoSkipScan();
            attachVideoListeners(document);
            checkPopupState();
          });
          window.__ncAdObserver.observe(document.documentElement, { childList: true, subtree: true, attributes: true });
        }
      })();
    ''';
    try {
      await controller.runJavaScript(js);
    } catch (e) {
      debugPrint('[PlayerJS] Failed to inject core helpers: $e');
    }
  }

  Future<void> _injectMediaSessionWithArtwork() async {
    final artwork = await _getArtworkPayload();
    final controller = _controller;
    if (controller == null || !mounted || _isExiting) return;

    final payloadJson = jsonEncode({
      'artworkMode': artwork.mode,
      'artworkBytes': artwork.bytes,
      'artworkType': artwork.mimeType,
      'artworkSrc': artwork.src,
    });

    final js = '''
      (function() {
        var art = $payloadJson;
        try {
          if (window.PlayerBridge && window.PlayerBridge.postMessage) {
            window.PlayerBridge.postMessage('artwork-mode: ' + art.artworkMode);
            window.PlayerBridge.postMessage('artwork-bytes: ' + art.artworkBytes);
            window.PlayerBridge.postMessage('artwork-type: ' + art.artworkType);
          }
          if (window.__ncMeta) {
            window.__ncMeta.artworkSrc = art.artworkSrc;
            window.__ncMeta.artworkType = art.artworkType;
            window.__ncForceArtworkRefresh = true;
            if (window.__ncApplyMediaMetadata) window.__ncApplyMediaMetadata();
          }
        } catch (_) {}
      })();
    ''';
    try {
      await controller.runJavaScript(js);
    } catch (e) {
      debugPrint('[PlayerJS] Failed to inject artwork metadata: $e');
    }
  }

  Future<void> _togglePlayPause() async {
    final controller = _controller;
    if (controller == null) {
      _flashToast('Phát / Tạm dừng');
      return;
    }
    const js = '''
      (function() {
        var v = window.__ncFindVideo ? window.__ncFindVideo() : document.querySelector('video');
        if (v) {
          if (v.paused) { v.play(); return 'playing'; }
          else { v.pause(); return 'paused'; }
        }
        var btn = document.querySelector('.jw-icon-playback, .plyr__control[data-plyr="play"], button[aria-label*="Play"], .vjs-play-control');
        if (btn) { btn.click(); return 'toggled'; }
        return 'none';
      })();
    ''';
    try {
      final res = await controller.runJavaScriptReturningResult(js);
      final text = res.toString();
      if (text.contains('paused')) {
        _flashToast('Đã tạm dừng');
      } else if (text.contains('playing')) {
        _flashToast('Đang phát');
      } else {
        _flashToast('Phát / Tạm dừng');
      }
    } catch (_) {}
  }

  Future<void> _seekBy(int seconds) async {
    _flashToast(seconds > 0 ? '+${seconds}s' : '${seconds}s');
    final controller = _controller;
    if (controller == null) return;
    final js = '''
      (function() {
        var v = window.__ncFindVideo ? window.__ncFindVideo() : document.querySelector('video');
        if (!v) return 'no-video';
        var target = Math.max(0, (v.currentTime || 0) + ($seconds));
        v.currentTime = target;
        return 'ok:' + (isFinite(v.currentTime) ? v.currentTime.toFixed(1) : target.toFixed(1));
      })();
    ''';
    try {
      final res = await controller.runJavaScriptReturningResult(js);
      final cleaned = res.toString().replaceAll('"', '').trim();
      if (cleaned.startsWith('ok:')) {
        _logDiagnostic('seek-result: ok currentTime=${cleaned.substring(3)}');
      } else {
        _logDiagnostic('seek-result: no-video');
      }
    } catch (_) {
      _logDiagnostic('seek-result: no-video');
    }
  }

  void _logGesture(String detail) {
    final msg = 'gesture: $detail';
    debugPrint('[PlayerGesture] $msg');
    if (mounted) {
      AppScope.maybeOf(context)?.playerLogs?.add(msg);
    }
  }

  void _flashToast(String msg) {
    if (!mounted || _isExiting) return;
    _toastTimer?.cancel();
    setState(() => _statusToast = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _statusToast = null);
    });
  }

  void _scheduleFullscreenControlsHide() {
    _fullscreenControlsTimer?.cancel();
    if (_isTv || !_isFullscreen || _isExiting) return;
    _fullscreenControlsTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || !_isFullscreen || _isExiting || _drawerOpen) return;
      setState(() => _fullscreenControlsVisible = false);
    });
  }

  void _showFullscreenControls() {
    if (!mounted || _isTv || _isExiting || !_isFullscreen) return;
    _fullscreenControlsTimer?.cancel();
    if (!_fullscreenControlsVisible) {
      setState(() => _fullscreenControlsVisible = true);
    }
    _scheduleFullscreenControlsHide();
  }

  void _runControlAction(VoidCallback action) {
    action();
    _scheduleFullscreenControlsHide();
  }

  void _onSwipePointerDown(PointerDownEvent event) {
    if (_isTv || _drawerOpen || _pageDialogVisible ||
        (_playerLogs?.touchTraceEnabled.value ?? false)) {
      return;
    }
    if (_verticalSwipePointer != null) {
      _verticalSwipeHadMultiplePointers = true;
      return;
    }
    _verticalSwipePointer = event.pointer;
    _verticalSwipeStart = event.position;
    _verticalSwipeHadMultiplePointers = false;
  }

  void _onVideoPointerDown(PointerDownEvent event) {
    if (_pageDialogVisible && !_drawerOpen && !_isTv) {
      _logDiagnostic('gesture-observed: page-dialog');
    }
    _onSwipePointerDown(event);
  }

  void _onSwipePointerUp(PointerUpEvent event) {
    if (_verticalSwipePointer != event.pointer) return;

    final start = _verticalSwipeStart;
    final hadMultiplePointers = _verticalSwipeHadMultiplePointers;
    _verticalSwipePointer = null;
    _verticalSwipeStart = null;
    _verticalSwipeHadMultiplePointers = false;
    if (start == null || hadMultiplePointers || _drawerOpen || _pageDialogVisible) return;

    final delta = event.position - start;
    final screenWidth = MediaQuery.sizeOf(context).width;
    if (start.dx < 24.0 || start.dx > screenWidth - 24.0) {
      _logGesture('swipe ignored:edge-zone');
      return;
    }

    final threshold = PlayerScreen.verticalSwipeThreshold(
      isFullscreen: _isFullscreen,
      orientation: MediaQuery.orientationOf(context),
    );
    if (!PlayerScreen.isIntentionalVerticalSwipe(
      dx: delta.dx,
      dy: delta.dy,
      threshold: threshold,
    )) {
      final reason = delta.dy.abs() <= threshold ? 'below-threshold' : 'ambiguous-direction';
      _logGesture('swipe ignored:$reason dx=${delta.dx.toStringAsFixed(1)} '
          'dy=${delta.dy.toStringAsFixed(1)} threshold=${threshold.toStringAsFixed(0)}');
      return;
    }

    final direction = delta.dy < 0 ? 'up' : 'down';
    if (direction == 'up') {
      if (_isFullscreen) {
        final screenHeight = MediaQuery.sizeOf(context).height;
        if (!_fullscreenControlsVisible && start.dy >= screenHeight - 112.0) {
          _logGesture('swipe-up-controls-from-bottom');
          _showFullscreenControls();
        } else {
          _logGesture('swipe-up ignored:already-fullscreen');
        }
      } else {
        _logGesture('swipe-up-fullscreen');
        _setFullscreen(true, reason: 'gesture:swipe-up-fullscreen');
      }
    } else if (_isFullscreen) {
      _logGesture('swipe-down-exit-fullscreen');
      _setFullscreen(false, reason: 'gesture:swipe-down-exit-fullscreen');
    } else if (widget.session != null && !_isTv) {
      _logGesture('swipe-down-mini');
      _minimizeToMini(source: 'gesture:swipe-down-mini');
    } else {
      _logGesture('swipe-down-close');
      _exitPlayer(source: 'gesture:swipe-down-close');
    }
  }

  void _onSwipePointerCancel(PointerCancelEvent event) {
    if (_verticalSwipePointer != event.pointer) return;
    _verticalSwipePointer = null;
    _verticalSwipeStart = null;
    _verticalSwipeHadMultiplePointers = false;
  }

  KeyEventResult _handleRemoteKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack) {
      _handleBackAction(source: 'RemoteKey:${key.keyLabel}');
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlayPause();
      return KeyEventResult.handled;
    }

    // DeX / physical keyboard shortcuts for non-TV mode.
    if (!_isTv) {
      if (_drawerOpen) return KeyEventResult.ignored;
      if (key == LogicalKeyboardKey.space) {
        _togglePlayPause();
        _logGesture('key-space-play-pause');
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _seekBy(-10);
        _logGesture('key-seek -10s');
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        _seekBy(10);
        _logGesture('key-seek +10s');
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyF) {
        _setFullscreen(!_isFullscreen, reason: 'key-f');
        _logGesture('key-f-fullscreen');
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final orientation = MediaQuery.orientationOf(context);
    if (_lastLoggedOrientation != orientation) {
      _lastLoggedOrientation = orientation;
      debugPrint('[PlayerOrient] MediaQuery orientation=$orientation, isTv=$_isTv, isFullscreen=$_isFullscreen');
    }

    final isMini = !_isTv && (widget.session?.isMini ?? false);
    final useExpandedStage = !isMini && (_isTv || _isFullscreen || orientation == Orientation.landscape);

    final mq = MediaQuery.of(context);
    final screenSize = mq.size;
    final padding = mq.padding;
    final safeWidth = (screenSize.width - padding.left - padding.right).clamp(1.0, screenSize.width);
    final isWide = AppScope.of(context).isWideLayout(context);

    late final Rect videoRect;
    Rect detailsRect = Rect.zero;
    Rect miniFooterRect = Rect.zero;
    double miniCardLeft = 0;
    double miniCardTop = 0;
    double miniWidth = 0;
    double miniTotalHeight = 0;

    if (isMini) {
      miniWidth = screenSize.width < 380 ? 176.0 : (isWide ? 240.0 : 196.0);
      final miniVideoHeight = miniWidth * 9 / 16;
      const miniFooterHeight = 44.0;
      miniTotalHeight = miniVideoHeight + miniFooterHeight;
      final rightMargin = padding.right + 12.0;
      final bottomMargin = padding.bottom + (isWide ? 16.0 : 88.0);
      miniCardLeft = (screenSize.width - rightMargin - miniWidth).clamp(8.0, screenSize.width);
      miniCardTop = (screenSize.height - bottomMargin - miniTotalHeight).clamp(padding.top + 8.0, screenSize.height);
      videoRect = Rect.fromLTWH(miniCardLeft, miniCardTop, miniWidth, miniVideoHeight);
      miniFooterRect = Rect.fromLTWH(miniCardLeft, cardTopOrZero(miniCardTop + miniVideoHeight), miniWidth, miniFooterHeight);
    } else if (useExpandedStage) {
      videoRect = Rect.fromLTWH(0, 0, screenSize.width, screenSize.height);
    } else {
      final videoHeight = safeWidth * 9 / 16;
      videoRect = Rect.fromLTWH(padding.left, padding.top, safeWidth, videoHeight);
      final detailsHeight =
          (screenSize.height - padding.top - padding.bottom - videoHeight).clamp(0.0, screenSize.height);
      detailsRect = Rect.fromLTWH(padding.left, padding.top + videoHeight, safeWidth, detailsHeight);
    }

    final Widget stageStack = Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          if (!isMini)
            Positioned.fill(
              child: ColoredBox(
                color: useExpandedStage ? Colors.black : const Color(0xFF0B0D14),
              ),
            ),
          if (!isMini && !useExpandedStage)
            Positioned.fromRect(
              rect: detailsRect,
              child: _buildPortraitDetailsPanel(),
            ),
          if (isMini)
            Positioned(
              left: miniCardLeft,
              top: miniCardTop,
              width: miniWidth,
              height: miniTotalHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF141824),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white24),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 16,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
              ),
            ),
          // Keep WebViewWidget at one invariant Stack -> Positioned.fromRect slot so switching
          // between portrait, fullscreen, and mini-player never remounts or reloads the video.
          Positioned.fromRect(
            rect: videoRect,
            child: _buildVideoStage(
              isFullscreenStage: useExpandedStage,
              isCompactHud: !useExpandedStage,
              isMini: isMini,
            ),
          ),
          if (isMini)
            Positioned.fromRect(
              rect: miniFooterRect,
              child: _buildMiniFooter(),
            ),
        ],
      ),
    );

    final playerStageCanTakeFocus = !isMini && !_isTv;
    final focusedStage = Focus(
      focusNode: _playerFocusNode,
      autofocus: playerStageCanTakeFocus,
      canRequestFocus: playerStageCanTakeFocus,
      skipTraversal: !playerStageCanTakeFocus,
      onKeyEvent: isMini ? null : _handleRemoteKey,
      child: stageStack,
    );

    if (widget.session != null) {
      return focusedStage;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _isExiting) return;
        _handleBackAction(source: 'PopScope');
      },
      child: focusedStage,
    );
  }

  double cardTopOrZero(double value) => value < 0 ? 0.0 : value;

  Widget _buildMiniFooter() {
    return Material(
      color: const Color(0xFF141824),
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
      child: InkWell(
        onTap: _expandFromMini,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.film.summary.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Tập ${_currentEpisode.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60, fontSize: 10),
                    ),
                  ],
                ),
              ),
              if (_canControlVideo)
                InkWell(
                  onTap: _togglePlayPause,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18),
                  ),
                ),
              InkWell(
                onTap: () => _exitPlayer(source: 'mini-close'),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoStage({
    required bool isFullscreenStage,
    required bool isCompactHud,
    required bool isMini,
  }) {
    final traceTouchEnabled = _playerLogs?.touchTraceEnabled.value ?? false;
    final touchMode = isMini ? 'mini' : (_isFullscreen ? 'fullscreen' : 'normal');

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: traceTouchEnabled
          ? (event) => _onTraceTouch(event, touchMode)
          : null,
      child: _buildVideoStageStack(
        isFullscreenStage: isFullscreenStage,
        isCompactHud: isCompactHud,
        isMini: isMini,
        traceTouchEnabled: traceTouchEnabled,
      ),
    );
  }

  Widget _buildVideoStageStack({
    required bool isFullscreenStage,
    required bool isCompactHud,
    required bool isMini,
    required bool traceTouchEnabled,
  }) {
    final videoSurface = Stack(
      fit: StackFit.expand,
      children: [
        WebViewWidget(key: _webViewKey, controller: _controller!),
        if (_customFullscreenWidget != null) _customFullscreenWidget!,
      ],
    );
    final surfaceWithSwipeTracking = !isMini && !_isTv
        ? Listener(
            key: const ValueKey('player_vertical_swipe_listener'),
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onVideoPointerDown,
            onPointerUp: _onSwipePointerUp,
            onPointerCancel: _onSwipePointerCancel,
            child: videoSurface,
          )
        : videoSurface;

    final stage = Stack(
      key: _videoStageKey,
      fit: StackFit.expand,
      children: [
        surfaceWithSwipeTracking,
        if (isMini)
          IgnorePointer(
            ignoring: traceTouchEnabled,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _expandFromMini,
            ),
          ),
        if (_isLoadingPage)
          IgnorePointer(
            child: Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFFE50914)),
                    const SizedBox(height: 12),
                    Text(
                      '\u0110ang t\u1ea3i ${_currentEpisode.name} ($_progress%)',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_statusToast != null)
          IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  _statusToast!,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        if (_drawerOpen && isFullscreenStage) _buildEpisodeDrawer(),
      ],
    );

    if (_isTv || !isFullscreenStage || isMini) return stage;
    return Column(
      children: [
        Expanded(child: stage),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOutCubic,
          alignment: Alignment.topCenter,
          clipBehavior: Clip.hardEdge,
          child: _fullscreenControlsVisible
              ? _buildPlayerControlsPanel(
                  isFullscreenStage: true,
                  isCompactHud: isCompactHud,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildPlayerControlsPanel({
    required bool isFullscreenStage,
    required bool isCompactHud,
  }) {
    final horizontalPadding = isCompactHud ? 8.0 : 16.0;
    final iconPadding = isCompactHud ? 6.0 : 10.0;

    return SafeArea(
      top: false,
      bottom: isFullscreenStage,
      left: isFullscreenStage,
      right: isFullscreenStage,
      child: Container(
        key: const ValueKey('player_controls_panel'),
        width: double.infinity,
        margin: isFullscreenStage ? EdgeInsets.zero : const EdgeInsets.only(bottom: 14),
        padding: EdgeInsets.fromLTRB(horizontalPadding, 8, horizontalPadding, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF141824),
          borderRadius: isFullscreenStage ? null : BorderRadius.circular(14),
          border: isFullscreenStage ? null : Border.all(color: Colors.white10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                TvFocusable(
                  focusNode: _controlsBackFocusNode,
                  onPressed: () => _runControlAction(
                    () => _handleBackAction(source: 'PlayerControlsBack'),
                  ),
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: EdgeInsets.all(iconPadding),
                    child: Icon(
                      Icons.arrow_back,
                      color: Colors.white,
                      size: isCompactHud ? 20 : 24,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.film.summary.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isCompactHud ? 13 : 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${_currentServer.serverName} \u00b7 T\u1eadp ${_currentEpisode.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: isCompactHud ? 11 : 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isFullscreenStage)
                  TvFocusable(
                    onPressed: () => _runControlAction(
                      () => setState(() => _drawerOpen = true),
                    ),
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: EdgeInsets.all(iconPadding),
                      child: const Icon(Icons.playlist_play, color: Colors.white),
                    ),
                  ),
                if (!_isTv)
                  TvFocusable(
                    onPressed: () => _runControlAction(
                      () => _setFullscreen(!_isFullscreen, reason: 'PlayerControlsFullscreen'),
                    ),
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: EdgeInsets.all(iconPadding),
                      child: Icon(
                        _isFullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: isCompactHud ? 22 : 26,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _hudButton(
                    icon: Icons.skip_previous_rounded,
                    label: '',
                    onTap: _hasPrev
                        ? () => _runControlAction(
                              () => _switchEpisode(_serverIndex, _episodeIndex - 1),
                            )
                        : null,
                  ),
                  const SizedBox(width: 6),
                  _hudButton(
                    icon: Icons.replay_10_rounded,
                    label: '-10s',
                    onTap: () => _runControlAction(() => _seekBy(-10)),
                  ),
                  const SizedBox(width: 8),
                  _hudButton(
                    icon: Icons.play_arrow_rounded,
                    label: 'Ph\u00e1t / T\u1ea1m d\u1eebng',
                    primary: true,
                    onTap: () => _runControlAction(_togglePlayPause),
                  ),
                  const SizedBox(width: 8),
                  _hudButton(
                    icon: Icons.forward_10_rounded,
                    label: '+10s',
                    onTap: () => _runControlAction(() => _seekBy(10)),
                  ),
                  const SizedBox(width: 6),
                  _hudButton(
                    icon: Icons.skip_next_rounded,
                    label: '',
                    onTap: _hasNext
                        ? () => _runControlAction(
                              () => _switchEpisode(_serverIndex, _episodeIndex + 1),
                            )
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hudButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool primary = false,
  }) {
    final enabled = onTap != null;
    return TvFocusable(
      onPressed: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: primary ? const Color(0xFFE50914) : Colors.white12,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 20),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPortraitDetailsPanel() {
    final s = widget.film.summary;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildPlayerControlsPanel(isFullscreenStage: false, isCompactHud: true),
        if (s.originalName.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            s.originalName,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _infoPill('${_currentServer.serverName} · Tập ${_currentEpisode.name}', accent: true),
            if (s.year.isNotEmpty) _infoPill(s.year),
            if (s.quality.isNotEmpty) _infoPill(s.quality),
            if (s.language.isNotEmpty) _infoPill(s.language),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(color: Colors.white12),
        const SizedBox(height: 10),
        const Text(
          'Chọn máy chủ',
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: List.generate(widget.film.episodes.length, (i) {
            return ChoiceChip(
              label: Text(widget.film.episodes[i].serverName),
              selected: i == _serverIndex,
              onSelected: (_) => setState(() {
                _serverIndex = i;
                if (_episodeIndex >= _currentServer.items.length) {
                  _episodeIndex = 0;
                }
              }),
            );
          }),
        ),
        const SizedBox(height: 16),
        const Text(
          'Danh sách tập',
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 2.1,
          ),
          itemCount: _currentServer.items.length,
          itemBuilder: (context, idx) {
            final ep = _currentServer.items[idx];
            final isCurrent = idx == _episodeIndex;
            return GestureDetector(
              onTap: () => _switchEpisode(_serverIndex, idx),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isCurrent ? const Color(0xFFE50914) : const Color(0xFF1A2030),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isCurrent ? Colors.white54 : Colors.white12,
                  ),
                ),
                child: Text(
                  ep.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _infoPill(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? const Color(0xFFE50914) : const Color(0xFF1A2030),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildEpisodeDrawer() {
    return Positioned(
      top: 0,
      bottom: 0,
      right: 0,
      width: 340,
      child: Material(
        color: const Color(0xFF10131E).withValues(alpha: 0.96),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Chọn tập / Máy chủ',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TvFocusable(
                      onPressed: () => _runControlAction(
                        () => setState(() => _drawerOpen = false),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.close, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _hudButton(
                        icon: Icons.skip_previous_rounded,
                        label: 'Tập trước',
                        onTap: _hasPrev
                            ? () => _switchEpisode(_serverIndex, _episodeIndex - 1)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _hudButton(
                        icon: Icons.skip_next_rounded,
                        label: 'Tập sau',
                        onTap: _hasNext
                            ? () => _switchEpisode(_serverIndex, _episodeIndex + 1)
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: List.generate(widget.film.episodes.length, (i) {
                    return TvFocusable(
                      onPressed: () => setState(() {
                        _serverIndex = i;
                        if (_episodeIndex >= _currentServer.items.length) {
                          _episodeIndex = 0;
                        }
                      }),
                      borderRadius: BorderRadius.circular(20),
                      child: ChoiceChip(
                        label: Text(widget.film.episodes[i].serverName),
                        selected: i == _serverIndex,
                        onSelected: (_) => setState(() {
                          _serverIndex = i;
                          if (_episodeIndex >= _currentServer.items.length) {
                            _episodeIndex = 0;
                          }
                        }),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 2.1,
                  ),
                  itemCount: _currentServer.items.length,
                  itemBuilder: (context, idx) {
                    final ep = _currentServer.items[idx];
                    final isCurrent = idx == _episodeIndex;
                    return TvFocusable(
                      autofocus: _isTv && isCurrent,
                      onPressed: () => _switchEpisode(_serverIndex, idx),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isCurrent ? const Color(0xFFE50914) : const Color(0xFF1D2436),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          ep.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtworkPayload {
  final String src;
  final String mode;
  final int bytes;
  final String mimeType;

  const _ArtworkPayload({
    required this.src,
    required this.mode,
    required this.bytes,
    required this.mimeType,
  });
}
