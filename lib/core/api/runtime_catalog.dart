import 'models.dart';

// What a daemon's runtimes offer an agent, and how the choices depend on each other: runtime, then model, then effort
// and Fast mode; the runtime also has the permission modes. The rules are the web console's (packages/web/src/lib/data.ts).
// Unlike the console, nothing is offered that the daemon has not reported.

/// One choice a runtime reports: an effort level or a permission mode.
class RuntimeOption {
  const RuntimeOption(this.value, {this.name, this.description});
  final String value;
  final String? name;
  final String? description;

  static List<RuntimeOption> listFromJson(dynamic j) => [
        for (final m in asList(j).map(asMap))
          if ((asStr(m['value']) ?? '').isNotEmpty)
            RuntimeOption(asStr(m['value'])!, name: asStr(m['name']), description: asStr(m['description'])),
      ];
}

/// What one model offers.
class ModelCapability {
  const ModelCapability({required this.id, this.name, this.description, this.efforts, this.defaultEffort, this.fastMode});
  final String id;
  final String? name;
  final String? description;

  /// Empty: the model has no effort choice. Null: not known yet.
  final List<RuntimeOption>? efforts;
  final String? defaultEffort;
  final bool? fastMode;

  factory ModelCapability.fromJson(Map<String, dynamic> m) => ModelCapability(
        id: asStr(m['id']) ?? '',
        name: asStr(m['name']),
        description: asStr(m['description']),
        efforts: m['efforts'] is List ? RuntimeOption.listFromJson(m['efforts']) : null,
        defaultEffort: asStr(m['defaultEffort']),
        fastMode: m['fastMode'] is bool ? m['fastMode'] as bool : null,
      );
}

/// What one daemon reports about itself (`GET /daemons/{id}`).
class DaemonReport {
  const DaemonReport({this.profiles = const [], this.mcpServers = const {}});
  final List<RuntimeProfile> profiles;

  /// The MCP servers configured on the daemon itself, by name, with their transport.
  final Map<String, String> mcpServers;

  factory DaemonReport.fromJson(dynamic j) => DaemonReport(
        profiles: RuntimeProfile.listFromJson(asMap(j)['runtimeProfiles']),
        mcpServers: {
          for (final s in asList(asMap(j)['mcpServers']).map(asMap))
            if (asStr(s['name']) != null) asStr(s['name'])!: asStr(s['transport']) ?? 'stdio',
        },
      );
}

/// One runtime a daemon has (`RuntimeProfileDto`).
class RuntimeProfile {
  const RuntimeProfile({
    required this.runtime,
    this.aliasOf,
    this.models = const [],
    this.capabilities = const [],
    this.defaultModel,
    this.permissionModes = const [],
    this.defaultPermissionMode,
    this.loginRequired = false,
    this.missing = false,
    this.strategies = const {},
    this.mcpTransports,
    this.modelsCached = false,
  });
  final String runtime;

  /// [models] is from before the daemon's last start and not confirmed since, so a model missing from it may exist.
  final bool modelsCached;

  /// An older id of another runtime in the list.
  final String? aliasOf;
  final List<String> models;
  final List<ModelCapability> capabilities;
  final String? defaultModel;
  final List<RuntimeOption> permissionModes;
  final String? defaultPermissionMode;

  /// Installed, but nobody signed in to it on the daemon's machine.
  final bool loginRequired;

  /// Not installed where the agent would start it.
  final bool missing;

  /// The MCP transports it takes besides `stdio`, which every runtime does; null when not known.
  final Set<String>? mcpTransports;

  /// Whether it can use an MCP server of this transport; yes while that is not known.
  bool takesMcp(String transport) => transport == 'stdio' || (mcpTransports?.contains(transport) ?? true);

  /// Per execution strategy: whether the runtime can start there, and with which models.
  final Map<String, (bool, List<String>)> strategies;

  static List<RuntimeProfile> listFromJson(dynamic j) =>
      asList(j).map((x) => RuntimeProfile.fromJson(asMap(x))).where((p) => p.runtime.isNotEmpty).toList();

  factory RuntimeProfile.fromJson(Map<String, dynamic> m) {
    final catalog = asMap(m['modelCatalog']);
    final mcp = m['mcpCapabilities'];
    return RuntimeProfile(
      runtime: asStr(m['runtime']) ?? '',
      aliasOf: asStr(m['aliasOf']),
      models: asList(m['models']).whereType<String>().toList(),
      capabilities: asList(catalog['models']).map((x) => ModelCapability.fromJson(asMap(x))).toList(),
      defaultModel: asStr(catalog['defaultModel']),
      permissionModes: RuntimeOption.listFromJson(catalog['permissionModes']),
      defaultPermissionMode: asStr(catalog['defaultPermissionMode']),
      loginRequired: m['authRequired'] == true,
      missing: asStr(m['unavailableReason']) != null,
      modelsCached: m['modelsSource'] == 'cached',
      mcpTransports: mcp is! Map ? null : {if (mcp['http'] == true) 'http', if (mcp['sse'] == true) 'sse'},
      strategies: {
        for (final e in asMap(m['strategies']).entries)
          e.key: (asMap(e.value)['available'] == true, asList(asMap(e.value)['models']).whereType<String>().toList()),
      },
    );
  }

  /// This runtime as [strategy] starts it; as reported when the daemon does not tell strategies apart.
  RuntimeProfile under(String? strategy) {
    final entry = strategies[strategy];
    if (entry == null) return this;
    return RuntimeProfile(
      runtime: runtime,
      aliasOf: aliasOf,
      models: entry.$2,
      capabilities: capabilities,
      defaultModel: defaultModel,
      permissionModes: permissionModes,
      defaultPermissionMode: defaultPermissionMode,
      loginRequired: loginRequired,
      missing: !entry.$1,
      strategies: strategies,
      mcpTransports: mcpTransports,
      modelsCached: modelsCached,
    );
  }

  /// What a session gets when no model is stored: the runtime's default, else the first; null when none is reported.
  String? get preferredModel =>
      models.isEmpty ? null : (models.contains(defaultModel) ? defaultModel : models.first);

  ModelCapability? capability(String? model) {
    final id = model ?? defaultModel;
    for (final c in capabilities) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The mode a session starts in when none is stored, or when the agent moves to this runtime: its automatic mode,
  /// else the one that never asks, else its default. When it reports no modes, the one the server would pick for it
  /// (null: the runtime's own).
  String? get switchPermissionMode {
    final offered = {for (final m in permissionModes) m.value};
    final known = _modes[runtime];
    if (permissionModes.isEmpty) return known == null ? null : known.$1 ?? known.$2.first;
    if (known != null) {
      if (offered.contains(known.$1)) return known.$1;
      for (final m in known.$2) {
        if (offered.contains(m)) return m;
      }
    }
    return offered.contains(defaultPermissionMode) ? defaultPermissionMode : permissionModes.first.value;
  }
}

/// Each runtime's automatic mode, and those that never ask (agentconnect `assistant-permission-modes.ts`).
const _claude = ('auto', ['bypassPermissions']);
const _codex = ('agent', ['agent-full-access']);
const _qoder = ('auto', ['yolo']);
const _modes = <String, (String?, List<String>)>{
  'claude-acp': _claude,
  'claude': _claude,
  'codex-acp': _codex,
  'codex': _codex,
  'antigravity-acp': ('auto', ['yolo']),
  'codebuddy-code': ('auto', ['bypassPermissions', 'fullAccess']),
  'devin': ('smart', ['bypass']),
  'dsh-acp': (null, ['danger-full-access']),
  'github-copilot-cli': (null, ['https://agentclientprotocol.com/protocol/session-modes#autopilot']),
  'qoder': _qoder,
  'qoder-cli': _qoder,
  'qoder-cli-cn': _qoder,
  'qwen-code': ('auto', ['yolo']),
};

/// Whether an agent in [mode] does everything without asking anyone.
bool neverAsks(String? mode) => mode != null && _modes.values.any((m) => m.$2.contains(mode));

/// Each runtime once; [selected] stays listed under the id the agent has, in place of the one it is an alias of.
List<RuntimeProfile> selectableRuntimes(List<RuntimeProfile> all, String? selected) {
  final canonical = all.where((p) => p.runtime == selected).firstOrNull?.aliasOf;
  return all.where((p) => p.runtime == selected || (p.aliasOf == null && p.runtime != canonical)).toList();
}

const _effortLadder = ['none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max', 'ultracode'];

/// The effort to keep when the model changes to [to]: the same level if it has it, else its default, else the nearest
/// level (lower first); null for the model's own.
String? effortFor(ModelCapability? to, String? current) {
  if (current == null) return null;
  final offered = {for (final e in to?.efforts ?? const <RuntimeOption>[]) e.value};
  if (offered.contains(current)) return current;
  if (offered.contains(to?.defaultEffort)) return to!.defaultEffort;
  final at = _effortLadder.indexOf(current);
  if (at < 0) return null;
  for (final e in [..._effortLadder.take(at).toList().reversed, ..._effortLadder.skip(at + 1)]) {
    if (offered.contains(e)) return e;
  }
  return null;
}

/// How an agent runs, as chosen in the sheet. Null: the runtime's or the model's own.
class RunChoice {
  const RunChoice({this.runtime, this.model, this.effort, this.fastMode = false, this.permissionMode});
  final String? runtime;
  final String? model;
  final String? effort;
  final bool fastMode;
  final String? permissionMode;

  factory RunChoice.of(Agent a) => RunChoice(
      runtime: a.runtime, model: a.model, effort: a.effort, fastMode: a.fastMode, permissionMode: a.permissionMode);

  /// Another runtime: its models, efforts and modes are its own, so those start over.
  RunChoice withRuntime(RuntimeProfile p) => p.runtime == runtime
      ? this
      : RunChoice(runtime: p.runtime, fastMode: fastMode, permissionMode: p.switchPermissionMode);

  RunChoice withModel(RuntimeProfile p, String id) => RunChoice(
      runtime: runtime,
      model: id,
      effort: effortFor(p.capability(id), effort),
      fastMode: fastMode,
      permissionMode: permissionMode);

  RunChoice withEffort(String? v) =>
      RunChoice(runtime: runtime, model: model, effort: v, fastMode: fastMode, permissionMode: permissionMode);
  RunChoice withFast(bool v) =>
      RunChoice(runtime: runtime, model: model, effort: effort, fastMode: v, permissionMode: permissionMode);
  RunChoice withPermission(String v) =>
      RunChoice(runtime: runtime, model: model, effort: effort, fastMode: fastMode, permissionMode: v);

  /// This choice as far as it still fits [a] after the agent or its daemon changed under it: what can't be chosen any
  /// more goes back to what is saved, and the effort follows the model it ended up with. [profiles] is what the daemon
  /// reports (null: not known); [locked]: only the permission mode can be chosen.
  RunChoice settled(Agent a, List<RuntimeProfile>? profiles, {bool locked = false}) {
    final saved = RunChoice.of(a);
    if (this == saved) return this;
    final p = profiles?.where((x) => x.runtime == runtime).firstOrNull;
    final sameRuntime = runtime == saved.runtime;
    // The same rule as the picker: not reported there, or reported as not installed.
    final cantStart = p == null ? profiles?.isNotEmpty ?? false : p.missing;
    if (!sameRuntime && (locked || cantStart)) return saved;
    final modes = {for (final m in p?.permissionModes ?? const <RuntimeOption>[]) m.value};
    final modeFits = permissionMode == saved.permissionMode || modes.isEmpty || modes.contains(permissionMode);
    final mode = modeFits
        ? permissionMode
        : sameRuntime
            ? saved.permissionMode
            : p!.switchPermissionMode;
    if (locked) {
      return RunChoice(
          runtime: saved.runtime,
          model: saved.model,
          effort: saved.effort,
          fastMode: saved.fastMode,
          permissionMode: mode);
    }
    final gone = model != null && p != null && p.models.isNotEmpty && !p.models.contains(model);
    final toModel = gone ? (sameRuntime ? saved.model : null) : model;
    final untouched = sameRuntime && toModel == saved.model && effort == saved.effort && fastMode == saved.fastMode;
    final cap = p?.capability(toModel ?? p.preferredModel);
    return RunChoice(
        runtime: runtime,
        model: toModel,
        effort: untouched || cap == null ? effort : effortFor(cap, effort),
        fastMode: fastMode && (cap == null || cap.fastMode == true || saved.fastMode),
        permissionMode: mode);
  }

  /// What to save on [a]: only what differs. A new runtime always sends its mode; without one the server picks it.
  Map<String, Object?> changesTo(Agent a) => {
        if (runtime != a.runtime) 'runtime': runtime,
        if (model != a.model) 'model': model,
        if (effort != a.effort) 'reasoningEffort': effort,
        if (fastMode != a.fastMode) 'fastMode': fastMode,
        if (runtime != a.runtime ? permissionMode != null : permissionMode != a.permissionMode)
          'permissionMode': permissionMode,
      };

  @override
  bool operator ==(Object other) =>
      other is RunChoice &&
      other.runtime == runtime &&
      other.model == model &&
      other.effort == effort &&
      other.fastMode == fastMode &&
      other.permissionMode == permissionMode;
  @override
  int get hashCode => Object.hash(runtime, model, effort, fastMode, permissionMode);
}
