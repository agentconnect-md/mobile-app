import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../core/meetings/screen_player.dart';
import '../../ui/platform.dart';

/// The page itself: one video without sound. It gets the file's signed link and nothing else, and sends no referrer.
/// The app says where the sound is; between two such words the page counts on by itself, as the console's
/// `followSound` does: a picture close to the sound catches up by its speed, one further off is moved.
@visibleForTesting
const screenPageHtml = '''
<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=5">
<meta name="referrer" content="no-referrer">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; media-src https: http:; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}video{display:block;width:100%;height:100%;object-fit:contain}</style>
</head><body><video muted playsinline preload="auto" disablepictureinpicture disableremoteplayback></video><script>
const v = document.querySelector('video');
let at = 0, since = 0, runs = false, speed = 1, whole = false, waits = false, said = '', stopped = 0, turn = 0;
const say = (s) => { if (s === said) return; said = s; Screen.postMessage(turn + ':' + s); };
// A stop too short to notice isn't told.
const tell = () => {
  if (!v.src || v.error) return;
  if (v.readyState >= 2 && !v.seeking && !waits) { stopped = 0; return say('shown'); }
  stopped = stopped || performance.now();
  if (said !== 'shown' || performance.now() - stopped > 500) say('loading');
};
const has = (t) => { for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= t + 0.1 && t <= v.buffered.end(i)) return true; return false; };
function step() {
  if (!v.src || v.error) return;
  if (!runs && !v.paused) v.pause();
  if (v.readyState === 0 || v.seeking) return tell();
  const end = Number.isFinite(v.duration) ? v.duration : Infinity;
  const to = Math.max(0, Math.min(at + (runs ? (performance.now() - since) / 1000 * speed : 0), end));
  const off = to - v.currentTime;
  waits = false;
  if (Math.abs(off) > (runs ? 1 : 0.1)) {
    // WebKit gets stuck on a place it has not downloaded yet.
    if (whole && !has(to)) { waits = true; v.pause(); return tell(); }
    v.currentTime = to;
  }
  if (runs) {
    v.playbackRate = speed * (Math.abs(off) > 0.1 && Math.abs(off) <= 1 ? 1 + off / 2 : 1);
    if (v.paused && to < end) v.play().catch(() => {});
  }
  tell();
}
function open_(n, url, all) { turn = n; whole = all; said = ''; stopped = 0; waits = false; v.src = url; v.load(); tell(); }
function shut(n) { turn = n; said = ''; v.removeAttribute('src'); v.load(); }
function follow(t, on, rate) { at = t; since = performance.now(); runs = on; speed = rate; step(); }
const plays = (type) => v.canPlayType(type) ? 1 : 0;
for (const e of ['loadedmetadata', 'loadeddata', 'seeked', 'progress']) v.addEventListener(e, step);
for (const e of ['seeking', 'waiting', 'canplay', 'playing']) v.addEventListener(e, tell);
v.addEventListener('error', () => { if (v.src) say('failed'); });
document.addEventListener('click', () => Screen.postMessage(turn + ':tapped'));
setInterval(step, 200);
</script></body></html>
''';

/// [ScreenPage] in the system's web view.
class WebScreenPage implements ScreenPage {
  WebScreenPage(this._onEvent) {
    _ready = _start().timeout(const Duration(seconds: 20));
    // Whoever asks for something gets the failure.
    _ready.ignore();
  }
  final void Function(ScreenEvent) _onEvent;
  late final Future<void> _ready;
  final _loaded = Completer<void>();
  bool _disposed = false;

  /// Counts the files opened.
  int _turn = 0;

  final _web = WebViewController.fromPlatformCreationParams(
    WebViewPlatform.instance is WebKitWebViewPlatform
        // As the artifact's: only a view limited to the app's own domains runs scripts and calls back on iOS. A page
        // the app supplies counts as one, and the limit is on pages, not on what they play.
        ? WebKitWebViewControllerCreationParams(
            limitsNavigationsToAppBoundDomains: isIOS,
            allowsInlineMediaPlayback: true,
            mediaTypesRequiringUserAction: const {},
          )
        : const PlatformWebViewControllerCreationParams(),
  );

  Future<void> _start() async {
    final platform = _web.platform;
    if (platform is AndroidWebViewController) await platform.setMediaPlaybackRequiresUserGesture(false);
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    // The Mac's web view can't be given one.
    if (!isMacOS) await _web.setBackgroundColor(const Color(0xFF000000));
    await _web.addJavaScriptChannel('Screen', onMessageReceived: (m) => _heard(m.message));
    var given = false;
    await _web.setNavigationDelegate(NavigationDelegate(
      // The app's page and no other.
      onNavigationRequest: (r) =>
          given && r.isMainFrame ? NavigationDecision.prevent : NavigationDecision.navigate,
      onPageFinished: (_) {
        given = true;
        if (!_loaded.isCompleted) _loaded.complete();
      },
      onWebResourceError: (e) {
        if (e.errorType == WebResourceErrorType.webContentProcessTerminated) _heard('$_turn:failed');
      },
    ));
    await _web.loadHtmlString(screenPageHtml);
    await _loaded.future;
  }

  void _heard(String message) {
    if (_disposed) return;
    // What was still under way about the file before is no longer about this one.
    final [turn, name] = message.split(':');
    if (turn != '$_turn') return;
    final e = ScreenEvent.values.asNameMap()[name];
    if (e != null) _onEvent(e);
  }

  Future<void> _run(String js) async {
    await _ready;
    if (!_disposed) await _web.runJavaScript(js);
  }

  @override
  Future<bool> canPlay(String type) async {
    await _ready;
    return '${await _web.runJavaScriptReturningResult('plays(${jsonEncode(type)})')}'.startsWith('1');
  }

  @override
  Future<void> open(Uri url) => _run('open_(${++_turn}, ${jsonEncode('$url')}, ${!isAndroid})');

  @override
  Future<void> clear() => _run('shut(${++_turn})');

  @override
  Future<void> follow(Duration at, {required bool playing, required double speed}) =>
      _run('follow(${at.inMilliseconds / 1000}, $playing, $speed)');

  @override
  Widget view() => WebViewWidget(
        controller: _web,
        // A pinch makes small writing larger.
        gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
      );

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // Ends the download now rather than whenever the view is collected.
    unawaited(_ready.then((_) => _web.runJavaScript("v.removeAttribute('src'); v.load()")).catchError((_) {}));
  }
}
