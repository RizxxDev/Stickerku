import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/changelog_entry.dart';

class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String downloadUrl;
  final bool isDirectApk;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.isDirectApk,
  });
}

class AppUpdateService {
  static const String defaultReleasesApiUrl =
      'https://api.github.com/repos/RizxxDev/Stickerku/releases/latest';
  static const String defaultReleasesPageUrl =
      'https://github.com/RizxxDev/Stickerku/releases/latest';
  static const String _dismissedVersionPrefKey =
      'stikerku_dismissed_update_version';

  static String normalizeVersion(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx >= 0) {
      clean = clean.substring(0, plusIdx);
    }
    final dashIdx = clean.indexOf('-');
    if (dashIdx >= 0) {
      clean = clean.substring(0, dashIdx);
    }
    return clean.trim();
  }

  static List<int> _parseParts(String version) {
    final normalized = normalizeVersion(version);
    if (normalized.isEmpty) return const [0, 0, 0];
    return normalized
        .split('.')
        .map((segment) => int.tryParse(segment.trim()) ?? 0)
        .toList();
  }

  /// Returns `true` when [latest] is strictly greater than [current].
  static bool isNewerVersion(String current, String latest) {
    final curParts = _parseParts(current);
    final latParts = _parseParts(latest);
    final len =
        curParts.length > latParts.length ? curParts.length : latParts.length;
    for (var i = 0; i < len; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final l = i < latParts.length ? latParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static Future<void> dismissVersion(String version) async {
    final normalized = normalizeVersion(version);
    if (normalized.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedVersionPrefKey, normalized);
  }

  static Future<Map<String, dynamic>?> _fetchLatestReleaseJson() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .getUrl(Uri.parse(defaultReleasesApiUrl))
          .timeout(const Duration(seconds: 5));
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'StikerKu-App');
      final response = await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<AppUpdateInfo?> checkForUpdate({
    String currentVersion = appCurrentVersion,
    bool respectDismissed = true,
    Future<Map<String, dynamic>?> Function()? fetchLatestReleaseOverride,
  }) async {
    final release = fetchLatestReleaseOverride != null
        ? await fetchLatestReleaseOverride()
        : await _fetchLatestReleaseJson();
    if (release == null) return null;

    final rawTag = release['tag_name']?.toString() ?? '';
    final latestNormalized = normalizeVersion(rawTag);
    if (latestNormalized.isEmpty ||
        !isNewerVersion(currentVersion, latestNormalized)) {
      return null;
    }

    if (respectDismissed) {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString(_dismissedVersionPrefKey);
      if (dismissed == latestNormalized) {
        return null;
      }
    }

    String downloadUrl =
        release['html_url']?.toString().trim() ?? defaultReleasesPageUrl;
    var isDirectApk = false;
    final rawAssets = release['assets'];
    if (rawAssets is List) {
      for (final asset in rawAssets) {
        if (asset is! Map) continue;
        final name = asset['name']?.toString().toLowerCase() ?? '';
        final url = asset['browser_download_url']?.toString().trim() ?? '';
        if (name.endsWith('.apk') && url.isNotEmpty) {
          downloadUrl = url;
          isDirectApk = true;
          break;
        }
      }
    }

    final title = (release['name']?.toString().trim().isNotEmpty ?? false)
        ? release['name'].toString().trim()
        : 'StikerKu v$latestNormalized';
    var notes = release['body']?.toString().trim() ?? '';
    if (notes.length > 360) {
      notes = '${notes.substring(0, 357).trimRight()}...';
    }

    return AppUpdateInfo(
      currentVersion: normalizeVersion(currentVersion),
      latestVersion: latestNormalized,
      releaseTitle: title,
      releaseNotes: notes,
      downloadUrl:
          downloadUrl.isEmpty ? defaultReleasesPageUrl : downloadUrl,
      isDirectApk: isDirectApk,
    );
  }
}
