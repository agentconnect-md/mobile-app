import '../../core/api/pull_request.dart';

// Copies of the console's `autoFixInstruction` and `createPullRequestInstruction` (agentconnect
// packages/web/src/components/console/dock/PullRequestPanel.tsx; mobile-pr-panel.md decision 13): change both.

/// Every unresolved thread (location and body) in one turn; the agent resolves what it fixes.
String autoFixInstruction(SessionPullRequest pr) {
  final threads = [
    for (var i = 0; i < pr.threads.length; i++)
      '${i + 1}. ${pr.threads[i].location} — ${pr.threads[i].author}: ${pr.threads[i].body}',
  ].join('\n');
  return [
    'Fix the unresolved review threads on pull request #${pr.pullNumber} (${pr.repoFullName}):',
    '',
    threads,
    '',
    'Address each thread in this session’s worktree, commit and push the fixes, then resolve the threads you fixed on GitHub.',
  ].join('\n');
}

/// Publish the branch, then open its pull request against [base] (the workspace's configured branch; unknown
/// lets the agent derive it).
String createPullRequestInstruction(String? branch, String? tracking, String? base) {
  final named = branch != null ? 'this session’s branch ($branch)' : 'this session’s branch';
  final target = base != null
      ? 'against $base'
      : 'against the branch this worktree was created from — the workspace’s configured branch, or the repository’s default only where it configures none';
  return [
    'Open a pull request for $named:',
    '',
    '1. Commit anything outstanding in this worktree that belongs in the pull request.',
    tracking != null
        ? '2. Push the branch to its upstream ($tracking).'
        : '2. Publish the branch to the remote with `git push -u`, so it has an upstream to review.',
    '3. If the branch already has an open pull request, reply with its URL instead of opening another; otherwise create one $target and reply with its URL.',
  ].join('\n');
}

/// `origin/main` → `main`, as the console's `baseBranchOf`.
String? baseBranchOf(String? ref) {
  if (ref == null || ref.isEmpty) return null;
  final b = ref.startsWith('origin/') ? ref.substring('origin/'.length) : ref;
  return b.isEmpty ? null : b;
}
