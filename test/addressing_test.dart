import 'package:agentconnect/core/webchat/addressing.dart';
import 'package:flutter_test/flutter_test.dart';

// The console's conversation-addressing tests, ported.
void main() {
  group('wireMentions', () {
    test('passes typed mentions through untouched', () {
      expect(wireMentions(['a-primary', 'b-peer'], ['b-peer']), ['b-peer']);
    });

    test('materializes the standing mention as the whole roster on a bare multi-agent send', () {
      expect(wireMentions(['a-primary', 'b-peer'], []), ['a-primary', 'b-peer']);
    });

    test('stays empty for single-agent conversations', () {
      expect(wireMentions(['solo'], []), isEmpty);
    });
  });

  group('typedMentionIds', () {
    const named = [RosterName('a-id', 'AgentConnect'), RosterName('b-id', 'test')];

    test('narrows to the named participant', () {
      expect(typedMentionIds(named, '@test 你们是谁'), ['b-id']);
      expect(typedMentionIds(named, '@AgentConnect @test who are you'), ['a-id', 'b-id']);
    });

    test('reads a name through to its end whatever it ends in', () {
      const exotic = [RosterName('cjk', '研究助理'), RosterName('emoji', 'ops 🤖'), RosterName('punct', 'deploy!')];
      expect(typedMentionIds(exotic, '@研究助理 have a look'), ['cjk']);
      expect(typedMentionIds(exotic, 'ping @ops 🤖 please'), ['emoji']);
      expect(typedMentionIds(exotic, '@deploy! now'), ['punct']);
      expect(typedMentionIds(exotic, '@研究助理'), ['cjk']);
    });

    test('does not let a name run into the word after it', () {
      expect(typedMentionIds(named, '@testing the build'), isEmpty);
      expect(typedMentionIds(named, '@test你好'), isEmpty);
    });

    test('gives an ambiguous @ to the longest name that fits it', () {
      const prefixed = [RosterName('short', 'agent'), RosterName('long', 'agent-2')];
      expect(typedMentionIds(prefixed, '@agent-2 ship it'), ['long']);
      expect(typedMentionIds(prefixed, '@agent ship it'), ['short']);
    });

    test('wakes every participant answering to a shared display name', () {
      const twins = [RosterName('x', 'claude'), RosterName('y', 'Claude')];
      expect(typedMentionIds(twins, '@claude?'), ['x', 'y']);
    });

    test('ignores an @ welded to the word before it', () {
      expect(typedMentionIds(named, 'mail me at foo@test.dev'), isEmpty);
    });

    test('ignores participants with no usable name', () {
      expect(typedMentionIds([const RosterName('a-id', ' '), named[1]], '@test hi'), ['b-id']);
    });

    test('never narrows a single-agent conversation', () {
      expect(typedMentionIds(const [RosterName('solo', 'solo')], '@solo hi'), isEmpty);
    });

    test('names with regex characters match literally', () {
      const odd = [RosterName('a', 'a.b'), RosterName('b', 'c+d (x)')];
      expect(typedMentionIds(odd, '@aXb hi'), isEmpty);
      expect(typedMentionIds(odd, '@a.b and @c+d (x) hi'), ['a', 'b']);
    });
  });

  group('mentionRanges', () {
    test('marks the longest name at each @, in order', () {
      const roster = [RosterName('short', 'agent'), RosterName('long', 'agent-2'), RosterName('cjk', '研究助理')];
      const text = '@研究助理 and @agent-2, not foo@agent';
      expect(mentionRanges(roster, text), [(0, 5), (10, 18)]);
    });

    test('marks nothing in a single-agent conversation', () {
      expect(mentionRanges(const [RosterName('solo', 'solo')], '@solo'), isEmpty);
    });
  });

  group('mentionQueryAt', () {
    test('finds the run typed after the triggering @', () {
      expect(mentionQueryAt('hello @cla', 10), (start: 6, query: 'cla'));
      expect(mentionQueryAt('hi @', 4), (start: 3, query: ''));
    });

    test('ends the query at the first space', () {
      expect(mentionQueryAt('hi @agent typing more', 10), isNull);
    });

    test('ignores an @ welded to the word before it', () {
      expect(mentionQueryAt('mail me at foo@test.dev', 15), isNull);
      expect(mentionQueryAt('研究@', 3), isNull);
    });

    test('sees no query without an @', () {
      expect(mentionQueryAt('no at signs here', 5), isNull);
    });

    test('reads the caret position, not the end of the text', () {
      expect(mentionQueryAt('@agentconnect', 5), (start: 0, query: 'agen'));
    });

    test('takes a CJK query', () {
      expect(mentionQueryAt('看看 @研究', 6), (start: 3, query: '研究'));
    });
  });

  group('mentionSpanEnd', () {
    test('runs to the end of the token, past where the caret currently sits', () {
      expect(mentionSpanEnd('hello @al', 6), 9);
    });

    test('stops at the next space', () {
      expect(mentionSpanEnd('@bob says hi', 0), 4);
    });

    test('runs to the end of the text when the token is unterminated', () {
      expect(mentionSpanEnd('@bob', 0), 4);
    });
  });

  group('sendMentions', () {
    const roster = [RosterName('a', 'Alpha'), RosterName('b', 'Beta')];

    test("a picked skill's owner narrows while its token leads", () {
      expect(sendMentions(roster, '/review the diff', const CommandPick('b', 'review')), ['b']);
      expect(sendMentions(roster, '  /review', const CommandPick('b', 'review')), ['b']);
    });

    test('typed mentions come first and the owner is not repeated', () {
      expect(sendMentions(roster, '/review @Alpha too', const CommandPick('b', 'review')), ['a', 'b']);
      expect(sendMentions(roster, '/review @Beta', const CommandPick('b', 'review')), ['b']);
    });

    test('does not narrow once the token no longer leads, or the owner left', () {
      expect(sendMentions(roster, 'please /review', const CommandPick('b', 'review')), isEmpty);
      expect(sendMentions(roster, '/reviews', const CommandPick('b', 'review')), isEmpty);
      expect(sendMentions(const [RosterName('a', 'Alpha'), RosterName('c', 'Gamma')], '/review',
          const CommandPick('b', 'review')), isEmpty);
    });

    test('leadingCommandToken reads the leading /token only', () {
      expect(leadingCommandToken('  /code-review now'), 'code-review');
      expect(leadingCommandToken('hi /x'), isNull);
    });
  });
}
