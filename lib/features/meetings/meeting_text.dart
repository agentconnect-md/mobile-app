import 'package:intl/intl.dart' show DateFormat;

import '../../core/api/meetings.dart';
import '../../core/api/meeting_schedules.dart';
import '../../core/meetings/agent_meetings.dart';
import '../../l10n/app_localizations.dart';

// The words for a meeting's state and a join's refusals, as the console says them.

/// Where the notetaker is, with the reason when it ended or failed and the try it is on.
String meetingStatusText(AppLocalizations l, MeetingStatus s) {
  final phase = meetingPhase(s);
  final tries = s.tries ?? 1;
  switch (phase) {
    case MeetingPhase.failed when s.lostAt != null:
      return l.meetingLostCall(DateFormat.jm().format(s.lostAt!.toLocal()), _reason(l, s.reason));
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
      JoinRefusal.past => l.meetingWhenPast,
      JoinRefusal.full => l.meetingSchedulesFull(name),
      JoinRefusal.passed => l.meetingSchedulePassed,
      JoinRefusal.gone => l.meetingScheduleGone,
      JoinRefusal.unavailableLater => l.meetingScheduleUnavailable,
      JoinRefusal.unsaved => l.meetingScheduleUnsaved,
    };

/// A repetition, with the day of the week it falls on.
String repeatText(AppLocalizations l, MeetingWhen w) {
  final day = DateFormat.EEEE().format(w.shown);
  return switch (w.repeat) {
    MeetingRepeat.none => l.meetingRepeatNone,
    MeetingRepeat.daily => l.meetingRepeatDaily,
    MeetingRepeat.weekdays => l.meetingRepeatWeekdays,
    MeetingRepeat.weekly => l.meetingRepeatWeekly(day),
    MeetingRepeat.biweekly => l.meetingRepeatBiweekly(day),
  };
}

/// When the notetaker goes, in one sentence. [now] tells whether the year needs saying.
String whenSentence(AppLocalizations l, MeetingWhen w, {DateTime? now}) {
  final first = w.firstShown;
  final date = (first.year == (now ?? DateTime.now()).year ? DateFormat.MMMEd() : DateFormat.yMMMEd()).format(first);
  final time = DateFormat.jm().format(first);
  final day = DateFormat.EEEE().format(w.shown);
  final zone = zoneText(w.timezone);
  return switch (w.repeat) {
    MeetingRepeat.none => l.meetingWhenOnce(date, time, zone),
    MeetingRepeat.daily => l.meetingWhenDaily(date, time, zone),
    MeetingRepeat.weekdays => l.meetingWhenWeekdays(date, time, zone),
    MeetingRepeat.weekly => l.meetingWhenWeekly(date, time, day, zone),
    MeetingRepeat.biweekly => l.meetingWhenBiweekly(date, time, day, zone),
  };
}

/// `America/New_York` as people read it.
String zoneText(String timezone) => timezone.replaceAll('_', ' ');

/// An occurrence on its way, or why it was never sent.
String unsentText(AppLocalizations l, UnsentMeeting u) => switch (u.state) {
      'sending' => l.meetingUnsentSending,
      'missed' => l.meetingUnsentMissed,
      _ => l.meetingFailed(switch (u.reason) {
          'AGENT_PAUSED' => l.meetingUnsentPaused,
          'AGENT_NOT_ACCESSIBLE' => l.meetingUnsentNoAccess,
          'NO_DAEMON' => l.meetingUnsentNoDaemon,
          'DAEMON_FEATURE_MISSING' => l.meetingUnsentOutdated,
          'FEATURE_NOT_INCLUDED' => l.meetingUnsentNotIncluded,
          'MEETING_ALREADY_JOINED' => l.meetingUnsentAlreadyJoined,
          'MEETING_BUSY' => l.meetingUnsentBusy,
          'MEETING_NO_ACCOUNT' => l.meetingReasonNoAccount,
          'MEETING_SCREENS_UNAVAILABLE' => l.meetingUnsentScreens,
          'MEETING_TRANSCRIBE_ONLY_UNAVAILABLE' => l.meetingUnsentTranscribeOnly,
          'ORG_SUSPENDED' => l.meetingUnsentSuspended,
          'OUT_OF_CREDITS' => l.meetingUnsentNoCredits,
          _ => l.meetingReasonUnknown,
        }),
    };
