import 'dart:async';

import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:aniways/core/logger.dart';

/// Singleton that monitors network connectivity and provides a convenient
/// [executeRequest] wrapper with automatic retry-on-reconnect behaviour.
///
/// ### Setup
/// ```dart
/// // In your app's root widget initState:
/// NetworkUtils().initialize(context);
///
/// // In your dispose:
/// NetworkUtils().dispose();
/// ```
///
/// ### Usage
/// ```dart
/// final data = await NetworkUtils().executeRequest<AnimeResponse>(
///   context,
///   () => api.fetchAnime(id),
///   autoRetry: true,
/// );
/// ```
class NetworkUtils with WidgetsBindingObserver {
  // ── Singleton ───────────────────────────────────────────────────────
  static final NetworkUtils _instance = NetworkUtils._internal();
  factory NetworkUtils() => _instance;
  NetworkUtils._internal();

  // ── Dependencies ────────────────────────────────────────────────────
  final Connectivity _connectivity = Connectivity();

  // ── Subscriptions ───────────────────────────────────────────────────
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  // ── State ───────────────────────────────────────────────────────────
  bool _hasInternet = true;
  bool _isShowingDisconnectedUI = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  /// Reactive connectivity status (`true` when online).
  final ValueNotifier<bool> isOnlineNotifier = ValueNotifier<bool>(true);

  /// Briefly `true` when transitioning back online so the status pill can show
  /// a "Back online" state before hiding.
  final ValueNotifier<bool> showBackOnlineNotifier = ValueNotifier<bool>(false);
  Timer? _backOnlineTimer;

  // ── Debounce timers ─────────────────────────────────────────────────
  Timer? _connectTimer;
  Timer? _disconnectTimer;
  static const _connectDelay = Duration(seconds: 2);
  static const _disconnectDelay = Duration(seconds: 3);

  // ── Public getters ──────────────────────────────────────────────────

  /// Whether the device currently has internet access (synchronous check).
  bool get hasInternet => _hasInternet;

  /// Asynchronous internet check via connectivity transport.
  Future<bool> checkConnection() async {
    final results = await _connectivity.checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  /// Whether the current connectivity type is Wi-Fi.
  Future<bool> get isWifi async {
    final results = await _connectivity.checkConnectivity();
    return results.contains(ConnectivityResult.wifi);
  }

  // ── Initialisation / Disposal ───────────────────────────────────────

  /// Start monitoring. Call once from your root widget's [initState].
  void initialize(BuildContext context) {
    _connectivitySub?.cancel();
    WidgetsBinding.instance.removeObserver(this);

    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      if (results.every((r) => r == ConnectivityResult.none)) {
        _onDisconnected();
      } else {
        _onConnected();
      }
    });

    // Register lifecycle observer (the class itself is the observer via mixin).
    WidgetsBinding.instance.addObserver(this);
    unawaited(_recheckInternet());

    log.d('NetworkUtils initialised');
  }

  /// Clean up listeners and timers.
  void dispose() {
    _connectivitySub?.cancel();
    _cancelTimers();
    WidgetsBinding.instance.removeObserver(this);
  }

  // ── Lifecycle handling ──────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      log.d('App resumed - rechecking connectivity');
      _cancelTimers();
      Future.delayed(const Duration(milliseconds: 500), _recheckInternet);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _cancelTimers();
    }
  }

  // ── Request execution ───────────────────────────────────────────────

  /// Execute a network request with optional automatic retry.
  ///
  /// If [autoRetry] is `true` and the device is offline the method will
  /// wait for the connection to come back and then re-execute [request].
  ///
  /// If [quickCheck] is `true` (default) we skip the up-front internet
  /// verification and only check on failure - this is the fast path.
  Future<T> executeRequest<T>(
    BuildContext context,
    Future<T> Function() request, {
    bool autoRetry = true,
    Duration retryDelay = const Duration(seconds: 1),
    bool quickCheck = true,
  }) async {
    // Optional upfront check.
    if (!quickCheck) {
      final connected = await checkConnection();
      if (!connected) {
        _onDisconnected();
        if (autoRetry) {
          return _waitAndRetry<T>(request, retryDelay);
        }
        throw NoInternetException('No internet connection available');
      }
    }

    // Fast path - just try the request.
    try {
      return await request();
    } catch (e) {
      // If the request fails, check whether it's a connectivity issue.
      final results = await _connectivity.checkConnectivity();
      final offline =
          results.isEmpty || results.contains(ConnectivityResult.none);

      if (offline) {
        _onDisconnected();
        if (autoRetry) return _waitAndRetry<T>(request, retryDelay);
      }
      rethrow;
    }
  }

  // ── Private helpers ─────────────────────────────────────────────────

  Future<void> _recheckInternet() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (results.every((r) => r == ConnectivityResult.none)) {
        _onDisconnected();
      } else {
        _onConnected();
      }
    } catch (_) {}
  }

  void _onDisconnected() {
    if (_lifecycleState != AppLifecycleState.resumed) return;

    _connectTimer?.cancel();
    _disconnectTimer?.cancel();
    _disconnectTimer = Timer(_disconnectDelay, () {
      if (!_isShowingDisconnectedUI) {
        _backOnlineTimer?.cancel();
        showBackOnlineNotifier.value = false;
        _hasInternet = false;
        _isShowingDisconnectedUI = true;
        isOnlineNotifier.value = false;
        log.w('No internet connection');
      }
    });
  }

  void _onConnected() {
    _disconnectTimer?.cancel();
    _connectTimer?.cancel();

    if (_lifecycleState != AppLifecycleState.resumed) {
      _hasInternet = true;
      isOnlineNotifier.value = true;
      return;
    }

    _connectTimer = Timer(_connectDelay, () {
      final wasOffline = _isShowingDisconnectedUI || !_hasInternet;
      _hasInternet = true;
      _isShowingDisconnectedUI = false;
      isOnlineNotifier.value = true;

      if (wasOffline) {
        _backOnlineTimer?.cancel();
        showBackOnlineNotifier.value = true;
        _backOnlineTimer = Timer(const Duration(milliseconds: 2400), () {
          showBackOnlineNotifier.value = false;
        });
      }
    });
  }

  Future<T> _waitAndRetry<T>(
    Future<T> Function() request,
    Duration retryDelay,
  ) async {
    final completer = Completer<T>();
    StreamSubscription<List<ConnectivityResult>>? sub;
    Timer? timeoutTimer;

    Future<void> triggerRetry() async {
      if (completer.isCompleted) return;
      timeoutTimer?.cancel();
      await sub?.cancel();
      await Future<void>.delayed(retryDelay);
      try {
        final result = await request();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e) {
        if (!completer.isCompleted) completer.completeError(e);
      }
    }

    timeoutTimer = Timer(const Duration(seconds: 30), () async {
      await sub?.cancel();
      if (!completer.isCompleted) {
        completer.completeError(
          NoInternetException('No internet connection available'),
        );
      }
    });

    sub = _connectivity.onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) {
        triggerRetry();
      }
    });

    // Guard against connectivity returning before the stream listener attached.
    final current = await _connectivity.checkConnectivity();
    if (current.any((r) => r != ConnectivityResult.none)) {
      unawaited(triggerRetry());
    }

    return completer.future;
  }

  void _cancelTimers() {
    _connectTimer?.cancel();
    _disconnectTimer?.cancel();
    _backOnlineTimer?.cancel();
  }
}

/// Thrown when a request cannot proceed due to lack of connectivity.
class NoInternetException implements Exception {
  final String message;
  NoInternetException(this.message);

  @override
  String toString() => 'NoInternetException: $message';
}
