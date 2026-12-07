// Mirrors agentconnect `packages/protocol/src/computer-viewer.ts` (viewer base and renewal); checked against its vectors in
// test/vectors/computer-viewer (SOURCE.json names the commit).

/// The relay path a desktop daemon dials; a roster address ends in it and the viewer API sits beside it.
const _relayDaemonPathSuffix = '/rd/ws';

/// The viewer API base on a relay, from its public origin or a roster `/rd/ws` address (`relayComputerViewBase`).
String relayComputerViewBase(String relayUrl, String computerId) {
  final url = Uri.parse(relayUrl);
  final path = url.path;
  final prefix = path.endsWith(_relayDaemonPathSuffix)
      ? path.substring(0, path.length - _relayDaemonPathSuffix.length)
      : path.replaceFirst(RegExp(r'/+$'), '');
  final scheme = switch (url.scheme) { 'ws' => 'http', 'wss' => 'https', final s => s };
  return Uri(
    scheme: scheme,
    userInfo: url.userInfo,
    host: url.host,
    port: url.hasPort ? url.port : null,
    path: '$prefix/cr/computers/${Uri.encodeComponent(computerId)}/view/api',
  ).toString();
}

/// The viewer API base for one desktop: the main one at the relay base, an agent desktop under `/d/<id>` (`computerViewerBase`).
String computerViewerBase(String relayUrl, String computerId, [String? desktop]) {
  final base = relayComputerViewBase(relayUrl, computerId);
  return desktop != null && desktop.isNotEmpty && desktop != 'main' ? '$base/d/${Uri.encodeComponent(desktop)}' : base;
}

const viewerRenewFraction = 0.5;
const viewerRenewMinMs = 5000;

/// How long to wait before retrying a renewal that failed for a reason other than the end of the viewing.
const viewerRenewRetryMs = 10000;

/// When to renew a grant that lives [expiresInMs], in whole milliseconds, timed from the grant since the phone's clock may be off.
int viewerRenewalDelayMs(num expiresInMs) {
  final d = (expiresInMs * viewerRenewFraction).floor();
  return d > viewerRenewMinMs ? d : viewerRenewMinMs;
}

/// What a failed renewal means: 403/404/409 end the viewing (removed, revoked, offline), anything else is retried; the
/// session ends watching on a 401 (the device was signed out) before it asks this.
enum RenewalFailure { terminate, retry }

RenewalFailure viewerRenewalFailure(int? status) =>
    status == 403 || status == 404 || status == 409 ? RenewalFailure.terminate : RenewalFailure.retry;
