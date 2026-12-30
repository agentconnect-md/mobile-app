import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/adaptive.dart';

/// The frame of an agent's editing sheets: title and close button, the fields, and Save pinned below them with why
/// the last try failed. Shown with `showAppSheet(ownClose: true, isScrollControlled: true)`.
class EditSheet extends StatelessWidget {
  const EditSheet({
    super.key,
    required this.title,
    required this.children,
    required this.onSave,
    this.saveLabel,
    this.busy = false,
    this.error,
  });
  final String title;
  final List<Widget> children;

  /// Null while there is nothing to save.
  final VoidCallback? onSave;
  final String? saveLabel;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.pop(context),
                icon: Icon(AppIcons.close),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (error != null) ...[EditError(error!), const SizedBox(height: 12)],
              FilledButton(
                onPressed: busy ? null : onSave,
                child: busy
                    ? const SizedBox(width: 20, height: 20, child: Spinner(strokeWidth: 2))
                    : Text(saveLabel ?? l.agentEditSave),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Closes the sheet at [context] after its save. One the person closed meanwhile is still on its way out: popping then
/// would take the page under it.
void closeEditSheet(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context, true);
}

/// Why something was not saved: read out, and never by color alone.
class EditError extends StatelessWidget {
  const EditError(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: p.errorSoft, borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(AppIcons.errorOutline, size: 18, color: p.error),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: p.error))),
        ]),
      ),
    );
  }
}
