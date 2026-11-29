import 'dart:io';
import 'package:flutter/services.dart';
import 'package:aniways/core/logger.dart';

/// Reference-counted bridge to Android's `DownloadForegroundService`
/// (`com.aniways.app/download_service`), keeping the Dart engine and network
/// sockets alive while episode or app-update downloads run in the background.
class BackgroundDownloadService {
  BackgroundDownloadService._();
  static final BackgroundDownloadService instance =
      BackgroundDownloadService._();

  static const MethodChannel _channel =
      MethodChannel('com.aniways.app/download_service');

  final Set<String> _activeTags = {};

  bool get _isAndroid => Platform.isAndroid;

  Future<void> acquire(
    String tag, {
    required String title,
    required String body,
    int progress = -1,
  }) async {
    final wasEmpty = _activeTags.isEmpty;
    _activeTags.add(tag);
    if (!_isAndroid) return;

    try {
      await _channel.invokeMethod(wasEmpty ? 'start' : 'update', {
        'title': title,
        'body': body,
        'progress': progress,
      });
    } catch (e) {
      log.w('BackgroundDownloadService.acquire failed: $e');
    }
  }

  Future<void> update(
    String tag, {
    required String title,
    required String body,
    int progress = -1,
  }) async {
    if (!_isAndroid || !_activeTags.contains(tag)) return;
    try {
      await _channel.invokeMethod('update', {
        'title': title,
        'body': body,
        'progress': progress,
      });
    } catch (_) {}
  }

  Future<void> release(String tag) async {
    _activeTags.remove(tag);
    if (!_isAndroid || _activeTags.isNotEmpty) return;

    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      log.w('BackgroundDownloadService.release failed: $e');
    }
  }
}

