import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../core/meetings/screen_player.dart';
import '../../core/meetings/shared_screens.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../agents/agent_console.dart';
import '../files/file_kind.dart';
import 'recording_bar.dart';

// What was shared on screen during a meeting, above the bar that plays its sound (agentconnect
// `google-meeting-service.md` §7.6).

String _nameOf(AppLocalizations l, ScreenPlayer screens, ScreenShare s) {
  final name = s.presenter == null ? l.screenUnnamed : l.screenOf(s.presenter!);
  final n = shareNumber(screens.shares, s);
  return n == null ? name : l.screenNumbered(name, n);
}

/// The page has a picture, or one on its way.
bool _hasPicture(ScreenPlayer s) =>
    s.showing && s.file != null && (s.state == PictureState.loading || s.state == PictureState.shown);

/// Opens the meeting's recording in the web console, which has no link to one shared screen.
Future<void> _watchInBrowser(BuildContext context, String meetingId) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final uri = consoleUri(app, await currentOrgSlug(app), 'meetings/$meetingId/recording');
  if (uri == null) return;
  if (await openConsolePage(uri) || !context.mounted) return;
  await noticeDialog(context, title: l.agentConsoleFailed, body: l.screenBrowserFailedBody, close: l.computerClose);
}

bool _hasConsole(BuildContext context) => consoleUri(AppScope.read(context), '-', 'meetings') != null;

/// Nothing where the account's console isn't known.
class WatchInBrowser extends StatelessWidget {
  const WatchInBrowser({super.key, required this.meetingId});
  final String meetingId;

  @override
  Widget build(BuildContext context) => _hasConsole(context)
      ? TextButton.icon(
          onPressed: () => _watchInBrowser(context, meetingId),
          style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
          icon: Icon(AppIcons.openInNew, size: 18),
          label: Text(AppLocalizations.of(context).screenWatchInBrowser),
        )
      : const SizedBox.shrink();
}

/// Whose screen is on at this moment, with what can be done about it; between two, when the next one is. Nothing in a
/// part without any.
class SharedScreenLine extends StatelessWidget {
  const SharedScreenLine({super.key, required this.screens});
  final ScreenPlayer screens;

  Future<void> _choose(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<ScreenShare>(context, cancel: l.cancel, note: l.screenChoose, actions: [
      for (final s in screens.on)
        MenuAction(s, s.key == screens.share?.key ? AppIcons.check : AppIcons.monitor, _nameOf(l, screens, s)),
    ]);
    if (pick == null) return;
    Haptics.selection();
    screens.choose(pick);
  }

  void _enlarge(BuildContext context) {
    screens.enlarged = true;
    final route = MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => _EnlargedScreen(screens: screens));
    unawaited(Navigator.of(context, rootNavigator: true).push(route));
    // Not before it has left the screen: Android can't have the picture in two places.
    unawaited(route.completed.whenComplete(() => screens.enlarged = false));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final next = screens.next;
    if (next == null) return const SizedBox.shrink();
    final (share, file) = (screens.share, screens.file);
    final from = screens.player.part?.from ?? 0;
    String at(int ms) => playTime(Duration(milliseconds: ms - from));
    final several = share != null && screens.on.length > 1;
    final style = TextStyle(fontSize: 13, color: p.ink);
    final showing = screens.showing;
    final state = screens.state;
    final name = Row(children: [
      Icon(AppIcons.monitor, size: 18, color: p.secondary),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          share == null || file == null
              ? l.screenDuring('${at(next.startMs)} – ${at(next.endMs)}')
              : [_nameOf(l, screens, share), if (file.bytes != null) formatBytes(file.bytes)].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
      if (several) Icon(AppIcons.expandMore, size: 16, color: p.secondary),
    ]);
    final box = BoxConstraints(minWidth: isMacOS ? 34 : 44, minHeight: isMacOS ? 34 : 44);
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          constraints: box,
          icon: Icon(icon, size: 18, color: p.secondary),
        );
    final watch = _hasConsole(context);
    final lost = showing && file != null && state == PictureState.unplayable;
    return Padding(
        padding: const EdgeInsets.only(left: 16, right: 8, top: 4),
        child: Row(children: [
          Expanded(
            child: several
                ? InkWell(
                    onTap: () => _choose(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Semantics(button: true, hint: l.screenChoose, child: name),
                    ),
                  )
                : name,
          ),
          if (!showing || file == null)
            TextButton(
              onPressed: () {
                screens.show();
                // A phone on its side has no room for it above the notes.
                if (_tooLow(context)) _enlarge(context);
              },
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: Text(l.screenShow),
            )
          else ...[
            if (watch && !lost) button(AppIcons.openInNew, l.screenWatchInBrowser, () => _watchInBrowser(context, screens.player.meetingId)),
            if (_hasPicture(screens)) button(AppIcons.openInFull, l.screenEnlarge, () => _enlarge(context)),
            button(AppIcons.close, l.screenHide, screens.hide),
          ],
        ]),
      );
  }
}

/// Why there is no picture, and what can be done about it.
class SharedScreenProblem extends StatelessWidget {
  const SharedScreenProblem({super.key, required this.screens});
  final ScreenPlayer screens;

  @override
  Widget build(BuildContext context) {
    if (!screens.showing || screens.file == null || _hasPicture(screens)) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final failed = screens.state == PictureState.failed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Semantics(
        liveRegion: true,
        child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(_whyNot(l, screens.state), style: TextStyle(fontSize: 13, height: 1.35, color: failed ? p.error : p.secondary)),
          if (failed) TextButton(onPressed: screens.retry, child: Text(l.tryAgain)),
          // An iPhone's browsers play what its web view does.
          if (!failed && !isIOS) WatchInBrowser(meetingId: screens.player.meetingId),
        ]),
      ),
    );
  }
}

String _whyNot(AppLocalizations l, PictureState s) => switch (s) {
      PictureState.unplayable when isMacOS => l.screenUnplayableMac,
      PictureState.unplayable when isIOS => l.screenUnplayablePhone,
      PictureState.unplayable => l.screenUnplayable,
      _ => l.screenFailed,
    };

bool _tooLow(BuildContext context) => MediaQuery.sizeOf(context).height < 480;

/// The picture on the meeting's page, while there is one.
class SharedScreenPicture extends StatelessWidget {
  const SharedScreenPicture({super.key, required this.screens});
  final ScreenPlayer screens;

  @override
  Widget build(BuildContext context) {
    if (!_hasPicture(screens) || _tooLow(context)) return const SizedBox.shrink();
    final height = MediaQuery.sizeOf(context).height;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * (isMacOS ? 0.45 : 0.32)),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        // While it is enlarged its place stays, so nothing moves behind it.
        child: screens.enlarged ? const ColoredBox(color: Color(0xFF000000)) : _Picture(screens: screens, swipeBack: true),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.screens, this.swipeBack = false});
  final ScreenPlayer screens;
  final bool swipeBack;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final share = screens.share;
    return Semantics(
      label: share == null ? null : _nameOf(l, screens, share),
      child: ColoredBox(
        color: const Color(0xFF000000),
        child: Stack(fit: StackFit.expand, children: [
          if (screens.page case final page?) KeyedSubtree(key: ObjectKey(page), child: page.view()),
          // iOS keeps its edge swipe back.
          if (isIOS && swipeBack)
            const Positioned(left: 0, top: 0, bottom: 0, width: 20, child: ColoredBox(color: Color(0x00000000))),
          if (screens.state == PictureState.loading)
            Positioned(
              left: 8,
              bottom: 8,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(4)),
                  child: Text(l.recordingLoading, style: const TextStyle(fontSize: 12, color: Color(0xFFFFFFFF))),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The picture over everything, with the bar that plays the sound. A tap on it puts the rest away and back.
class _EnlargedScreen extends StatefulWidget {
  const _EnlargedScreen({required this.screens});
  final ScreenPlayer screens;

  @override
  State<_EnlargedScreen> createState() => _EnlargedScreenState();
}

class _EnlargedScreenState extends State<_EnlargedScreen> {
  bool _bare = false;
  ScreenPlayer get _screens => widget.screens;

  @override
  void initState() {
    super.initState();
    _screens.onTap = () => setState(() => _bare = !_bare);
  }

  @override
  void dispose() {
    _screens.onTap = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: ListenableBuilder(
          listenable: Listenable.merge([_screens, _screens.player]),
          builder: (context, _) {
            final l = AppLocalizations.of(context);
            final p = context.pal;
            final picture = _hasPicture(_screens);
            // The rest can't be put away where only it can be reached, or there is nothing else to see.
            final bare = _bare && picture && !MediaQuery.accessibleNavigationOf(context);
            final share = _screens.share;
            return Stack(children: [
              Positioned.fill(
                child: picture
                    ? SafeArea(child: _Picture(screens: _screens))
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            // The recording may be deleted meanwhile.
                            _screens.player.part == null
                                ? l.recordingNone
                                : _screens.file == null
                                    ? l.screenNoneNow
                                    : _whyNot(l, _screens.state),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14, color: Color(0xFFFFFFFF)),
                          ),
                        ),
                      ),
              ),
              if (!bare) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: ColoredBox(
                    color: p.surface,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsets.only(left: 4, right: 16, top: isMacOS ? 28 : 0),
                        child: Row(children: [
                          IconButton(
                            tooltip: l.close,
                            onPressed: () => Navigator.maybePop(context),
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            icon: Icon(AppIcons.close),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(share == null ? '' : _nameOf(l, _screens, share),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ColoredBox(
                    color: p.surface,
                    child: SafeArea(
                      top: false,
                      child: Center(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: 760, maxHeight: math.max(100, MediaQuery.sizeOf(context).height * 0.4)),
                          child: SingleChildScrollView(
                            primary: false,
                            child: _screens.player.part == null
                                ? null
                                : RecordingControls(player: _screens.player, screens: _screens),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ]);
          },
        ),
      );
}
