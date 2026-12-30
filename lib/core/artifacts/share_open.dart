import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/artifact_shares.dart';

/// One way to read a share link: with no credentials ([accountId] null), or as one signed-in account.
class ShareReader {
  const ShareReader(this.client, {this.accountId});
  final ApiClient client;
  final String? accountId;
}

/// A share link read: what it shows and who read it, or why it can't be opened.
class ShareOpened {
  const ShareOpened.ok(SharedArtifact this.artifact, ShareReader this.reader)
      : problem = null,
        error = null;
  const ShareOpened.failed(ShareProblem this.problem, [this.error])
      : artifact = null,
        reader = null;
  final SharedArtifact? artifact;
  final ShareReader? reader;
  final ShareProblem? problem;

  /// What the read ran into, which tells whether another try can help.
  final Object? error;
}

/// Opens share links (`mobile-artifacts.md` §5.3): first with no credentials, which a `public` link answers; an
/// `org` link refuses that (401), and each signed-in account on that server tries in turn, moving on at
/// `ARTIFACT_SHARE_MEMBERS_ONLY`. Which reader worked is remembered per token for the process, and tried first.
class ShareOpener {
  ShareOpener({required this.anonymous, required this.accounts});
  final ApiClient anonymous;

  /// The accounts on the link's server, the open one first.
  final List<ShareReader> accounts;

  /// Per token: the account id that read it, or '' for no credentials.
  static final Map<String, String> _admitted = {};

  Future<ShareOpened> open(String token) async {
    final readers = [ShareReader(anonymous), ...accounts];
    final known = _admitted[token];
    if (known != null) {
      final r = readers.where((r) => (r.accountId ?? '') == known).firstOrNull;
      if (r != null) {
        readers
          ..remove(r)
          ..insert(0, r);
      }
    }
    Object? failure;
    for (final r in readers) {
      try {
        final a = await r.client.readSharedArtifact(token);
        _admitted[token] = r.accountId ?? '';
        return ShareOpened.ok(a, r);
      } on ApiException catch (e) {
        final problem = shareProblemOf(e);
        if (r.accountId == null) {
          // An `org` link refuses a reader without credentials; anything else holds for everyone.
          if (problem != ShareProblem.signIn) return ShareOpened.failed(problem, e);
          continue;
        }
        // Another organization's member, or an account whose sign-in ended: the next account tries.
        if (problem == ShareProblem.membersOnly || problem == ShareProblem.signIn) continue;
        return ShareOpened.failed(problem, e);
      } catch (e) {
        if (r.accountId == null) return ShareOpened.failed(ShareProblem.failed, e);
        failure = e;
      }
    }
    _admitted.remove(token);
    if (failure != null) return ShareOpened.failed(ShareProblem.failed, failure);
    return ShareOpened.failed(accounts.isEmpty ? ShareProblem.signIn : ShareProblem.membersOnly);
  }

  @visibleForTesting
  static void debugReset() => _admitted.clear();
}
