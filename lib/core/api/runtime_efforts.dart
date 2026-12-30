// The effort levels a model offers and which one counts, by the web console's rules (packages/web/src/lib/data.ts:
// effortChoicesFor, displayedEffort, resolveEffortForModel, supportsModes). One rule for an agent and for a chat.

const _claude = ['low', 'medium', 'high', 'xhigh', 'max', 'ultracode'];
const _codex = ['low', 'medium', 'high', 'xhigh'];

bool isCodex(String? runtime) => runtime == 'codex' || runtime == 'codex-acp';

/// The console's own list for [runtime], offered where the daemon reports nothing about a model's effort. An empty
/// list that was reported means that the model has none, and stands. Empty without a runtime, and for opencode.
List<String> fixedEfforts(String? runtime) => switch (runtime) {
      null || '' || 'opencode' || 'opencode-acp' => const [],
      _ => isCodex(runtime) ? _codex : _claude,
    };

/// The level to show as chosen: the stored one, else the runtime's `default` entry, else the model's own default when
/// it is [offered]. Null: none is marked.
String? effortShown(String? stored, List<String> offered, String? modelDefault) {
  if (stored != null && stored.isNotEmpty) return stored;
  if (offered.contains('default')) return 'default';
  return offered.contains(modelDefault) ? modelDefault : null;
}

const _ladder = ['none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max', 'ultracode'];

/// The level to keep when the model changes to one with [offered]: the same if it has it, else its default, else the
/// nearest (lower first); null for the model's own.
String? effortAfter(String? current, List<String> offered, String? modelDefault) {
  if (current == null || current.isEmpty) return null;
  if (offered.contains(current)) return current;
  if (offered.contains(modelDefault)) return modelDefault;
  final at = _ladder.indexOf(current);
  if (at < 0) return null;
  for (final e in [..._ladder.take(at).toList().reversed, ..._ladder.skip(at + 1)]) {
    if (offered.contains(e)) return e;
  }
  return null;
}
