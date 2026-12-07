import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/pull_request.dart';

/// The session's own branch, read from its worktree, for the Create pull request action (§3.1, §4.3).
class PrBranch {
  const PrBranch({this.branch, this.tracking, this.base});
  final String? branch;

  /// The upstream, when the branch has one.
  final String? tracking;

  /// The workspace's configured base branch; null lets the agent derive it.
  final String? base;
}

/// What a session's pull-request read has said so far.
enum PrAnswer { pending, linked, none, failed }

/// One session's pull request, read on the app's cadence (mobile-pr-panel.md §3.1): once on open, on the
/// edge of showing the PR view, every [pollEvery] while it is shown, at every turn's end (skipping the
/// server's cache), and on coming back to the front while shown. A "none" answer is retried over [ladder]
/// while the app is in front, since the link can land just after a turn's status flips.
class PullRequestProbe extends ChangeNotifier {
  PullRequestProbe(this._load, {this.ladder = defaultLadder, this.pollEvery = const Duration(seconds: 60)});

  /// The 404 retries: the console's first three steps (decision 6).
  static const defaultLadder = [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 15)];

  final Future<SessionPullRequest?> Function({bool refresh}) _load;
  final List<Duration> ladder;
  final Duration pollEvery;

  PrAnswer get answer => _answer;
  PrAnswer _answer = PrAnswer.pending;

  /// The last pull request read; kept through a later failure so the view does not blank.
  SessionPullRequest? get view => _view;
  SessionPullRequest? _view;

  /// A read is in flight.
  bool get loading => _loading;
  bool _loading = false;

  /// Whether the PR tab is offered: a linked pull request, one that could not be read, or none with a branch
  /// the session can open one for.
  bool get shown =>
      _answer == PrAnswer.linked || _answer == PrAnswer.failed || (_answer == PrAnswer.none && _branch != null);

  /// The session's branch when it may open a pull request (set by the screen); null hides the "none" state.
  PrBranch? get branch => _branch;
  PrBranch? _branch;
  set branch(PrBranch? b) {
    _branch = b;
    _notify();
  }

  bool _visible = false, _foreground = true, _started = false, _disposed = false;
  int _step = 0, _seq = 0;
  Timer? _retry, _poll;

  /// The session opened: the first read.
  void start() {
    if (_started) return;
    _started = true;
    read();
  }

  /// Reads now; [refresh] skips the server's short cache (pull to refresh, a turn's end). Answers what this
  /// request itself got: `ok` false when it failed, whatever the view kept from earlier reads.
  Future<({bool ok, SessionPullRequest? pr})> read({bool refresh = false}) async {
    if (_disposed) return (ok: false, pr: null);
    final seq = ++_seq;
    _loading = true;
    _notify();
    try {
      final pr = await _load(refresh: refresh);
      if (_disposed || seq != _seq) return (ok: true, pr: pr);
      _view = pr;
      _answer = pr == null ? PrAnswer.none : PrAnswer.linked;
      if (pr != null) _step = 0;
      return (ok: true, pr: pr);
    } catch (_) {
      if (_disposed || seq != _seq) return (ok: false, pr: null);
      _answer = PrAnswer.failed;
      return (ok: false, pr: null);
    } finally {
      if (!_disposed && seq == _seq) {
        _loading = false;
        _notify();
        _schedule();
      }
    }
  }

  /// The PR view came on screen (or went off it).
  void setVisible(bool visible) {
    if (_disposed || visible == _visible) return;
    _visible = visible;
    if (visible && _started) read();
    _schedule();
  }

  /// The app came to the front (or left it).
  void setForeground(bool foreground) {
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground && _visible && _started) read();
    _schedule();
  }

  /// A turn ended: what the agent did to GitHub lands now, and a "none" gets its retries again.
  /// A probe never started (the list said no pull request) starts here: the turn may have opened one.
  void turnEnded() {
    _started = true;
    _step = 0;
    read(refresh: true);
  }

  void _schedule() {
    _retry?.cancel();
    _retry = null;
    _poll?.cancel();
    _poll = null;
    if (_disposed || !_foreground || _loading) return;
    if (_answer == PrAnswer.none && _step < ladder.length) {
      // The step is spent when the retry runs, so one cancelled by going to the background is not lost.
      _retry = Timer(ladder[_step], () {
        _step++;
        read();
      });
    } else if (_visible && _answer != PrAnswer.pending) {
      _poll = Timer(pollEvery, read);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
