import 'models.dart';

/// A model a runtime on a daemon offers: the id it is chosen by, and the name the runtime gives it.
class RuntimeModel {
  const RuntimeModel(this.id, {this.name, this.efforts, this.defaultEffort, this.fastMode});
  final String id;
  final String? name;

  /// The effort levels it offers, empty when it has none; null when the daemon doesn't say.
  final List<String>? efforts;
  final String? defaultEffort;
  final bool? fastMode;

  /// Reads one runtime profile: its `models`, named by its `modelCatalog` when the server has one.
  static List<RuntimeModel> listFromProfile(Map<String, dynamic> profile) {
    final known = {
      for (final m in asList(asMap(profile['modelCatalog'])['models']).map(asMap)) ?asStr(m['id']): m,
    };
    RuntimeModel model(String id, String? name) {
      final m = known[id] ?? const <String, dynamic>{};
      return RuntimeModel(id,
          name: asStr(m['name']) ?? name,
          efforts: m['efforts'] is List ? _values(m['efforts']) : null,
          defaultEffort: asStr(m['defaultEffort']),
          fastMode: m['fastMode'] is bool ? m['fastMode'] as bool : null);
    }

    return [
      for (final x in asList(profile['models']))
        if (x is String ? x : asStr(asMap(x)['id']) ?? asStr(asMap(x)['name']) case final String id when id.isNotEmpty)
          model(id, x is String ? null : asStr(asMap(x)['name'])),
    ];
  }
}

List<String> _values(dynamic options) => [
      for (final o in asList(options))
        if ((o is String ? o : asStr(asMap(o)['value'])) case final String v when v.isNotEmpty) v,
    ];

/// What a runtime on a daemon offers a conversation before its session reports anything itself.
class RuntimeOffer {
  const RuntimeOffer(
      {this.models = const [], this.defaultModel, this.permissionModes = const [], this.defaultPermissionMode});
  final List<RuntimeModel> models;

  /// What runs when no model is chosen.
  final String? defaultModel;
  final List<String> permissionModes;
  final String? defaultPermissionMode;

  static const none = RuntimeOffer();

  factory RuntimeOffer.fromProfile(Map<String, dynamic> profile) {
    final catalog = asMap(profile['modelCatalog']);
    return RuntimeOffer(
      models: RuntimeModel.listFromProfile(profile),
      defaultModel: asStr(catalog['defaultModel']),
      permissionModes: _values(catalog['permissionModes']),
      defaultPermissionMode: asStr(catalog['defaultPermissionMode']),
    );
  }

  /// What the model a session names offers (none named: the runtime's default); null when it isn't one of [models].
  RuntimeModel? model(String? reported) => switch (reported ?? defaultModel) {
        final id? => runtimeModelFor(id, models),
        null => null,
      };
}

String _slug(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

/// The offered model a runtime-reported id names (`claude-haiku-5-5` for `haiku`, "Haiku 5.5"); null when none does.
/// The web console's `catalogModelFor`.
RuntimeModel? runtimeModelFor(String reported, List<RuntimeModel> offered) {
  for (final m in offered) {
    if (m.id == reported) return m;
  }
  final id = _slug(reported);
  if (id.isEmpty) return null;
  for (final m in offered) {
    if (_slug(m.id.replaceFirst(RegExp(r'\[[^\]]*\]$'), '')) == id) return m;
    final name = _slug(m.name ?? '');
    if (name.isNotEmpty && (id == name || id.endsWith('-$name'))) return m;
  }
  return null;
}

/// How a conversation's model reads: the runtime's name for it, else its id.
String modelName(String reported, List<RuntimeModel> offered) {
  final m = runtimeModelFor(reported, offered);
  final name = m?.name ?? '';
  return name.isEmpty ? reported : name;
}
