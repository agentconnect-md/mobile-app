import 'models.dart';

/// A model a runtime on a daemon offers: the id it is chosen by, and the name the runtime gives it.
class RuntimeModel {
  const RuntimeModel(this.id, {this.name});
  final String id;
  final String? name;

  /// Reads one runtime profile: its `models`, named by its `modelCatalog` when the server has one.
  static List<RuntimeModel> listFromProfile(Map<String, dynamic> profile) {
    final names = {
      for (final m in asList(asMap(profile['modelCatalog'])['models']).map(asMap))
        ?asStr(m['id']): asStr(m['name']),
    };
    return [
      for (final x in asList(profile['models']))
        if (x is String ? x : asStr(asMap(x)['id']) ?? asStr(asMap(x)['name']) case final String id when id.isNotEmpty)
          RuntimeModel(id, name: names[id] ?? (x is String ? null : asStr(asMap(x)['name']))),
    ];
  }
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
