import 'package:markdown/markdown.dart' as md;

/// GitHub-flavored Markdown as the app reads it everywhere: only `~~text~~` strikes. A single tilde is how a range is
/// written (`200~300`), so it stays as typed, like the web console's `singleTilde: false`.
final md.ExtensionSet appMarkdown = _doubleTildesOnly(md.ExtensionSet.gitHubFlavored);

/// The same with GitHub's emoji shortcodes, for an agent's thinking.
final md.ExtensionSet _emojiMarkdown = _doubleTildesOnly(md.ExtensionSet.gitHubWeb);

md.ExtensionSet _doubleTildesOnly(md.ExtensionSet set) => md.ExtensionSet(
      set.blockSyntaxes,
      [for (final s in set.inlineSyntaxes) s is md.StrikethroughSyntax ? _DoubleTildeSyntax() : s],
    );

class _DoubleTildeSyntax extends md.StrikethroughSyntax {
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    if (match[0]!.length == 2) return super.onMatch(parser, match);
    // Any other run of tildes is text.
    parser.advanceBy(match[0]!.length);
    return false;
  }
}

/// How a chat row of [platform] is read, as the web console picks a row's renderer: the syntax, and the text with
/// Slack's own `~text~` spelled `~~text~~`. Every platform reads that way (web chat and an unknown one too) but
/// Mattermost, which writes standard Markdown, and Google Chat, which itself strikes a pair of single tildes.
/// [emoji] also reads emoji shortcodes (`:tada:`).
(md.ExtensionSet, String) chatMarkdown(String text, {String? platform, bool emoji = false}) {
  final syntax = emoji ? _emojiMarkdown : appMarkdown;
  return switch (platform) {
    'googlechat' => (emoji ? md.ExtensionSet.gitHubWeb : md.ExtensionSet.gitHubFlavored, text),
    'mattermost' => (syntax, text),
    _ => (syntax, doubleSlackTildes(text)),
  };
}

/// Code, whose tildes are never touched: ``` and ~~~ fences and inline spans.
final _code = RegExp(r'```[\s\S]*?```|^ {0,3}~~~[\s\S]*?^ {0,3}~~~|`[^`\n]*`', multiLine: true);

/// A URL, kept whole, or `~strike~` between spaces or punctuation. Any other tilde is a range (`200~300`, `5%~-3%`)
/// or a path.
final _strike = RegExp(
    r'https?:\/\/[^\s<>|)]+|(?<![^\s\p{P}]|[%\\/])~(?![\s~])([^~\n]*[^~\s\\])~(?![^\s\p{P}])',
    unicode: true);

/// Slack's `~text~` as Markdown's `~~text~~` (the console's `slackToMarkdown`); code and links are left alone.
String doubleSlackTildes(String text) {
  if (!text.contains('~')) return text;
  // Code is set aside behind NUL marks, so a strike may still span it.
  final code = <String>[];
  final masked = text.replaceAllMapped(_code, (m) {
    code.add(m[0]!);
    return '\u0000${code.length - 1}\u0000';
  });
  return masked
      .replaceAllMapped(_strike, (m) => m[1] == null ? m[0]! : '~~${m[1]}~~')
      .replaceAllMapped(RegExp('\u0000(\\d+)\u0000'), (m) {
    final i = int.tryParse(m[1]!);
    return i != null && i < code.length ? code[i] : m[0]!;
  });
}
