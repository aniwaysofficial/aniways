import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:aniways/core/logger.dart';

/// Service managing rich local notifications with Android Notification Grouping
/// for new anime episode releases.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();
  factory NotificationService() => instance;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static const MethodChannel _deviceChannel = MethodChannel(
    'com.aniways.app/device_control',
  );

  bool _initialized = false;

  /// Global Android notification channel for episode releases
  static const String channelId = 'episode_releases';
  static const String channelName = 'Episode Releases';
  static const String channelDesc =
      'Notifications when newly released episodes are verified and ready to stream';

  /// Dedicated Android notification channel for offline episode downloads
  static const String downloadsChannelId = 'episode_downloads';
  static const String downloadsChannelName = 'Episode Downloads';
  static const String downloadsChannelDesc =
      'Download progress and completion alerts for offline episodes';

  /// Notification grouping key
  static const String episodeGroupKey = 'com.aniways.notifications.EPISODES';

  /// Fixed notification ID for the group summary
  static const int groupSummaryId = 999998;

  /// Callback when user taps a notification
  static void Function(Map<String, dynamic> payload)? onNotificationTapped;

  Map<String, dynamic>? _pendingPayload;
  Map<String, dynamic>? get pendingPayload => _pendingPayload;
  void clearPendingPayload() => _pendingPayload = null;

  /// Initializes the local notification plugin and creates notification channels.
  Future<void> init() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_launcher_monochrome',
    );
    const initSettings = InitializationSettings(android: androidSettings);

    await _notifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payloadStr = response.payload;
        if (payloadStr != null && payloadStr.isNotEmpty) {
          try {
            final data = jsonDecode(payloadStr) as Map<String, dynamic>;
            onNotificationTapped?.call(data);
          } catch (e) {
            log.w('Failed to decode notification payload: $e');
          }
        }
      },
    );

    try {
      final launchDetails = await _notifications
          .getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final payloadStr = launchDetails?.notificationResponse?.payload;
        if (payloadStr != null && payloadStr.isNotEmpty) {
          final data = jsonDecode(payloadStr) as Map<String, dynamic>;
          _pendingPayload = data;
          if (onNotificationTapped != null) {
            _pendingPayload = null;
            onNotificationTapped?.call(data);
          }
        }
      }
    } catch (e) {
      log.w('Could not read notification launch details: $e');
    }

    // Create high-importance Android notification channel
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDesc,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          'general_notifications',
          'General Notifications',
          description: 'App announcements and system updates',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
      await android.createNotificationChannel(
        const AndroidNotificationChannel(
          downloadsChannelId,
          downloadsChannelName,
          description: downloadsChannelDesc,
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        ),
      );
    }

    _initialized = true;
  }

  /// Checks whether notifications are allowed by the operating system.
  Future<bool> areNotificationsEnabled() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final enabled = await android.areNotificationsEnabled();
      return enabled ?? false;
    }
    return true;
  }

  /// Requests notification permission on Android 13+ (API 33+).
  Future<bool> requestPermission() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final granted = await android.requestNotificationsPermission();
      return granted ?? false;
    }
    return true;
  }

  /// Opens the operating system notification settings screen for this app.
  Future<void> openSettings() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      await android.openAppNotificationSettings();
    }
  }

  /// Opens the device battery optimization prompt or App Info settings screen for Aniways.
  Future<void> openBatteryOptimizationSettings() async {
    try {
      await _deviceChannel.invokeMethod('openBatterySettings');
    } catch (e) {
      log.w('Could not open battery settings via device channel: $e');
      await openSettings();
    }
  }

  /// Checks whether battery optimization is ignored (set to "Unrestricted") on Android.
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      final isIgnoring = await _deviceChannel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return isIgnoring ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Downloads and caches the anime cover poster to local storage so it can be
  /// displayed as a rich big picture / thumbnail in Android notifications.
  Future<String?> _resolvePosterPath(int animeId, String? coverUrl) async {
    if (coverUrl == null || coverUrl.trim().isEmpty) return null;

    try {
      final tempDir = Directory.systemTemp;
      final file = File('${tempDir.path}/poster_$animeId.jpg');
      if (await file.exists() && (await file.length()) > 0) {
        return file.path;
      }

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      final request = await client.getUrl(Uri.parse(coverUrl));
      final response = await request.close();
      if (response.statusCode != 200) {
        client.close();
        return null;
      }

      final bytes = await response.fold<List<int>>(
        <int>[],
        (buffer, data) => buffer..addAll(data),
      );
      client.close();

      if (bytes.isEmpty) return null;

      await file.writeAsBytes(bytes);
      return file.path;
    } catch (e) {
      log.w('Could not download notification poster for anime $animeId: $e');
      return null;
    }
  }

  /// Shows an episode release notification with Android group bundling and rich poster artwork.
  Future<void> showEpisodeNotification({
    required int animeId,
    required String animeTitle,
    required int episodeNumber,
    int availableProvidersCount = 1,
    String? audioLabel,
    String? coverUrl,
  }) async {
    await init();

    final id = (animeId * 1000 + episodeNumber) & 0x7FFFFFFF;
    final audioSuffix = audioLabel != null && audioLabel.isNotEmpty
        ? ' · $audioLabel'
        : '';
    final title = '$animeTitle · Episode $episodeNumber';
    final body = 'Now ready to stream$audioSuffix · Tap to watch';

    final payload = jsonEncode({
      'type': 'episode',
      'animeId': animeId,
      'episode': episodeNumber,
      'title': animeTitle,
      'coverUrl': coverUrl,
    });

    final posterPath = await _resolvePosterPath(animeId, coverUrl);
    final bigTextStyle = BigTextStyleInformation(
      body,
      contentTitle: title,
      summaryText: audioSuffix.isNotEmpty
          ? audioSuffix.replaceFirst(' · ', '')
          : 'New Episode',
    );

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDesc,
      importance: Importance.high,
      priority: Priority.high,
      groupKey: episodeGroupKey,
      groupAlertBehavior: GroupAlertBehavior.children,
      icon: '@drawable/ic_launcher_monochrome',
      largeIcon: posterPath != null ? FilePathAndroidBitmap(posterPath) : null,
      styleInformation: bigTextStyle,
      category: AndroidNotificationCategory.status,
    );

    // 1. Show the individual child notification
    await _notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: androidDetails),
      payload: payload,
    );

    // 2. Update or show the group summary notification
    await _updateGroupSummary();
  }

  static int _downloadNotificationId(
    int animeId,
    int episodeNumber,
    String audio,
  ) => ('${animeId}_${episodeNumber}_$audio'.hashCode & 0x7FFFFFFF);

  /// Shows or updates a silent ongoing progress notification for an episode download.
  Future<void> showDownloadProgressNotification({
    required int animeId,
    required String animeTitle,
    required int episodeNumber,
    required String audio,
    required int progressPercent,
  }) async {
    await init();
    final id = _downloadNotificationId(animeId, episodeNumber, audio);
    final clamped = progressPercent.clamp(0, 100);
    final androidDetails = AndroidNotificationDetails(
      downloadsChannelId,
      downloadsChannelName,
      channelDescription: downloadsChannelDesc,
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      ongoing: true,
      autoCancel: false,
      showProgress: true,
      maxProgress: 100,
      progress: clamped,
      silent: true,
      icon: '@drawable/ic_launcher_monochrome',
      category: AndroidNotificationCategory.progress,
    );

    await _notifications.show(
      id: id,
      title: animeTitle,
      body:
          'Downloading Episode $episodeNumber (${audio.toUpperCase()}) · $clamped%',
      notificationDetails: NotificationDetails(android: androidDetails),
    );
  }

  /// Replaces the progress notification with a completed download alert.
  Future<void> showDownloadCompletedNotification({
    required int animeId,
    required String animeTitle,
    required int episodeNumber,
    required String audio,
  }) async {
    await init();
    final id = _downloadNotificationId(animeId, episodeNumber, audio);
    final payload = jsonEncode({
      'animeId': animeId,
      'episodeNumber': episodeNumber,
      'audio': audio,
    });
    const androidDetails = AndroidNotificationDetails(
      downloadsChannelId,
      downloadsChannelName,
      channelDescription: downloadsChannelDesc,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      autoCancel: true,
      icon: '@drawable/ic_launcher_monochrome',
      category: AndroidNotificationCategory.status,
    );

    await _notifications.show(
      id: id,
      title: 'Download complete',
      body:
          '$animeTitle · Episode $episodeNumber (${audio.toUpperCase()}) is ready offline',
      notificationDetails: const NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }

  /// Replaces the progress notification with a failure alert.
  Future<void> showDownloadFailedNotification({
    required int animeId,
    required String animeTitle,
    required int episodeNumber,
    required String audio,
    String? errorMessage,
  }) async {
    await init();
    final id = _downloadNotificationId(animeId, episodeNumber, audio);
    const androidDetails = AndroidNotificationDetails(
      downloadsChannelId,
      downloadsChannelName,
      channelDescription: downloadsChannelDesc,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      autoCancel: true,
      icon: '@drawable/ic_launcher_monochrome',
      category: AndroidNotificationCategory.error,
    );

    await _notifications.show(
      id: id,
      title: 'Download failed',
      body:
          '$animeTitle · Episode $episodeNumber${errorMessage != null ? ' ($errorMessage)' : ''}',
      notificationDetails: const NotificationDetails(android: androidDetails),
    );
  }

  /// Dismisses an active or paused download notification.
  Future<void> cancelDownloadNotification({
    required int animeId,
    required int episodeNumber,
    required String audio,
  }) async {
    await init();
    await _notifications.cancel(
      id: _downloadNotificationId(animeId, episodeNumber, audio),
    );
  }

  /// Notification ID reserved for app updates
  static const int updateNotificationId = 999999;

  /// Shows an in-app update available notification.
  Future<void> showUpdateNotification({
    required String latestVersion,
    required String currentVersion,
    String? title,
  }) async {
    await init();

    final notifTitle = 'Aniways Update Available (v$latestVersion)';
    final notifBody =
        'A new version of Aniways is ready to install. Tap to update.';

    final payload = jsonEncode({
      'type': 'app_update',
      'version': latestVersion,
    });

    final bigTextStyle = BigTextStyleInformation(
      notifBody,
      contentTitle: notifTitle,
      summaryText: 'Update Available',
    );

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDesc,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@drawable/ic_launcher_monochrome',
      styleInformation: bigTextStyle,
      category: AndroidNotificationCategory.status,
    );

    await _notifications.show(
      id: updateNotificationId,
      title: notifTitle,
      body: notifBody,
      notificationDetails: NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }

  /// Shows or updates the summary notification for the episode group.
  /// Only posts a summary when two or more episode alerts are active in the shade,
  /// preventing generic summary collapsing when only a single anime episode arrives.
  Future<void> _updateGroupSummary() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;

    try {
      final active = await android.getActiveNotifications();
      // Count active notifications belonging to the episode group/channel (excluding the summary)
      final episodeNotifs = active
          .where(
            (n) =>
                n.id != groupSummaryId &&
                (n.groupKey == episodeGroupKey || n.channelId == channelId),
          )
          .toList();

      if (episodeNotifs.length <= 1) {
        // If there's only 0 or 1 episode notification, cancel the group summary so Android
        // renders the full rich card (poster, title, episode) without collapsing into a generic summary.
        await _notifications.cancel(id: groupSummaryId);
        return;
      }

      final summaryDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        groupKey: episodeGroupKey,
        setAsGroupSummary: true,
        groupAlertBehavior: GroupAlertBehavior.children,
        icon: '@drawable/ic_launcher_monochrome',
      );

      await _notifications.show(
        id: groupSummaryId,
        title: 'Aniways · ${episodeNotifs.length} New Episodes Ready',
        body:
            '${episodeNotifs.length} anime episodes are verified and ready to stream',
        notificationDetails: NotificationDetails(android: summaryDetails),
      );
    } catch (e) {
      log.w('Could not update group summary: $e');
    }
  }

  /// Cancels all notifications for a specific anime series.
  Future<void> cancelForAnime(int animeId) async {
    // Cancels potential recent episodes
    for (var ep = 1; ep <= 100; ep++) {
      final id = (animeId * 1000 + ep) & 0x7FFFFFFF;
      await _notifications.cancel(id: id);
    }
  }

  /// Cancels a scheduled or active notification for a specific anime episode.
  Future<void> cancelScheduledNotification(
    int animeId,
    int episodeNumber,
  ) async {
    final id = (animeId * 1000 + episodeNumber) & 0x7FFFFFFF;
    await _notifications.cancel(id: id);
  }

  /// Clears all active notifications.
  Future<void> cancelAll() async {
    await _notifications.cancelAll();
  }
}
