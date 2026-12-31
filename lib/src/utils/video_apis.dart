import 'dart:convert';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/http.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/vimeo_models.dart';

String podErrorString(String val) {
  return '*\n------error------\n\n$val\n\n------end------\n*';
}

class VideoApis {
  static String? getYoutubeThumbnailUrl(String youtubeIdOrUrl) {
    final id = VideoId.parseVideoId(youtubeIdOrUrl.trim());
    return id == null ? null : ThumbnailSet(id).highResUrl;
  }

  // Upstream extractor client update: youtube_explode_dart PR #389.
  // This client needs the watch-page session supplied by getManifest.
  static const _youtubeVisionOsClient = YoutubeApiClient({
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'userAgent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/26.0 Safari/605.1.15',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

  static Future<Response> _makeRequestHash(String videoId, String? hash) {
    if (hash == null) {
      return http.get(
        Uri.parse('https://player.vimeo.com/video/$videoId/config'),
      );
    } else {
      return http.get(
        Uri.parse('https://player.vimeo.com/video/$videoId/config?h=$hash'),
      );
    }
  }

  static Future<List<VideoQalityUrls>?> getVimeoVideoQualityUrls(
    String videoId,
    String? hash,
  ) async {
    try {
      final response = await _makeRequestHash(videoId, hash);
      return parseVimeoConfigResponse(response);
    } catch (error) {
      if (error.toString().contains('XMLHttpRequest')) {
        log(
          podErrorString(
            '(INFO) To play vimeo video in WEB, Please enable CORS in your browser',
          ),
        );
      }
      debugPrint('===== VIMEO API ERROR: $error ==========');
      rethrow;
    }
  }

  @visibleForTesting
  static List<VideoQalityUrls> parseVimeoConfigResponse(Response response) {
    final responseJson = _decodeVimeoResponse(
      response,
      endpointName: 'player configuration',
    );
    final request = _asStringMap(responseJson['request']);
    final files = _asStringMap(request?['files']);
    if (files == null) {
      throw const VimeoApiException(
        message: 'Vimeo did not return playback files for this video.',
      );
    }

    final progressiveUrls = _parseVimeoProgressiveUrls(files['progressive']);
    if (progressiveUrls.isNotEmpty) {
      return progressiveUrls;
    }

    final fallbackUrl = _getVimeoAdaptiveFallback(files);
    if (fallbackUrl != null) {
      return [VideoQalityUrls(quality: 720, url: fallbackUrl)];
    }

    throw const VimeoApiException(
      message:
          'No compatible progressive, HLS, or DASH playback URL was returned.',
    );
  }

  static List<VideoQalityUrls> _parseVimeoProgressiveUrls(Object? rawUrls) {
    if (rawUrls is! List) return [];

    final urlsByQuality = <int, String>{};
    for (final rawUrl in rawUrls) {
      final item = _asStringMap(rawUrl);
      final url = item?['url'];
      final quality = _parseQuality(item?['quality']);
      if (url is String && url.isNotEmpty && quality != null) {
        urlsByQuality[quality] = url;
      }
    }

    return urlsByQuality.entries
        .map((entry) => VideoQalityUrls(quality: entry.key, url: entry.value))
        .toList()
      ..sort((a, b) => a.quality.compareTo(b.quality));
  }

  static String? _getVimeoAdaptiveFallback(Map<String, dynamic> files) {
    for (final formatName in const ['hls', 'dash']) {
      final format = _asStringMap(files[formatName]);
      final defaultCdn = format?['default_cdn'];
      final cdns = _asStringMap(format?['cdns']);
      final cdn = _asStringMap(cdns?[defaultCdn]);
      final url = cdn?['url'];
      if (url is String && url.isNotEmpty) return url;
    }
    return null;
  }

  static Future<List<VideoQalityUrls>?> getVimeoPrivateVideoQualityUrls(
    String videoId,
    Map<String, String> httpHeader,
  ) async {
    try {
      final response = await http.get(
        Uri.parse('https://api.vimeo.com/videos/$videoId'),
        headers: httpHeader,
      );
      final responseJson = _decodeVimeoResponse(
        response,
        endpointName: 'Vimeo API',
      );
      final jsonData = (responseJson['files'] as List<dynamic>?) ?? [];

      final List<VideoQalityUrls> list = [];
      for (int i = 0; i < jsonData.length; i++) {
        final String quality =
            (jsonData[i]['rendition'] as String?)?.split('p').first ?? '0';
        final int? number = int.tryParse(quality);
        if (number != null && number != 0) {
          list.add(
            VideoQalityUrls(
              quality: number,
              url: jsonData[i]['link'] as String,
            ),
          );
        }
      }
      return list;
    } catch (error) {
      if (error.toString().contains('XMLHttpRequest')) {
        log(
          podErrorString(
            '(INFO) To play vimeo video in WEB, Please enable CORS in your browser',
          ),
        );
      }
      debugPrint('===== VIMEO API ERROR: $error ==========');
      rethrow;
    }
  }

  static Map<String, dynamic> _decodeVimeoResponse(
    Response response, {
    required String endpointName,
  }) {
    final isSuccess = response.statusCode >= 200 && response.statusCode < 300;
    if (!isSuccess) {
      final blockedIp = response.headers['x-banned-ip'];
      final apiError = _tryDecodeJsonMap(response.body);
      final apiMessage =
          apiError?['developer_message'] ?? apiError?['error'] ?? '';
      final message = blockedIp == null
          ? '$endpointName request failed'
                '${apiMessage is String && apiMessage.isNotEmpty ? ': $apiMessage' : '.'}'
          : 'Vimeo blocked playback requests from this network IP '
                '($blockedIp). Try another network or use the authenticated '
                'Vimeo API.';
      throw VimeoApiException(
        message: message,
        statusCode: response.statusCode,
      );
    }

    final responseJson = _tryDecodeJsonMap(response.body);
    if (responseJson == null) {
      throw VimeoApiException(
        message:
            '$endpointName returned ${response.headers['content-type'] ?? 'a non-JSON response'} instead of JSON.',
        statusCode: response.statusCode,
      );
    }
    return responseJson;
  }

  static Map<String, dynamic>? _tryDecodeJsonMap(String body) {
    try {
      return _asStringMap(jsonDecode(body));
    } on FormatException {
      return null;
    }
  }

  static Map<String, dynamic>? _asStringMap(Object? value) {
    if (value is! Map) return null;
    return value.map((key, value) => MapEntry(key.toString(), value));
  }

  static int? _parseQuality(Object? value) {
    final match = RegExp(r'\d+').firstMatch(value?.toString() ?? '');
    return match == null ? null : int.tryParse(match.group(0)!);
  }

  static Future<List<VideoQalityUrls>?> getYoutubeVideoQualityUrls(
    String youtubeIdOrUrl,
    bool live,
  ) async {
    final yt = YoutubeExplode();
    final playbackClient = http.Client();
    final checks = <String, Future<bool>>{};
    Future<bool> canPlay(String url) => checks.putIfAbsent(
      url,
      () => validateYoutubeStream(url, playbackClient),
    );
    try {
      final urls = <VideoQalityUrls>[];
      if (live) {
        final url = await yt.videos.streamsClient.getHttpLiveStreamUrl(
          VideoId(youtubeIdOrUrl),
        );
        urls.add(VideoQalityUrls(quality: 360, url: url));
      } else {
        urls.addAll(
          await loadYoutubeQualityUrls(
            (clients) => yt.videos.streamsClient.getManifest(
              VideoId(youtubeIdOrUrl),
              ytClients: clients,
            ),
            isPlayable: (quality) async {
              if (quality.audioUrl != null &&
                  !await canPlay(quality.audioUrl!)) {
                return false;
              }
              return await canPlay(quality.url);
            },
          ),
        );
      }
      return urls;
    } catch (error) {
      if (error.toString().contains('XMLHttpRequest')) {
        log(
          podErrorString(
            '(INFO) To play youtube video in WEB, Please enable CORS in your browser',
          ),
        );
      }
      debugPrint('===== YOUTUBE API ERROR: $error ==========');
      rethrow;
    } finally {
      playbackClient.close();
      yt.close();
    }
  }

  /// Checks both native loading and a range beyond YouTube's preview bytes.
  @visibleForTesting
  static Future<bool> validateYoutubeStream(
    String url,
    http.Client client,
  ) async {
    final uri = Uri.parse(url);
    final length = int.tryParse(uri.queryParameters['clen'] ?? '');
    final probes = <String?>[
      null,
      if (length != null && length > 0)
        'bytes=${length > 1024 ? length - 1024 : 0}-${length - 1}',
    ];
    try {
      for (final range in probes) {
        final request = http.Request('GET', uri);
        if (range != null) request.headers['Range'] = range;
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 12));
        final isSuccess =
            response.statusCode == 200 || response.statusCode == 206;
        await response.stream
            .take(1)
            .drain<void>()
            .timeout(const Duration(seconds: 12));
        if (!isSuccess) return false;
      }
      return true;
    } on Exception {
      return false;
    }
  }

  /// Resolves playable qualities without discarding adaptive fallback streams.
  @visibleForTesting
  static Future<List<VideoQalityUrls>> loadYoutubeQualityUrls(
    Future<StreamManifest> Function(List<YoutubeApiClient>? clients)
    loadManifest, {
    Future<bool> Function(VideoQalityUrls quality)? isPlayable,
  }) async {
    Future<List<VideoQalityUrls>> playable(List<VideoQalityUrls> urls) async {
      final byQuality = <int, List<VideoQalityUrls>>{};
      for (final url in urls) {
        (byQuality[url.quality] ??= []).add(url);
      }
      final results = await Future.wait(
        byQuality.values.map((variants) async {
          for (final url in variants) {
            if (isPlayable == null || await isPlayable(url)) return url;
          }
          return null;
        }),
      );
      return results.nonNulls.toList();
    }

    List<VideoQalityUrls> candidates(StreamManifest manifest) => [
      // Prefer audio and video in one stream at the same resolution.
      ..._getMuxedYoutubeQualityUrls(manifest),
      if (_supportsAdaptiveYoutubePlayback)
        ..._getAdaptiveYoutubeQualityUrls(manifest),
    ];

    var primaryMuxed = <VideoQalityUrls>[];
    if (_supportsAdaptiveYoutubePlayback) {
      try {
        final manifest = await loadManifest(const [_youtubeVisionOsClient]);
        final urls = await playable(candidates(manifest));
        if (urls.any((entry) => entry.audioUrl != null)) return urls;
        primaryMuxed = urls;
      } on Object catch (error) {
        debugPrint('Primary YouTube manifest failed: ${error.runtimeType}');
      }
    }

    try {
      final urls = await playable(candidates(await loadManifest(null)));
      return urls.isEmpty ? primaryMuxed : urls;
    } on Object {
      if (primaryMuxed.isNotEmpty) return primaryMuxed;
      rethrow;
    }
  }

  static bool get _supportsAdaptiveYoutubePlayback =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static List<VideoQalityUrls> _getAdaptiveYoutubeQualityUrls(
    StreamManifest manifest,
  ) {
    final videoStreams =
        manifest.videoOnly
            .where((stream) => _videoCodecPreference(stream) != null)
            .toList()
          ..sort((a, b) {
            final codec = _videoCodecPreference(a)!
                .compareTo(_videoCodecPreference(b)!);
            if (codec != 0) return codec;
            final fps = b.framerate.compareTo(a.framerate);
            return fps == 0 ? b.bitrate.compareTo(a.bitrate) : fps;
          });
    final audioStreams =
        manifest.audioOnly
            .where((stream) => stream.audioCodec.startsWith('mp4a'))
            .toList()
          ..sort((a, b) => b.bitrate.compareTo(a.bitrate));

    return [
      for (final stream in videoStreams)
        if (_parseYoutubeQuality(stream.qualityLabel) case final quality?)
          for (final audio in audioStreams)
            VideoQalityUrls(
              quality: quality,
              url: stream.url.toString(),
              audioUrl: audio.url.toString(),
            ),
    ];
  }

  static int? _videoCodecPreference(VideoOnlyStreamInfo stream) {
    final codec = stream.videoCodec.toLowerCase();
    final mp4 = stream.container == StreamContainer.mp4;
    if (mp4 && codec.startsWith('avc')) return 0;
    if (mp4 && (codec.startsWith('hvc1') || codec.startsWith('hev1'))) return 1;
    if (defaultTargetPlatform == TargetPlatform.android &&
        (mp4 || stream.container == StreamContainer.webM) &&
        (codec.startsWith('vp9') || codec.startsWith('vp09'))) {
      return 2;
    }
    // Some Apple devices can play AV1 in MP4. The player can fall back to a
    // lower quality when the native decoder cannot initialize that stream.
    if (mp4 && codec.startsWith('av01')) return 3;
    return null;
  }

  static List<VideoQalityUrls> _getMuxedYoutubeQualityUrls(
    StreamManifest manifest,
  ) {
    final urlsByQuality = <int, MuxedStreamInfo>{};
    for (final stream in manifest.muxed) {
      if (!stream.videoCodec.contains('avc')) continue;
      final quality = _parseYoutubeQuality(stream.qualityLabel);
      if (quality == null) continue;

      final existing = urlsByQuality[quality];
      if (existing == null || stream.bitrate.compareTo(existing.bitrate) > 0) {
        urlsByQuality[quality] = stream;
      }
    }

    return urlsByQuality.entries
        .map(
          (entry) => VideoQalityUrls(
            quality: entry.key,
            url: entry.value.url.toString(),
          ),
        )
        .toList();
  }

  static int? _parseYoutubeQuality(String qualityLabel) {
    final match = RegExp(r'\d+').firstMatch(qualityLabel);
    return match == null ? null : int.tryParse(match.group(0)!);
  }
}
