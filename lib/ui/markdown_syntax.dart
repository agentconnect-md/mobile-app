import 'package:markdown/markdown.dart' as md;

/// GitHub-flavored Markdown as the app reads it everywhere: only `~~text~~` strikes. A single tilde is how a range is
/// written (`200~300`), so it stays as typed, like the web console's `singleTilde: false`.
final md.ExtensionSet appMarkdown = _withTildes(md.ExtensionSet.gitHubFlavored, _TildeSyntax());

final _slack = _withTildes(md.ExtensionSet.gitHubFlavored, _TildeSyntax(slack: true));

// The same with GitHub's emoji shortcodes, for an agent's thinking.
final _emoji = _withTildes(md.ExtensionSet.gitHubWeb, _TildeSyntax());
final _slackEmoji = _withTildes(md.ExtensionSet.gitHubWeb, _TildeSyntax(slack: true));

/// How a chat row of [platform] is read, as the web console picks a row's renderer. Slack's own `~text~` strikes too on
/// every platform (web chat and an unknown one included) but Mattermost, which writes standard Markdown, and Google
/// Chat, which itself strikes a pair of single tildes. [emoji] also reads emoji shortcodes (`:tada:`).
md.ExtensionSet chatMarkdown({String? platform, bool emoji = false}) => switch (platform) {
      'googlechat' => emoji ? md.ExtensionSet.gitHubWeb : md.ExtensionSet.gitHubFlavored,
      'mattermost' => emoji ? _emoji : appMarkdown,
      _ => emoji ? _slackEmoji : _slack,
    };

md.ExtensionSet _withTildes(md.ExtensionSet set, _TildeSyntax tildes) => md.ExtensionSet(
      set.blockSyntaxes,
      [for (final s in set.inlineSyntaxes) s is md.StrikethroughSyntax ? tildes : s],
    );

/// `~~text~~`, and with [slack] the console's rule for `~text~`: on one line, between spaces or punctuation. Any other
/// tilde is text: a range (`200~300`, `5%~-3%`) or a path. The parser takes code and link targets before this sees them.
class _TildeSyntax extends md.StrikethroughSyntax {
  _TildeSyntax({this.slack = false});
  final bool slack;

  /// Where the last `~` that may open a strike ends, while nothing has closed it.
  final _open = Expando<int>();

  static final _edge = RegExp(r'[\s\p{P}]', unicode: true);
  static final _space = RegExp(r'\s');
  static final _inUrl = RegExp(r'https?:\/\/[^\s<>|)]*$');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final length = match[0]!.length;
    if (length != 1) _open[parser] = null;
    if (length == 2) return super.onMatch(parser, match);
    if (length == 1 && slack && _single(parser)) return true;
    parser.advanceBy(length);
    return false;
  }

  bool _single(md.InlineParser parser) {
    final source = parser.source;
    final at = parser.pos;
    final before = at == 0 ? '\n' : source[at - 1];
    final after = at + 1 == source.length ? '\n' : source[at + 1];
    final open = _open[parser];
    final closes = open != null &&
        open < at &&
        !_space.hasMatch(before) &&
        before != r'\' &&
        _edge.hasMatch(after) &&
        !source.substring(open, at).contains('\n');
    final opens = !closes &&
        !_space.hasMatch(after) &&
        _edge.hasMatch(before) &&
        !const {'%', r'\', '/'}.contains(before) &&
        !_inUrl.hasMatch(source.substring(source.lastIndexOf('\n', at) + 1, at));
    if (!opens && !closes) return false;
    _open[parser] = opens ? at + 1 : null;
    final node = md.Text('~');
    parser
      ..pushDelimiter(_SingleTilde(node, this, canOpen: opens))
      ..addNode(node);
    return true;
  }
}

/// One `~` of Slack's `~text~`. The parser pairs only delimiters of one [char], so it is not `~`: a single tilde never
/// pairs with one of `~~`.
class _SingleTilde implements md.DelimiterRun {
  _SingleTilde(this.node, this.syntax, {required this.canOpen});

  @override
  md.Text node;
  @override
  final md.DelimiterSyntax syntax;
  @override
  final bool canOpen;
  @override
  bool get canClose => !canOpen;
  @override
  int get char => 0;
  @override
  int get length => node.text.length;
  @override
  bool isActive = true;
  @override
  bool get allowIntraWord => false;
  @override
  final List<md.DelimiterTag> tags = [md.DelimiterTag('del', 1)];
}
