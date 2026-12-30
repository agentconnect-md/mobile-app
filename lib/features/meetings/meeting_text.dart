import '../../core/api/meetings.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../l10n/app_localizations.dart';

// The words for a meeting's state and a join's refusals, as the console says them.

/// Where the notetaker is, with the reason when it ended or failed and the try it is on.
String meetingStatusText(AppLocalizations l, MeetingStatus s) {
  final phase = meetingPhase(s);
  final tries = s.tries ?? 1;
  switch (phase) {
    case MeetingPhase.failed:
      final text = l.meetingFailed(_reason(l, s.reason));
      final failed = tries > 1 ? l.meetingAfterTries(text, tries) : text;
      return s.reason == 'waiting_timeout' ? l.meetingNobodyLetIn(failed) : failed;
    case MeetingPhase.ended:
      // "Ended" alone already says that the meeting ended.
      return s.reason == null || s.reason == 'meeting_ended'
          ? l.meetingPhaseEnded
          : l.meetingEndedBecause(_reason(l, s.reason));
    default:
      final text = _phase(l, phase);
      return tries > 1 && phase.moving ? l.meetingRetrying(tries, text) : text;
  }
}

String _phase(AppLocalizations l, MeetingPhase p) => switch (p) {
      MeetingPhase.allocating => l.meetingPhaseAllocating,
      MeetingPhase.browser => l.meetingPhaseBrowser,
      MeetingPhase.signingIn => l.meetingPhaseSigningIn,
      MeetingPhase.opening => l.meetingPhaseOpening,
      MeetingPhase.prejoin => l.meetingPhasePrejoin,
      MeetingPhase.waiting => l.meetingPhaseWaiting,
      MeetingPhase.inCall => l.meetingPhaseInCall,
      MeetingPhase.rejoining => l.meetingPhaseRejoining,
      MeetingPhase.ended => l.meetingPhaseEnded,
      MeetingPhase.failed => l.meetingFailed(l.meetingReasonUnknown),
      MeetingPhase.unknown => l.meetingPhaseUnknown,
    };

String _reason(AppLocalizations l, String? reason) => switch (reason) {
      'no_account' => l.meetingReasonNoAccount,
      'refused' => l.meetingReasonRefused,
      'meeting_not_found' => l.meetingReasonNotFound,
      'join_timeout' => l.meetingReasonJoinTimeout,
      'network_error' => l.meetingReasonNetwork,
      'signed_out' => l.meetingReasonSignedOut,
      'account_challenged' => l.meetingReasonChallenged,
      'pod_lost' => l.meetingReasonPodLost,
      'denied' => l.meetingReasonDenied,
      'waiting_timeout' => l.meetingReasonWaitingTimeout,
      'left' => l.meetingReasonLeft,
      'operator_ended' => l.meetingReasonOperator,
      'browser_crashed' => l.meetingReasonBrowserCrashed,
      'meeting_ended' => l.meetingReasonEnded,
      'removed' => l.meetingReasonRemoved,
      'alone' => l.meetingReasonAlone,
      'silent' => l.meetingReasonSilent,
      'max_duration' => l.meetingReasonMaxDuration,
      _ => l.meetingReasonUnknown,
    };

/// Why a join did not do what it was asked to; [name] is the agent's.
String joinRefusalText(AppLocalizations l, JoinRefusal r, String name) => switch (r) {
      JoinRefusal.invalidLink => l.meetingRefusedLink,
      JoinRefusal.notEnabled => l.meetingRefusedNotEnabled(name),
      JoinRefusal.alreadyJoined => l.meetingRefusedAlreadyJoined,
      JoinRefusal.busy => l.meetingRefusedBusy,
      JoinRefusal.noAccount => l.meetingRefusedNoAccount,
      JoinRefusal.paused => l.meetingRefusedPaused(name),
      JoinRefusal.noDaemon => l.meetingRefusedNoDaemon(name),
      JoinRefusal.outdated => l.meetingRefusedOutdated(name),
      JoinRefusal.cloudOutdated => l.meetingRefusedCloudOutdated(name),
      JoinRefusal.notIncluded => l.meetingRefusedNotIncluded,
      JoinRefusal.transcribeOnly => l.meetingRefusedTranscribeOnly(name),
      JoinRefusal.screens => l.meetingRefusedScreens(name),
      JoinRefusal.noCredits => l.meetingRefusedNoCredits,
      JoinRefusal.suspended => l.meetingRefusedSuspended,
      JoinRefusal.readOnly => l.meetingRefusedReadOnly,
      JoinRefusal.forbidden => l.meetingRefusedForbidden,
      JoinRefusal.unavailable => l.meetingRefusedUnavailable(name),
      JoinRefusal.unanswered => l.meetingUnanswered,
      JoinRefusal.unansweredNoAudio => l.meetingUnansweredNoAudio,
      JoinRefusal.recordsAudio => l.meetingRecordsAudio,
      JoinRefusal.recordsNoScreens => l.meetingRecordsNoScreens,
    };
