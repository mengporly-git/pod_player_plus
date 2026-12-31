part of 'pod_getx_video_controller.dart';

class _PodVideoController extends _PodUiController {
  bool _hasDurationCorrection = false;
  bool _isFinishingPlayback = false;
  int _pendingSeeks = 0;
  int _audioStallSamples = 0;
  int _audioDriftSamples = 0;
  bool _isSynchronizingAudio = false;
  bool _audioPausedForVideo = false;

  bool get _usesManualLooping => _hasDurationCorrection || _audioCtr != null;

  void _correctYoutubePlaybackDuration(
    VideoPlayerController? video,
    VideoPlayerController? audio,
  ) {
    _hasDurationCorrection = false;
    if (_videoPlayerType != PodVideoPlayerType.youtube) return;
    if (video != null) {
      _hasDurationCorrection = correctYoutubeDuration(video);
    }
    if (audio != null) correctYoutubeDuration(audio);
  }

  @override
  Future<void> videoListener() async {
    await super.videoListener();
    final video = _videoCtr;
    if (_isFinishingPlayback ||
        _pendingSeeks != 0 ||
        _podVideoState != PodVideoState.playing ||
        video == null ||
        !video.value.isInitialized ||
        video.value.duration <= Duration.zero ||
        (isLooping && !_usesManualLooping)) {
      return;
    }

    final value = video.value;
    final remaining = value.duration - value.position;
    // AVFoundation can stall on the final frame while buffering the empty
    // tail. Only accept that frame when the actual content is fully buffered.
    final atCorrectedEnd =
        _hasDurationCorrection &&
        remaining <= const Duration(milliseconds: 100) &&
        (remaining <= Duration.zero ||
            (value.isBuffering &&
                value.buffered.any(
                  (range) =>
                      range.start <= value.position &&
                      range.end >= value.duration,
                )));
    // Wait until video_player has applied its own seek to the last frame.
    // A completion event can arrive before that seek finishes.
    if (!(value.isCompleted && remaining <= Duration.zero) && !atCorrectedEnd) {
      return;
    }

    // The native asset may contain an empty tail after the actual content.
    // Stop or loop both tracks at the corrected end instead of waiting for it.
    _isFinishingPlayback = true;
    try {
      await _pausePlaybackControllers();
      if (!identical(video, _videoCtr)) return;
      await _seekPlaybackControllers(Duration.zero);
      if (!identical(video, _videoCtr)) return;
      if (isLooping && _podVideoState == PodVideoState.playing) {
        await _playPlaybackControllers();
      } else if (_podVideoState == PodVideoState.playing) {
        video.value = video.value.copyWith(
          isCompleted: true,
          isBuffering: false,
        );
        podVideoStateChanger(PodVideoState.paused);
      }
    } on Exception catch (error) {
      podLog('Unable to reset playback: ${error.runtimeType}');
      if (identical(video, _videoCtr)) {
        podVideoStateChanger(PodVideoState.paused);
      }
    } finally {
      _isFinishingPlayback = false;
    }
  }

  Timer? showOverlayTimer;
  Timer? showOverlayTimer1;

  bool isOverlayVisible = true;
  bool isLooping = false;
  bool isFullScreen = false;
  bool isvideoPlaying = false;

  List<String> videoPlaybackSpeeds = [
    '0.25x',
    '0.5x',
    '0.75x',
    '1x',
    '1.25x',
    '1.5x',
    '1.75x',
    '2x',
  ];

  ///

  ///*seek video
  /// Seek video to a duration.
  Future<void> seekTo(Duration moment) async {
    final video = _videoCtr;
    final wasPlaying = _videoCtr?.value.isPlaying ?? false;
    _pendingSeeks++;
    try {
      await _pausePlaybackControllers();
      if (!identical(video, _videoCtr)) return;
      await _seekPlaybackControllers(moment);
      if (wasPlaying &&
          identical(video, _videoCtr) &&
          _podVideoState == PodVideoState.playing) {
        await _playPlaybackControllers();
      }
    } finally {
      _pendingSeeks--;
    }
  }

  /// Seek video forward by the duration.
  Future<void> seekForward(Duration videoSeekDuration) async {
    await seekTo(_videoCtr!.value.position + videoSeekDuration);
  }

  /// Seek video backward by the duration.
  Future<void> seekBackward(Duration videoSeekDuration) async {
    await seekTo(_videoCtr!.value.position - videoSeekDuration);
  }

  ///mute
  /// Toggle mute.
  Future<void> toggleMute() async {
    isMute = !isMute;
    if (isMute) {
      await mute();
    } else {
      await unMute();
    }
  }

  Future<void> mute() async {
    await setVolume(0);
    update(['volume']);
    update(['update-all']);
  }

  Future<void> unMute() async {
    await setVolume(1);
    update(['volume']);
    update(['update-all']);
  }

  // Set volume between 0.0 - 1.0,
  /// 0.0 is mute and 1.0 max volume.
  Future<void> setVolume(double volume) async {
    await Future.wait([
      if (_videoCtr != null) _videoCtr!.setVolume(volume),
      if (_audioCtr != null) _audioCtr!.setVolume(volume),
    ]);
    if (volume <= 0) {
      isMute = true;
    } else {
      isMute = false;
    }
    update(['volume']);
    update(['update-all']);
  }

  ///*controll play pause
  Future<void> playVideo(bool val) async {
    isvideoPlaying = val;
    if (isvideoPlaying) {
      isShowOverlay(true);
      await _playPlaybackControllers();
      if (_podVideoState == PodVideoState.playing) {
        isShowOverlay(false, delay: const Duration(seconds: 1));
      }
    } else {
      isShowOverlay(true);
      await _pausePlaybackControllers();
    }
  }

  ///toogle play pause
  void togglePlayPauseVideo() {
    isvideoPlaying = !isvideoPlaying;
    podVideoStateChanger(
      isvideoPlaying ? PodVideoState.playing : PodVideoState.paused,
    );
  }

  ///toogle video player controls
  void isShowOverlay(bool val, {Duration? delay}) {
    showOverlayTimer1?.cancel();
    showOverlayTimer1 = Timer(delay ?? Duration.zero, () {
      if (isOverlayVisible != val) {
        isOverlayVisible = val;
        update(['overlay']);
        update(['update-all']);
      }
    });
  }

  ///overlay above video contrller
  void toggleVideoOverlay() {
    if (!isOverlayVisible) {
      isOverlayVisible = true;
      update(['overlay']);
      update(['update-all']);
      return;
    }
    if (isOverlayVisible) {
      isOverlayVisible = false;
      update(['overlay']);
      update(['update-all']);
      showOverlayTimer?.cancel();
      showOverlayTimer = Timer(const Duration(seconds: 3), () {
        if (isOverlayVisible) {
          isOverlayVisible = false;
          update(['overlay']);
          update(['update-all']);
        }
      });
    }
  }

  Future<void> setVideoPlayBack(String speed) async {
    _currentPaybackSpeed = speed;
    await Future.wait([
      if (_videoCtr != null) _videoCtr!.setPlaybackSpeed(_playbackSpeedValue),
      if (_audioCtr != null) _audioCtr!.setPlaybackSpeed(_playbackSpeedValue),
    ]);
  }

  double get _playbackSpeedValue => _currentPaybackSpeed == 'Normal'
      ? 1
      : double.parse(_currentPaybackSpeed.split('x').first);

  Future<void> setLooping(bool isLooped) async {
    isLooping = isLooped;
    await Future.wait([
      if (_videoCtr != null)
        _videoCtr!.setLooping(isLooping && !_usesManualLooping),
      if (_audioCtr != null) _audioCtr!.setLooping(false),
    ]);
  }

  Future<void> toggleLooping() async {
    await setLooping(!isLooping);
    update();
    update(['update-all']);
  }

  VideoPlayerController? _createAudioController(String? audioUrl) {
    if (audioUrl == null) return null;
    return VideoPlayerController.networkUrl(
      Uri.parse(audioUrl),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
  }

  Future<void> _playPlaybackControllers() async {
    final videoController = _videoCtr;
    if (videoController == null) return;

    if (videoController.value.isInitialized &&
        videoController.value.position >= videoController.value.duration) {
      _pendingSeeks++;
      try {
        await _seekPlaybackControllers(Duration.zero);
      } finally {
        _pendingSeeks--;
      }
      if (!identical(videoController, _videoCtr) ||
          _podVideoState != PodVideoState.playing) {
        return;
      }
    }

    final audioController = _audioCtr;
    if (audioController != null) {
      final drift =
          audioController.value.position - videoController.value.position;
      if (drift.abs() > const Duration(milliseconds: 250)) {
        await audioController.seekTo(videoController.value.position);
      }
    }

    await Future.wait([
      videoController.play(),
      if (audioController != null) audioController.play(),
    ]);
    if (audioController != null &&
        identical(videoController, _videoCtr) &&
        _podVideoState == PodVideoState.playing) {
      _startAudioSynchronization();
    }
  }

  Future<void> _pausePlaybackControllers() async {
    _stopAudioSynchronization();
    await Future.wait([
      if (_audioCtr != null) _audioCtr!.pause(),
      if (_videoCtr != null) _videoCtr!.pause(),
    ]);
  }

  Future<void> _seekPlaybackControllers(Duration position) async {
    final videoController = _videoCtr;
    if (videoController == null) return;
    final bounded = position < Duration.zero
        ? Duration.zero
        : position > videoController.value.duration
        ? videoController.value.duration
        : position;
    await Future.wait([
      videoController.seekTo(bounded),
      if (_audioCtr case final audio?) audio.seekTo(bounded),
    ]);
  }

  void _startAudioSynchronization() {
    _audioSyncTimer?.cancel();
    _audioSyncTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_synchronizeAudio()),
    );
  }

  void _stopAudioSynchronization() {
    _audioSyncTimer?.cancel();
    _audioSyncTimer = null;
    _audioStallSamples = 0;
    _audioDriftSamples = 0;
    _audioPausedForVideo = false;
  }

  Future<void> _synchronizeAudio() async {
    final syncTimer = _audioSyncTimer;
    if (_isSynchronizingAudio || syncTimer == null) return;

    final videoController = _videoCtr;
    final audioController = _audioCtr;
    if (videoController == null ||
        audioController == null ||
        !videoController.value.isInitialized ||
        !audioController.value.isInitialized) {
      return;
    }

    _isSynchronizingAudio = true;
    try {
      final video = videoController.value;
      final audio = audioController.value;
      if (!video.isPlaying || video.isBuffering) {
        _audioDriftSamples = 0;
        // A single buffering update can be a brief decoder or network hiccup.
        if (++_audioStallSamples >= 2 && audio.isPlaying) {
          _audioPausedForVideo = true;
          await audioController.pause();
        }
        return;
      }

      _audioStallSamples = 0;
      if (audio.isBuffering && !_audioPausedForVideo) {
        _audioDriftSamples = 0;
        return;
      }
      if (!audio.isPlaying) {
        if (audio.isCompleted && !_audioPausedForVideo) return;
        await audioController.seekTo(video.position);
        if (!identical(_audioCtr, audioController) ||
            !identical(syncTimer, _audioSyncTimer) ||
            !videoController.value.isPlaying) {
          return;
        }
        await audioController.play();
        _audioPausedForVideo = false;
        return;
      }

      final drift = (audio.position - video.position).abs();
      if (drift <= const Duration(milliseconds: 550)) {
        _audioDriftSamples = 0;
      } else if (++_audioDriftSamples >= 3) {
        // Ignore stale position samples and persistent buffering; a seek
        // interrupts audible playback, so only correct sustained drift.
        _audioDriftSamples = 0;
        await audioController.seekTo(video.position);
      }
    } on Exception catch (error) {
      podLog('Audio sync interrupted: ${error.runtimeType}');
    } finally {
      _isSynchronizingAudio = false;
    }
  }

  Future<void> disposePlaybackControllers() async {
    _stopAudioSynchronization();
    final videoController = _videoCtr;
    final audioController = _audioCtr;
    videoController?.removeListener(videoListener);
    _videoCtr = null;
    _audioCtr = null;
    await Future.wait([
      if (videoController != null) videoController.dispose(),
      if (audioController != null) audioController.dispose(),
    ]);
  }

  Future<void> enableFullScreen(String tag) async {
    podLog('-full-screen-enable-entred');
    if (!isFullScreen) {
      if (onToggleFullScreen != null) {
        await onToggleFullScreen!(true);
      } else {
        await Future.wait([
          SystemChrome.setPreferredOrientations([
            if (!kIsWeb) DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]),
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
        ]);
      }

      _enableFullScreenView(tag);
      isFullScreen = true;
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        update(['full-screen']);
        update(['update-all']);
      });
    }
  }

  Future<void> disableFullScreen(
    BuildContext context,
    String tag, {
    bool enablePop = true,
  }) async {
    podLog('-full-screen-disable-entred');
    if (isFullScreen) {
      if (onToggleFullScreen != null) {
        await onToggleFullScreen!(false);
      } else {
        await Future.wait([
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ]),
          if (!(defaultTargetPlatform == TargetPlatform.iOS)) ...[
            SystemChrome.setPreferredOrientations(DeviceOrientation.values),
            SystemChrome.setEnabledSystemUIMode(
              SystemUiMode.manual,
              overlays: SystemUiOverlay.values,
            ),
          ],
        ]);
      }

      if (enablePop) _exitFullScreenView(context, tag);
      isFullScreen = false;
      update(['full-screen']);
      update(['update-all']);
    }
  }

  void _exitFullScreenView(BuildContext context, String tag) {
    podLog('popped-full-screen');
    Navigator.of(fullScreenContext).pop();
  }

  void _enableFullScreenView(String tag) {
    if (!isFullScreen) {
      podLog('full-screen-enabled');

      Navigator.push(
        mainContext,
        PageRouteBuilder<dynamic>(
          fullscreenDialog: true,
          pageBuilder: (context, _, _) => FullScreenView(tag: tag),
          reverseTransitionDuration: const Duration(milliseconds: 400),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    }
  }

  /// Calculates video `position` or `duration`
  String calculateVideoDuration(Duration duration) {
    final totalHour = duration.inHours == 0 ? '' : '${duration.inHours}:';
    final totalMinute = duration.toString().split(':')[1];
    final totalSeconds = (duration - Duration(minutes: duration.inMinutes))
        .inSeconds
        .toString()
        .padLeft(2, '0');
    final String videoLength = '$totalHour$totalMinute:$totalSeconds';
    return videoLength;
  }
}
