part of 'pod_getx_video_controller.dart';

class _PodVideoQualityController extends _PodVideoController {
  ///
  int? vimeoPlayingVideoQuality;

  ///vimeo all quality urls
  List<VideoQalityUrls> vimeoOrVideoUrls = [];
  VideoPlayerController? _switchingQualityOf;
  String? _audioQualityUrl;

  ///invokes callback from external controller
  VoidCallback? onVimeoVideoQualityChanged;

  ///*vimeo player configs
  ///
  ///get all  `quality urls`
  Future<void> getQualityUrlsFromVimeoId(String videoId, {String? hash}) async {
    try {
      podVideoStateChanger(PodVideoState.loading);
      final vimeoVideoUrls = await VideoApis.getVimeoVideoQualityUrls(
        videoId,
        hash,
      );

      ///
      vimeoOrVideoUrls = vimeoVideoUrls ?? [];
    } catch (e) {
      rethrow;
    }
  }

  Future<void> getQualityUrlsFromVimeoPrivateId(
    String videoId,
    Map<String, String> httpHeader,
  ) async {
    try {
      podVideoStateChanger(PodVideoState.loading);
      final vimeoVideoUrls = await VideoApis.getVimeoPrivateVideoQualityUrls(
        videoId,
        httpHeader,
      );

      ///
      vimeoOrVideoUrls = vimeoVideoUrls ?? [];
    } catch (e) {
      rethrow;
    }
  }

  void sortQualityVideoUrls(List<VideoQalityUrls>? urls) {
    vimeoOrVideoUrls = [
      for (final entry in urls ?? const <VideoQalityUrls>[])
        if (entry.quality != 240 && (!kIsWeb || entry.quality != 144)) entry,
    ]..sort((a, b) => a.quality.compareTo(b.quality));
  }

  Iterable<VideoQalityUrls> _orderedQualities(List<int> priority) sync* {
    for (final quality in priority.toSet()) {
      for (final entry in vimeoOrVideoUrls) {
        if (entry.quality == quality) yield entry;
      }
    }
    yield* vimeoOrVideoUrls.reversed.where(
      (entry) => !priority.contains(entry.quality),
    );
  }

  String _selectQuality(VideoQalityUrls entry) {
    _audioQualityUrl = entry.audioUrl;
    vimeoPlayingVideoQuality = entry.quality;
    return entry.url;
  }

  ///get vimeo quality `ex: 1080p` url
  VideoQalityUrls getQualityUrl(int quality) {
    return vimeoOrVideoUrls.firstWhere(
      (element) => element.quality == quality,
      orElse: () => vimeoOrVideoUrls.first,
    );
  }

  Future<String> getUrlFromVideoQualityUrls({
    required List<int> qualityList,
    required List<VideoQalityUrls> videoUrls,
  }) async {
    sortQualityVideoUrls(videoUrls);
    if (vimeoOrVideoUrls.isEmpty) {
      throw Exception('videoQuality cannot be empty');
    }

    return _selectQuality(_orderedQualities(qualityList).first);
  }

  Future<List<VideoQalityUrls>> getVideoQualityUrlsFromYoutube(
    String youtubeIdOrUrl,
    bool live,
  ) async {
    return await VideoApis.getYoutubeVideoQualityUrls(youtubeIdOrUrl, live) ??
        [];
  }

  Future<void> changeVideoQuality(int? quality) async {
    final oldVideo = _videoCtr;
    if (oldVideo == null ||
        identical(_switchingQualityOf, oldVideo) ||
        vimeoPlayingVideoQuality == quality) {
      return;
    }
    final selected = vimeoOrVideoUrls.firstWhere(
      (entry) => entry.quality == quality,
    );
    _switchingQualityOf = oldVideo;
    final oldAudio = _audioCtr;
    final reuseAudio =
        oldAudio != null && oldAudio.dataSource == selected.audioUrl;
    final nextVideo = VideoPlayerController.networkUrl(
      Uri.parse(selected.url),
      closedCaptionFile: oldVideo.closedCaptionFile,
      formatHint: oldVideo.formatHint,
      videoPlayerOptions: oldVideo.videoPlayerOptions,
      httpHeaders: oldVideo.httpHeaders,
    );
    final nextAudio = reuseAudio
        ? oldAudio
        : _createAudioController(selected.audioUrl);
    var committed = false;
    var pausedForSwitch = false;
    try {
      await Future.wait([
        nextVideo.initialize(),
        if (!reuseAudio && nextAudio != null) nextAudio.initialize(),
      ]);
      if (!identical(oldVideo, _videoCtr)) return;

      final corrected =
          _videoPlayerType == PodVideoPlayerType.youtube &&
          correctYoutubeDuration(nextVideo);
      if (_videoPlayerType == PodVideoPlayerType.youtube &&
          !reuseAudio &&
          nextAudio != null) {
        correctYoutubeDuration(nextAudio);
      }
      await Future.wait([
        nextVideo.setLooping(isLooping && !corrected && nextAudio == null),
        nextVideo.setVolume(oldVideo.value.volume),
        nextVideo.setPlaybackSpeed(_playbackSpeedValue),
        if (!reuseAudio && nextAudio != null) ...[
          nextAudio.setVolume(oldVideo.value.volume),
          nextAudio.setPlaybackSpeed(_playbackSpeedValue),
        ],
      ]);
      if (!identical(oldVideo, _videoCtr)) return;

      pausedForSwitch = true;
      await _pausePlaybackControllers();
      if (!identical(oldVideo, _videoCtr)) return;
      final position = oldVideo.value.position;
      await Future.wait([
        nextVideo.seekTo(position),
        if (!reuseAudio && nextAudio != null) nextAudio.seekTo(position),
      ]);
      if (!identical(oldVideo, _videoCtr)) return;

      oldVideo.removeListener(videoListener);
      _videoCtr = nextVideo..addListener(videoListener);
      _audioCtr = nextAudio;
      _hasDurationCorrection = corrected;
      _videoDuration = nextVideo.value.duration;
      playingVideoUrl = _selectQuality(selected);
      committed = true;
      _listneToVideoPosition();
      if (_podVideoState == PodVideoState.playing) {
        await _playPlaybackControllers();
      }
      onVimeoVideoQualityChanged?.call();
      update();
      update(['update-all']);
    } finally {
      if (identical(_switchingQualityOf, oldVideo)) _switchingQualityOf = null;
      if (committed) {
        await Future.wait([
          oldVideo.dispose(),
          if (!reuseAudio && oldAudio != null) oldAudio.dispose(),
        ]);
      } else {
        await Future.wait([
          nextVideo.dispose(),
          if (!reuseAudio && nextAudio != null) nextAudio.dispose(),
        ]);
        if (pausedForSwitch &&
            identical(oldVideo, _videoCtr) &&
            _podVideoState == PodVideoState.playing) {
          await _playPlaybackControllers();
        }
      }
    }
  }
}
