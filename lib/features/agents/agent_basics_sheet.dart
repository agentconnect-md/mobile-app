import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/theme.dart';
import 'agent_editor.dart';
import 'edit_sheet.dart';

/// What was typed and not saved yet; null for a field left as it is.
class BasicsDraft {
  String? name;
  String? description;

  /// The agent the text was typed over. Opened again, the sheet compares with this one, not with a newer copy the page
  /// read meanwhile, so a change someone else made in between is still noticed.
  Agent? base;

  /// What someone else saved in a field that was being edited.
  String? theirName;
  String? theirDescription;

  void clear() {
    name = description = theirName = theirDescription = null;
    base = null;
  }
}

/// Edits an agent's display name and description. True when saved.
Future<bool?> showAgentBasicsSheet(BuildContext context, AgentEditor editor, Agent agent, BasicsDraft draft) =>
    showAppSheet<bool>(
      context: context,
      ownClose: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => AgentBasicsSheet(editor: editor, agent: agent, draft: draft),
    );

class AgentBasicsSheet extends StatefulWidget {
  const AgentBasicsSheet({super.key, required this.editor, required this.agent, required this.draft});
  final AgentEditor editor;
  final Agent agent;
  final BasicsDraft draft;

  @override
  State<AgentBasicsSheet> createState() => _AgentBasicsSheetState();
}

class _AgentBasicsSheetState extends State<AgentBasicsSheet> {
  /// The agent these edits are made to: what an untouched field shows, and what Save compares with.
  late Agent _base = widget.draft.base ?? widget.agent;
  late final _name = TextEditingController(text: widget.draft.name ?? _nameOf(_base));
  late final _description = TextEditingController(text: widget.draft.description ?? _descriptionOf(_base));

  bool _busy = false;
  String? _error;

  static String _nameOf(Agent a) => a.displayName ?? '';
  static String _descriptionOf(Agent a) => a.description ?? '';

  Map<String, Object?> get _changes {
    final name = _name.text.trim(), description = _description.text.trim();
    return {
      if (!_base.builtin && name != _nameOf(_base).trim()) 'displayName': name.isEmpty ? null : name,
      if (description != _descriptionOf(_base).trim()) 'description': description.isEmpty ? null : description,
    };
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_typed);
    _description.addListener(_typed);
    _readAgain();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _typed() {
    final draft = widget.draft
      ..name = _name.text == _nameOf(_base) ? null : _name.text
      ..description = _description.text == _descriptionOf(_base) ? null : _description.text;
    if (draft.name == null) draft.theirName = null;
    if (draft.description == null) draft.theirDescription = null;
    draft.base = draft.name == null && draft.description == null ? null : _base;
    setState(() {});
  }

  /// The page's copy may be old: start from the agent as it is now.
  Future<bool> _readAgain() async {
    try {
      final now = await widget.editor.read();
      if (mounted) _adopt(now);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _adopt(Agent now) {
    final was = _base;
    final typedName = _name.text, typedDescription = _description.text;
    _base = now;
    if (_nameOf(now) != _nameOf(was)) {
      if (typedName == _nameOf(was)) {
        _name.text = _nameOf(now);
      } else {
        widget.draft.theirName = _nameOf(now);
      }
    }
    if (_descriptionOf(now) != _descriptionOf(was)) {
      if (typedDescription == _descriptionOf(was)) {
        _description.text = _descriptionOf(now);
      } else {
        widget.draft.theirDescription = _descriptionOf(now);
      }
    }
    _typed();
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.editor.save(_base, _changes);
      // Also when the sheet was closed meanwhile: these edits are done.
      widget.draft.clear();
      if (mounted) closeEditSheet(context);
    } catch (e) {
      if (isAgentConflict(e)) await _readAgain();
      if (mounted) setState(() => _error = agentEditError(l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    String? theirs(String? v) => v == null
        ? null
        : v.isEmpty
            ? l.agentNowEmpty
            : l.agentNowReads(v);
    return EditSheet(
      title: l.agentEditBasicsTitle,
      busy: _busy,
      error: _error,
      onSave: _changes.isEmpty ? null : _save,
      children: [
        const SizedBox(height: 4),
        TextField(
          controller: _name,
          enabled: !_base.builtin && !_busy,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: l.agentDisplayName,
            hintText: _base.name,
            helperText: _base.builtin ? l.agentBuiltinName : theirs(widget.draft.theirName) ?? l.agentDisplayNameHelp(_base.name),
            helperMaxLines: 3,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _description,
          enabled: !_busy,
          minLines: 3,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: l.agentDescription,
            alignLabelWithHint: true,
            helperText: theirs(widget.draft.theirDescription) ?? l.agentDescriptionHelp,
            helperMaxLines: 6,
          ),
        ),
        const SizedBox(height: 12),
        Text(agentAppliesText(l, _base), style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4)),
      ],
    );
  }
}
