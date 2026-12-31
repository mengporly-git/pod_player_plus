import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:universal_html/html.dart' as uni_html;

import '../../pod_player_plus.dart';
import '../utils/logger.dart';
import '../utils/video_apis.dart';
import '../utils/youtube_duration.dart';

part 'pod_base_controller.dart';
part 'pod_gestures_controller.dart';
part 'pod_ui_controller.dart';
part 'pod_video_controller.dart';
part 'pod_video_quality_controller.dart';

class PodGetXVideoController extends _PodGesturesController {
  ///main videoplayer controller
  VideoPlayerController? get videoCtr => _videoCtr;

  ///podVideoPlayer state notifier
  PodVideoState get podVideoState => _podVideoState;

  ///vimeo or general --video player type
  PodVideoPlayerType get videoPlayerType => _videoPlayerType;

  String get currentPaybackSpeed => _currentPaybackSpeed;

  ///
  Duration get videoDuration => _videoDuration;

  ///
  Duration get videoPosition => _videoPosition;

  bool controllerInitialized = false;
  late PodPlayerConfig podPlayerConfig;
  late PlayVideoFrom playVideoFrom;

  /// Uses the current YouTube video's thumbnail unless one was supplied.
  DecorationImage? get resolvedVideoThumbnail {
    if (videoThumbnail != null) return videoThumbnail;
    if (playVideoFrom.playerType != PodVideoPlayerType.youtube) return null;
    final source = playVideoFrom.dataSource;
    final url = source == null
        ? null
        : VideoApis.getYoutubeThumbnailUrl(source);
    if (url == null) return null;
    return DecorationImage(
      image: NetworkImage(url),
      fit: BoxFit.cover,
      // An unavailable thumbnail must not interrupt loading or playback.
      onError: (error, stackTrace) {},
    );
  }

  void config({
    required PlayVideoFrom playVideoFrom,
    required PodPlayerConfig playerConfig,
  }) {
    this.playVideoFrom = playVideoFrom;
    _videoPlayerType = playVideoFrom.playerType;
    podPlayerConfig = playerConfig;
    autoPlay = playerConfig.autoPlay;
    isLooping = playerConfig.isLooping;
    update();
  }

  ///*init
  Future<void> videoInit() async {
    ///
    // checkPlayerType();
    podLog(_videoPlayerType.toString());
    try {
      await _initializePlayer();
      await Future.wait([
        if (_videoCtr case final video? when !video.value.isInitialized)
          video.initialize(),
        if (_audioCtr case final audio? when !audio.value.isInitialized)
          audio.initialize(),
      ]);
      _correctYoutubePlaybackDuration(_videoCtr, _audioCtr);
      _videoDuration = _videoCtr?.value.duration ?? Duration.zero;
      await setLooping(isLooping);
      _videoCtr?.addListener(videoListener);
      addListenerId('podVideoState', podStateListner);

      checkAutoPlayVideo();
      controllerInitialized = true;
      update();

      update(['update-all']);
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 600))
            .then((_) => _isWebAutoPlayDone = true),
      );
    } catch (e) {
      podVideoStateChanger(PodVideoState.error);
      update(['errorState']);
      update(['update-all']);
      podLog('ERROR ON POD_PLAYER:  $e');
      rethrow;
    }
  }

  Future<void> _initializePlayer() async {
    switch (_videoPlayerType) {
      case PodVideoPlayerType.network:

        ///
        _videoCtr = VideoPlayerController.networkUrl(
          Uri.parse(playVideoFrom.dataSource!),
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          formatHint: playVideoFrom.formatHint,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
          httpHeaders: playVideoFrom.httpHeaders,
        );
        playingVideoUrl = playVideoFrom.dataSource;
      case PodVideoPlayerType.networkQualityUrls:
        final url = await getUrlFromVideoQualityUrls(
          qualityList: podPlayerConfig.videoQualityPriority,
          videoUrls: playVideoFrom.videoQualityUrls!,
        );

        ///
        _videoCtr = VideoPlayerController.networkUrl(
          Uri.parse(url),
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          formatHint: playVideoFrom.formatHint,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
          httpHeaders: playVideoFrom.httpHeaders,
        );
        _audioCtr = _createAudioController(_audioQualityUrl);
        playingVideoUrl = url;

      case PodVideoPlayerType.youtube:
        await _initializeYoutube();

      case PodVideoPlayerType.vimeo:
        await getQualityUrlsFromVimeoId(
          playVideoFrom.dataSource!,
          hash: playVideoFrom.hash,
        );
        final url = await getUrlFromVideoQualityUrls(
          qualityList: podPlayerConfig.videoQualityPriority,
          videoUrls: vimeoOrVideoUrls,
        );

        _videoCtr = VideoPlayerController.networkUrl(
          Uri.parse(url),
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          formatHint: playVideoFrom.formatHint,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
          httpHeaders: playVideoFrom.httpHeaders,
        );
        playingVideoUrl = url;

      case PodVideoPlayerType.asset:

        ///
        _videoCtr = VideoPlayerController.asset(
          playVideoFrom.dataSource!,
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          package: playVideoFrom.package,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
        );
        playingVideoUrl = playVideoFrom.dataSource;

      case PodVideoPlayerType.file:
        if (kIsWeb) {
          throw Exception('file doesnt support web');
        }

        ///
        _videoCtr = VideoPlayerController.file(
          playVideoFrom.file!,
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
        );

      case PodVideoPlayerType.vimeoPrivateVideos:
        await getQualityUrlsFromVimeoPrivateId(
          playVideoFrom.dataSource!,
          playVideoFrom.httpHeaders,
        );
        final url = await getUrlFromVideoQualityUrls(
          qualityList: podPlayerConfig.videoQualityPriority,
          videoUrls: vimeoOrVideoUrls,
        );

        _videoCtr = VideoPlayerController.networkUrl(
          Uri.parse(url),
          closedCaptionFile: playVideoFrom.closedCaptionFile,
          formatHint: playVideoFrom.formatHint,
          videoPlayerOptions: playVideoFrom.videoPlayerOptions,
          httpHeaders: playVideoFrom.httpHeaders,
        );
        playingVideoUrl = url;
    }
  }

  Future<void> _initializeYoutube() async {
    sortQualityVideoUrls(
      await getVideoQualityUrlsFromYoutube(
        playVideoFrom.dataSource!,
        playVideoFrom.live,
      ),
    );
    final candidates = _orderedQualities(podPlayerConfig.videoQualityPriority)
        .toList();
    Exception? lastError;
    for (final entry in candidates) {
      final video = VideoPlayerController.networkUrl(
        Uri.parse(entry.url),
        closedCaptionFile: playVideoFrom.closedCaptionFile,
        formatHint: playVideoFrom.formatHint,
        videoPlayerOptions: playVideoFrom.videoPlayerOptions,
        httpHeaders: playVideoFrom.httpHeaders,
      );
      final audio = _createAudioController(entry.audioUrl);
      try {
        await Future.wait([
          video.initialize(),
          if (audio != null) audio.initialize(),
        ]);
        _videoCtr = video;
        _audioCtr = audio;
        playingVideoUrl = _selectQuality(entry);
        return;
      } on Exception catch (error) {
        lastError = error;
        vimeoOrVideoUrls.remove(entry);
        await Future.wait([
          video.dispose(),
          if (audio != null) audio.dispose(),
        ]);
        podLog('YouTube ${entry.quality}p could not initialize');
      }
    }
    if (lastError != null) throw lastError;
    throw StateError('No playable YouTube video quality was found');
  }

  ///Listning on keyboard events
  void onKeyBoardEvents({
    required KeyEvent event,
    required BuildContext appContext,
    required String tag,
  }) {
    if (kIsWeb && event is KeyDownEvent) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.space) {
        togglePlayPauseVideo();
        return;
      }
      if (key == LogicalKeyboardKey.keyM) {
        unawaited(toggleMute());
        return;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        onLeftDoubleTap();
        return;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        onRightDoubleTap();
        return;
      }
      if (key == LogicalKeyboardKey.keyF) {
        toggleFullScreenOnWeb(appContext, tag);
      }
      if (key == LogicalKeyboardKey.escape) {
        if (isFullScreen) {
          uni_html.document.exitFullscreen();
          if (!isWebPopupOverlayOpen) {
            unawaited(disableFullScreen(appContext, tag));
          }
        }
      }

      return;
    }
  }

  void toggleFullScreenOnWeb(BuildContext context, String tag) {
    if (isFullScreen) {
      uni_html.document.exitFullscreen();
      if (!isWebPopupOverlayOpen) {
        unawaited(disableFullScreen(context, tag));
      }
    } else {
      // The web API returns a Future, while universal_html's VM stub is void.
      // ignore: discarded_futures
      uni_html.document.documentElement?.requestFullscreen();
      unawaited(enableFullScreen(tag));
    }
  }

  ///this func will listne to update id `_podVideoState`
  void podStateListner() {
    podLog(_podVideoState.toString());
    switch (_podVideoState) {
      case PodVideoState.playing:
        unawaited(playVideo(true));
      case PodVideoState.paused:
        unawaited(playVideo(false));
      case PodVideoState.loading:
        isShowOverlay(true);
      case PodVideoState.error:
        unawaited(playVideo(false));
    }
  }

  ///checkes wether video should be `autoplayed` initially
  void checkAutoPlayVideo() {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (autoPlay && (isVideoUiBinded ?? false)) {
        if (kIsWeb) await _videoCtr?.setVolume(0);
        podVideoStateChanger(PodVideoState.playing);
      } else {
        podVideoStateChanger(PodVideoState.paused);
      }
    });
  }

  Future<void> changeVideo({
    required PlayVideoFrom playVideoFrom,
    required PodPlayerConfig playerConfig,
  }) async {
    podVideoStateChanger(PodVideoState.paused);
    podVideoStateChanger(PodVideoState.loading);
    await disposePlaybackControllers();
    keyboardFocusWeb?.removeListener(keyboardListener);
    removeListenerId('podVideoState', podStateListner);
    _isWebAutoPlayDone = false;
    vimeoOrVideoUrls = [];
    _audioQualityUrl = null;
    config(playVideoFrom: playVideoFrom, playerConfig: playerConfig);
    keyboardFocusWeb?.requestFocus();
    keyboardFocusWeb?.addListener(keyboardListener);
    await videoInit();
  }
}
