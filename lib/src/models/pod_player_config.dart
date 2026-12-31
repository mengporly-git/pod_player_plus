class PodPlayerConfig {
  final bool autoPlay;
  final bool isLooping;
  final bool forcedVideoFocus;

  /// Initial video quality priority. The player tries the listed qualities in
  /// order, then falls back to the best remaining available quality.
  ///
  /// Defaults to `[1080, 720, 480, 360]`.
  final List<int> videoQualityPriority;

  const new({
    this.autoPlay = true,
    this.isLooping = false,
    this.forcedVideoFocus = false,
    this.videoQualityPriority = const [1080, 720, 480, 360],
  });

  PodPlayerConfig copyWith({
    bool? autoPlay,
    bool? isLooping,
    bool? forcedVideoFocus,
    List<int>? videoQualityPriority,
  }) {
    return PodPlayerConfig(
      autoPlay: autoPlay ?? this.autoPlay,
      isLooping: isLooping ?? this.isLooping,
      forcedVideoFocus: forcedVideoFocus ?? this.forcedVideoFocus,
      videoQualityPriority: videoQualityPriority ?? this.videoQualityPriority,
    );
  }
}
