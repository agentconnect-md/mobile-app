import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'icons.dart';
import 'platform.dart';
import 'theme.dart';

/// Indeterminate progress. iOS and the Mac: the system activity indicator,
/// sized to the box around it (20 pt when unconstrained). Elsewhere: the
/// Material ring.
class Spinner extends StatelessWidget {
  const Spinner({super.key, this.strokeWidth, this.color, this.onAccent = false});
  final double? strokeWidth;
  final Color? color;

  /// Inside a filled (brand-colored) button: white on iOS, where the system
  /// indicator's default gray would not read. Elsewhere unchanged.
  final bool onAccent;

  @override
  Widget build(BuildContext context) {
    if (!isApple) return CircularProgressIndicator(strokeWidth: strokeWidth, color: color);
    return LayoutBuilder(builder: (context, box) {
      final side = box.biggest.shortestSide;
      final radius = side.isFinite ? math.min(side / 2, 10.0) : 10.0;
      return Center(child: CupertinoActivityIndicator(radius: radius, color: color ?? (onAccent ? Colors.white : null)));
    });
  }
}

/// A two-button confirmation. iOS: a system alert (not dismissed by tapping
/// outside; a destructive confirm is red). Elsewhere: the Material dialog.
Future<bool?> confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String cancel,
  required String confirm,
  bool destructive = false,
}) {
  if (isIOS) {
    return showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(c, false),
            child: Text(cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: destructive,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirm),
          ),
        ],
      ),
    );
  }
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      // A long body scrolls between the title and the buttons.
      content: SingleChildScrollView(child: Text(body)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: destructive ? Text(confirm, style: TextStyle(color: c.pal.error)) : Text(confirm),
        ),
      ],
    ),
  );
}

/// Something the person must read, with one button to close it. iOS: a system alert. Elsewhere: the Material dialog.
Future<void> noticeDialog(BuildContext context, {required String title, required String body, required String close}) {
  if (isIOS) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: Text(close)),
        ],
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(close))],
    ),
  );
}

/// Asks for one line of text (a new name); returns it trimmed, or null when cancelled or left as it was. iOS: a
/// system alert with a text field. Elsewhere: the Material dialog.
Future<String?> textPromptDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required String cancel,
  required String confirm,
  String? label,
  int maxLength = 200,
}) async {
  final ctl = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  void done(BuildContext c) {
    final v = ctl.text.trim();
    Navigator.pop(c, v.isEmpty || v == initial.trim() ? null : v);
  }

  // The controller is left to the garbage collector: the dialog still shows it while it animates out.
  if (isIOS) {
    return showCupertinoDialog<String>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctl,
            autofocus: true,
            maxLength: maxLength,
            placeholder: label,
            onSubmitted: (_) => done(c),
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: Text(cancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => done(c), child: Text(confirm)),
        ],
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLength: maxLength,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (_) => done(c),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(cancel)),
        TextButton(onPressed: () => done(c), child: Text(confirm)),
      ],
    ),
  );
}

/// Asks for one line of text and saves it from the dialog, which stays open while [onSave] runs and, when that answers
/// a reason, shows it with the text still there. An empty text is saved too: [placeholder] and [note] say what it
/// means. Text left as it was closes without saving. [maxLength] is counted as the servers do, trimmed and in UTF-16
/// units; [tooLong] says so over it. iOS: a system alert with a text field. Elsewhere: the Material dialog.
Future<void> savingPromptDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required String label,
  required String placeholder,
  required String note,
  required String cancel,
  required String confirm,
  required int maxLength,
  required String Function(int max, int now) tooLong,
  required Future<String?> Function(String text) onSave,
}) {
  Widget prompt(BuildContext _) => _SavingPrompt(
        title: title,
        initial: initial,
        label: label,
        placeholder: placeholder,
        note: note,
        cancel: cancel,
        confirm: confirm,
        maxLength: maxLength,
        tooLong: tooLong,
        onSave: onSave,
      );
  return isIOS
      ? showCupertinoDialog<void>(context: context, builder: prompt)
      : showDialog<void>(context: context, builder: prompt);
}

class _SavingPrompt extends StatefulWidget {
  const _SavingPrompt({
    required this.title,
    required this.initial,
    required this.label,
    required this.placeholder,
    required this.note,
    required this.cancel,
    required this.confirm,
    required this.maxLength,
    required this.tooLong,
    required this.onSave,
  });
  final String title, initial, label, placeholder, note, cancel, confirm;
  final int maxLength;
  final String Function(int max, int now) tooLong;
  final Future<String?> Function(String text) onSave;
  @override
  State<_SavingPrompt> createState() => _SavingPromptState();
}

class _SavingPromptState extends State<_SavingPrompt> {
  late final _ctl = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  bool _saving = false;
  String? _error;

  String get _text => _ctl.text.trim();
  bool get _over => _text.length > widget.maxLength;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _text;
    if (text == widget.initial.trim()) return Navigator.pop(context);
    if (_over) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(text);
    if (!mounted) return;
    if (error == null) {
      // A page opened over the dialog stays.
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final error = _over ? widget.tooLong(widget.maxLength, _text.length) : _error;
    final save = _saving || _over ? null : _save;
    final busy = const SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2));
    void changed(String _) => setState(() => _error = null);
    if (isIOS) {
      return CupertinoAlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          Semantics(
            label: widget.label,
            child: CupertinoTextField(
              controller: _ctl,
              autofocus: true,
              readOnly: _saving,
              placeholder: widget.placeholder,
              clearButtonMode: OverlayVisibilityMode.editing,
              onChanged: changed,
              // Return saves and leaves the cursor in the box, for a refusal to be corrected.
              onEditingComplete: _save,
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: error != null,
            child: Text(error ?? widget.note, style: error == null ? null : TextStyle(color: p.error)),
          ),
        ]),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: Text(widget.cancel)),
          CupertinoDialogAction(
              isDefaultAction: true, onPressed: save, child: _saving ? busy : Text(widget.confirm)),
        ],
      );
    }
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: TextField(
        controller: _ctl,
        autofocus: true,
        readOnly: _saving,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.placeholder,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          helperText: widget.note,
          helperMaxLines: 4,
          errorText: error,
          errorMaxLines: 4,
        ),
        onChanged: changed,
        onEditingComplete: _save,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.cancel)),
        TextButton(onPressed: save, child: _saving ? busy : Text(widget.confirm)),
      ],
    );
  }
}

/// One choice of [showActionMenu].
class MenuAction<T> {
  const MenuAction(this.value, this.icon, this.label);
  final T value;
  final IconData icon;
  final String label;
}

/// Where the pointer last went down, for menus that open at the pointer on
/// the Mac. Kept by [PointerTracker].
Offset? lastPointerPosition;

/// Remembers where the pointer last went down (Mac only; see [showActionMenu]).
class PointerTracker extends StatelessWidget {
  const PointerTracker({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) => lastPointerPosition = e.position,
        child: child,
      );
}

/// A short list of actions to pick from; returns the picked value, or null
/// when dismissed. iOS: an action sheet with a Cancel button. The Mac: a menu
/// at the pointer (what a right-click or a "+" button opens there).
/// Elsewhere: a bottom sheet of rows with icons. [note] is a line of
/// explanation. A list too long for the screen scrolls on every platform.
Future<T?> showActionMenu<T>(
  BuildContext context, {
  required List<MenuAction<T>> actions,
  required String cancel,
  String? note,
}) {
  if (isIOS) {
    return showCupertinoModalPopup<T>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        message: note == null ? null : Text(note),
        actions: [
          for (final a in actions)
            CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, a.value), child: Text(a.label)),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: Text(cancel),
        ),
      ),
    );
  }
  if (isMacOS) {
    final p = context.pal;
    final overlay = Navigator.of(context, rootNavigator: true).overlay!.context.findRenderObject() as RenderBox;
    final at = lastPointerPosition ?? overlay.size.center(Offset.zero);
    return showMenu<T>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: p.border)),
      menuPadding: const EdgeInsets.symmetric(vertical: 5),
      popUpAnimationStyle: AnimationStyle.noAnimation,
      items: [
        for (final a in actions)
          PopupMenuItem<T>(
            value: a.value,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(a.icon, size: 16, color: p.secondary),
              const SizedBox(width: 10),
              Text(a.label, style: TextStyle(fontSize: 13.5, color: p.ink)),
            ]),
          ),
        if (note != null)
          PopupMenuItem<T>(
            enabled: false,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(note, style: TextStyle(fontSize: 12, color: p.tertiary)),
            ),
          ),
      ],
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    // Up to three quarters of the screen; a longer list scrolls in it, the note stays below.
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
    builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          for (final a in actions)
            ListTile(
              leading: Icon(a.icon),
              title: Text(a.label),
              onTap: () => Navigator.pop(ctx, a.value),
            ),
        ]),
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(note, style: TextStyle(color: ctx.pal.secondary, fontSize: 13)),
        ),
      const SizedBox(height: 8),
    ]),
  );
}

/// Content that needs room (filters, pickers, the workspace). On a phone a
/// bottom sheet, with exactly the arguments given. On the Mac a dialog in the
/// middle of the window: it closes with Esc, a click outside it, or a close
/// button, which is added here unless the content has its own ([ownClose]).
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool? showDragHandle,
  bool useSafeArea = false,
  bool isScrollControlled = false,
  bool ownClose = false,
}) {
  if (isMacOS) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: c.pal.canvas,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.pal.border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Stack(children: [
            // The room a sheet's drag handle takes, so its content sits as designed.
            Padding(padding: const EdgeInsets.only(top: 28), child: builder(c)),
            if (!ownClose)
              Positioned(
                top: 6,
                right: 6,
                child: IconButton(
                  tooltip: MaterialLocalizations.of(c).closeButtonTooltip,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(c).maybePop(),
                  icon: Icon(AppIcons.close, size: 16, color: c.pal.secondary),
                ),
              ),
          ]),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: showDragHandle,
    useSafeArea: useSafeArea,
    isScrollControlled: isScrollControlled,
    builder: builder,
  );
}

/// Asks for a day from [first] on, or null when cancelled. iOS: the system's wheels in a sheet, with [done] to take
/// them. Elsewhere: the Material calendar.
Future<DateTime?> pickDate(BuildContext context,
    {required DateTime initial, required DateTime first, required String done}) {
  final from = initial.isBefore(first) ? initial : first;
  if (!isIOS) {
    return showDatePicker(context: context, initialDate: initial, firstDate: from, lastDate: DateTime(initial.year + 5));
  }
  return _pickWheels(context, CupertinoDatePickerMode.date, initial, done: done, first: from);
}

/// Asks for a time of day, as [pickDate] does.
Future<TimeOfDay?> pickTime(BuildContext context, {required TimeOfDay initial, required String done}) async {
  if (!isIOS) return showTimePicker(context: context, initialTime: initial);
  final at = await _pickWheels(
      context, CupertinoDatePickerMode.time, DateTime(2000, 1, 1, initial.hour, initial.minute), done: done);
  return at == null ? null : TimeOfDay.fromDateTime(at);
}

Future<DateTime?> _pickWheels(BuildContext context, CupertinoDatePickerMode mode, DateTime initial,
    {required String done, DateTime? first}) {
  var at = initial;
  return showAppSheet<DateTime>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 216,
          child: CupertinoTheme(
            data: CupertinoThemeData(brightness: Theme.of(c).brightness),
            child: CupertinoDatePicker(
              mode: mode,
              initialDateTime: initial,
              minimumDate: first,
              use24hFormat: MediaQuery.alwaysUse24HourFormatOf(c),
              onDateTimeChanged: (v) => at = v,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: () => Navigator.pop(c, at), child: Text(done)),
          ),
        ),
      ]),
    ),
  );
}
