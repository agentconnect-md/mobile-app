import 'models.dart';

/// An MCP server of the organization (`GET /orgs/{org}/mcp-providers`). An agent names it by [name].
class McpProvider {
  const McpProvider({required this.id, required this.name, this.connector = false, this.sign = McpSignIn.unknown});
  final String id;
  final String name;

  /// A connector from the console's catalog, rather than a server someone registered by its address.
  final bool connector;
  final McpSignIn sign;

  static List<McpProvider> listFromJson(dynamic j) => [
        for (final m in asList(j).map(asMap))
          if ((asStr(m['id']) ?? '').isNotEmpty && (asStr(m['name']) ?? '').isNotEmpty)
            McpProvider(
              id: asStr(m['id'])!,
              name: asStr(m['name'])!,
              connector: m['kind'] == 'open_connector',
              sign: switch (asStr(m['connectorStatus']) ?? asStr(asMap(m['oauth'])['status'])) {
                'connected' => McpSignIn.connected,
                'reauth_required' => McpSignIn.expired,
                'pending' => McpSignIn.pending,
                _ => McpSignIn.unknown,
              },
            ),
      ];
}

/// Where a server's own sign-in stands; [unknown] also for one that needs none.
enum McpSignIn { connected, pending, expired, unknown }

/// How a restriction sorts a server's tools.
enum McpToolGroup { readOnly, write, other }

/// What an agent may do with one tool.
enum McpToolAccess { allow, approval, ask, block }

class McpTool {
  const McpTool({required this.name, this.title, this.description, this.group = McpToolGroup.other});
  final String name;
  final String? title;
  final String? description;
  final McpToolGroup group;
}

/// The tools a server listed when it was last asked (`GET …/mcp-providers/{id}/tools`).
class McpToolCatalog {
  const McpToolCatalog({this.tools = const [], this.listed = false, this.failed = false});
  final List<McpTool> tools;

  /// It answered at least once.
  final bool listed;

  /// The last try failed; [tools] are from before.
  final bool failed;

  factory McpToolCatalog.fromJson(dynamic j) {
    final m = asMap(j);
    return McpToolCatalog(
      tools: [
        for (final t in asList(m['tools']).map(asMap))
          if ((asStr(t['name']) ?? '').isNotEmpty)
            McpTool(
              name: asStr(t['name'])!,
              title: asStr(t['title']),
              description: asStr(t['description']),
              group: switch (t['group']) {
                'readOnly' => McpToolGroup.readOnly,
                'write' => McpToolGroup.write,
                _ => McpToolGroup.other,
              },
            ),
      ],
      listed: m['fetchedAt'] != null,
      failed: m['failure'] != null,
    );
  }
}

/// An agent's restriction of one server: the tools it may use, and how. A tool in no list is blocked, also one the
/// server added after the restriction was saved.
class McpToolPolicy {
  const McpToolPolicy(
      {required this.providerId, this.allow = const {}, this.approval = const {}, this.ask = const {}});
  final String providerId;
  final Set<String> allow;
  final Set<String> approval;
  final Set<String> ask;

  McpToolAccess of(String tool) => allow.contains(tool)
      ? McpToolAccess.allow
      : approval.contains(tool)
          ? McpToolAccess.approval
          : ask.contains(tool)
              ? McpToolAccess.ask
              : McpToolAccess.block;

  factory McpToolPolicy.fromJson(dynamic j) {
    final m = asMap(j);
    Set<String> names(String k) => asList(m[k]).whereType<String>().toSet();
    return McpToolPolicy(
        providerId: asStr(m['providerId']) ?? '',
        allow: names('allowTools'),
        approval: names('approvalTools'),
        ask: names('askTools'));
  }
}

/// Why a server the agent is set to use is not usable by it.
enum McpGap { hidden, transport }

/// One line of an agent's MCP page.
class McpRow {
  const McpRow({required this.name, this.provider, this.onDaemon = false, this.gap});
  final String name;

  /// The organization's server of that name; null for one configured on the daemon, or not visible to this member.
  final McpProvider? provider;
  final bool onDaemon;
  final McpGap? gap;
}

/// What an agent can use, plus the [saved] names that no longer fit so they can be turned off: the organization's
/// servers this member sees and the daemon's own, as far as the runtime takes their transport. Those in use first.
List<McpRow> mcpRows({
  required List<String> saved,
  required List<McpProvider> providers,
  required Map<String, String> daemonServers,
  required bool Function(String transport) takes,
}) {
  final byName = {for (final p in providers) p.name: p};
  final rows = <McpRow>[];
  for (final name in {...saved, ...daemonServers.keys, ...byName.keys}) {
    final provider = byName[name], own = daemonServers[name];
    final known = provider != null || own != null;
    // The organization's servers reach the runtime through a proxy, over http.
    final fits = known && takes(own ?? 'http');
    if (!fits && !saved.contains(name)) continue;
    rows.add(McpRow(
      name: name,
      provider: provider,
      onDaemon: own != null,
      gap: fits
          ? null
          : known
              ? McpGap.transport
              : McpGap.hidden,
    ));
  }
  int rank(McpRow r) => saved.contains(r.name) ? 0 : 1;
  return rows..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}
