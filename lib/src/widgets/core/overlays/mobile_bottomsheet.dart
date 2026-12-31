part of 'package:pod_player_plus/src/pod_player.dart';

enum _SettingsPage { main, quality, speed }

class _MobileBottomSheet extends StatefulWidget {
  final String tag;
  final Animation<double> routeAnimation;

  const new({required this.tag, required this.routeAnimation});

  @override
  State<_MobileBottomSheet> createState() => _MobileBottomSheetState();
}

class _MobileBottomSheetState extends State<_MobileBottomSheet> {
  _SettingsPage _page = _SettingsPage.main;
  int? _pendingQuality;
  bool _qualityFailed = false;

  static final ThemeData _theme = ThemeData.light().copyWith(
    colorScheme: const ColorScheme.light(
      primary: Color(0xffc90000),
      onSurfaceVariant: Color(0xff545454),
    ),
    listTileTheme: const ListTileThemeData(
      dense: true,
      minTileHeight: 48,
      minVerticalPadding: 4,
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      contentPadding: EdgeInsets.symmetric(horizontal: 12),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pageDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return SafeArea(
      child: ClipRect(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SlideTransition(
            position: widget.routeAnimation.drive(
              Tween(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).chain(CurveTween(curve: Curves.easeOutCubic)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  maxHeight: MediaQuery.sizeOf(context).height * .8,
                ),
                child: Theme(
                  data: _theme,
                  child: Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xffe5e5e5)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: GetBuilder<PodGetXVideoController>(
                      tag: widget.tag,
                      builder: (player) => AnimatedSize(
                        duration: pageDuration,
                        curve: Curves.easeInOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: pageDuration,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: _buildPageTransition,
                          layoutBuilder: _layoutPages,
                          child: _buildMenu(player),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageTransition(Widget page, Animation<double> animation) {
    final isMainPage = page.key == const ValueKey(_SettingsPage.main);
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        textDirection: Directionality.of(context),
        position: animation.drive(
          Tween(begin: Offset(isMainPage ? -.04 : .04, 0), end: Offset.zero),
        ),
        child: page,
      ),
    );
  }

  static Widget _layoutPages(Widget? current, List<Widget> outgoing) {
    // The incoming page sets the target height while the old page fades out.
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        for (final page in outgoing)
          Positioned.fill(
            child: ExcludeFocus(
              child: ExcludeSemantics(child: IgnorePointer(child: page)),
            ),
          ),
        ?current,
      ],
    );
  }

  Widget _buildMenu(PodGetXVideoController player) {
    final labels = player.podPlayerLabels;
    final title = switch (_page) {
      _SettingsPage.main => labels.settings,
      _SettingsPage.quality => labels.quality,
      _SettingsPage.speed => labels.playbackSpeed,
    };
    final smallerPage = _page != _SettingsPage.main;
    final localizations = MaterialLocalizations.of(context);

    return Column(
      key: ValueKey(_page),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 6, end: 4),
          child: Row(
            children: [
              if (smallerPage)
                IconButton(
                  tooltip: localizations.backButtonTooltip,
                  onPressed: _pendingQuality != null
                      ? null
                      : () => setState(() => _page = _SettingsPage.main),
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                )
              else
                const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
              ),
              IconButton(
                tooltip: localizations.closeButtonTooltip,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(6, 3, 6, 6),
            child: Column(
              children: switch (_page) {
                _SettingsPage.main => [
                  if (player.vimeoOrVideoUrls.isNotEmpty)
                    _setting(
                      labels.quality,
                      player.vimeoPlayingVideoQuality == null
                          ? ''
                          : '${player.vimeoPlayingVideoQuality}p',
                      Icons.tune_rounded,
                      () => setState(() {
                        _qualityFailed = false;
                        _page = _SettingsPage.quality;
                      }),
                    ),
                  _setting(
                    labels.playbackSpeed,
                    player.currentPaybackSpeed,
                    Icons.speed_rounded,
                    () => setState(() => _page = _SettingsPage.speed),
                  ),
                  _setting(
                    labels.loopVideo,
                    player.isLooping
                        ? labels.optionEnabled
                        : labels.optionDisabled,
                    Icons.repeat_rounded,
                    () {
                      Navigator.of(context).pop();
                      unawaited(player.toggleLooping());
                    },
                    subsidiary: false,
                  ),
                ],
                _SettingsPage.quality => [
                  if (_qualityFailed)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        labels.qualityUnavailable,
                        style: TextStyle(color: _theme.colorScheme.error),
                      ),
                    ),
                  for (final entry in player.vimeoOrVideoUrls.reversed)
                    _option(
                      '${entry.quality}p',
                      detail: _qualityName(entry.quality),
                      selected:
                          entry.quality == player.vimeoPlayingVideoQuality,
                      loading: entry.quality == _pendingQuality,
                      onTap: _pendingQuality == null
                          ? () => _selectQuality(player, entry.quality)
                          : null,
                    ),
                ],
                _SettingsPage.speed => [
                  for (final speed in player.videoPlaybackSpeeds)
                    _option(
                      speed,
                      selected: speed == player.currentPaybackSpeed,
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(player.setVideoPlayBack(speed));
                      },
                    ),
                ],
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _selectQuality(
    PodGetXVideoController player,
    int quality,
  ) async {
    setState(() {
      _pendingQuality = quality;
      _qualityFailed = false;
    });
    try {
      await player.changeVideoQuality(quality);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } on Exception catch (error) {
      podLog('Unable to change video quality: ${error.runtimeType}');
      if (mounted) setState(() => _qualityFailed = true);
    } finally {
      if (mounted) setState(() => _pendingQuality = null);
    }
  }

  Widget _setting(
    String title,
    String value,
    IconData icon,
    VoidCallback onTap, {
    bool subsidiary = true,
  }) {
    return ListTile(
      leading: Icon(icon, size: 20, color: _theme.colorScheme.onSurfaceVariant),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(color: _theme.colorScheme.onSurfaceVariant),
          ),
          if (subsidiary) const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
      onTap: onTap,
    );
  }

  Widget _option(
    String title, {
    required bool selected,
    required VoidCallback? onTap,
    String? detail,
    bool loading = false,
  }) {
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      title: detail == null
          ? Text(title)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title),
                const SizedBox(width: 4),
                Text(
                  detail,
                  style: TextStyle(
                    color: _theme.colorScheme.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
      selected: selected,
      selectedColor: _theme.colorScheme.onSurface,
      selectedTileColor: const Color(0xfffff1f1),
      trailing: loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : selected
          ? Icon(
              Icons.check_rounded,
              size: 18,
              color: _theme.colorScheme.primary,
            )
          : null,
      onTap: onTap,
    );
  }

  String? _qualityName(int quality) => switch (quality) {
    2160 => '4k',
    1440 => 'QHD',
    1080 => 'FHD',
    720 => 'HD',
    _ => null,
  };
}

class _MobileOverlayBottomControlles extends StatelessWidget {
  final String tag;

  const new({required this.tag});

  @override
  Widget build(BuildContext context) {
    const durationTextStyle = TextStyle(color: Colors.white70);
    const itemColor = Colors.white;

    return GetBuilder<PodGetXVideoController>(
      tag: tag,
      id: 'full-screen',
      builder: (podCtr) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 12),
              GetBuilder<PodGetXVideoController>(
                tag: tag,
                id: 'video-progress',
                builder: (podCtr) {
                  return Row(
                    children: [
                      Text(
                        podCtr.calculateVideoDuration(podCtr.videoPosition),
                        style: const TextStyle(color: itemColor),
                      ),
                      const Text(' / ', style: durationTextStyle),
                      Text(
                        podCtr.calculateVideoDuration(podCtr.videoDuration),
                        style: durationTextStyle,
                      ),
                    ],
                  );
                },
              ),
              const Spacer(),
              MaterialIconButton(
                toolTipMesg: podCtr.isFullScreen
                    ? podCtr.podPlayerLabels.exitFullScreen ??
                          'Exit full screen${kIsWeb ? ' (f)' : ''}'
                    : podCtr.podPlayerLabels.fullscreen ??
                          'Fullscreen${kIsWeb ? ' (f)' : ''}',
                color: itemColor,
                onPressed: () {
                  if (podCtr.isOverlayVisible) {
                    if (podCtr.isFullScreen) {
                      unawaited(podCtr.disableFullScreen(context, tag));
                    } else {
                      unawaited(podCtr.enableFullScreen(tag));
                    }
                  } else {
                    podCtr.toggleVideoOverlay();
                  }
                },
                child: Icon(
                  podCtr.isFullScreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                ),
              ),
            ],
          ),
          GetBuilder<PodGetXVideoController>(
            tag: tag,
            id: 'overlay',
            builder: (podCtr) {
              if (podCtr.isFullScreen) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                  child: Visibility(
                    visible: podCtr.isOverlayVisible,
                    child: PodProgressBar(
                      tag: tag,
                      alignment: Alignment.topCenter,
                      podProgressBarConfig: podCtr.podProgressBarConfig,
                    ),
                  ),
                );
              }
              return PodProgressBar(
                tag: tag,
                alignment: Alignment.bottomCenter,
                podProgressBarConfig: podCtr.podProgressBarConfig,
              );
            },
          ),
        ],
      ),
    );
  }
}
