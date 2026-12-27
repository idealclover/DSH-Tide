import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;

const unresolved = "__pending__";
const agents = <String, String>{
  'dsh': 'DeepSeek Harness',
  'codex': 'Codex',
  'antigravity': 'Antigravity CLI',
  'claude': 'Claude Code',
  'opencode': 'OpenCode',
  'cursor': 'Cursor',
  'copilot': 'Copilot',
  'grok': 'Grok',
  'kimi': 'Kimi',
  'zcode': 'ZCode',
};
String agentName(String? id) => id == unresolved
    ? '待确认'
    : id == null
    ? '沿用电脑'
    : agents[id] ?? id;

class Issue implements Exception {
  const Issue(this.message);
  final String message;
}

/// A model is scoped to the exact engine (and, for DSH, provider). Model
/// names are display text. Only catalog identifiers may reach the command.
class LaunchModel {
  const LaunchModel(
    this.engine,
    this.id,
    this.name, {
    this.provider,
    this.group,
  });
  final String engine, id, name;
  final String? provider, group;
  bool same(LaunchModel? other) =>
      other != null &&
      engine == other.engine &&
      id == other.id &&
      provider == other.provider;

  String get key => jsonEncode([engine, provider, id]);
  static LaunchModel? parse(Object? value) {
    if (value is! Map) return null;
    final engine = value['engine'], id = value['id'], name = value['name'];
    if (engine is! String ||
        !agents.containsKey(engine) ||
        id is! String ||
        id.isEmpty ||
        (engine == 'dsh' ? id.length > 256 : !validToken(id))) {
      return null;
    }
    return LaunchModel(
      engine,
      id,
      name is String && name.isNotEmpty ? name : id,
      provider: engine == 'dsh' && value['provider'] is String
          ? value['provider']
          : null,
      group: value['group'] is String ? value['group'] : null,
    );
  }

  static bool validToken(String id) =>
      id.isNotEmpty &&
      id.length <= 256 &&
      !RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(id) &&
      !const {'default', 'plan', '@native'}.contains(id);
  static List<LaunchModel> native(r.ModelCatalog catalog) => [
    for (final group in catalog.groups)
      if (group.id.isNotEmpty &&
          (catalog.routableProviders.isEmpty ||
              catalog.routableProviders.contains(group.id)))
        for (final entry in group.models)
          if (entry.id.isNotEmpty)
            LaunchModel(
              'dsh',
              entry.id,
              entry.name.isEmpty ? entry.id : entry.name,
              provider: group.id,
              group: group.name,
            ),
  ];
  static List<LaunchModel> external(String engine, Object? data) {
    if (data is! Map || data['available'] != true || data['models'] is! List) {
      throw const Issue('电脑暂时无法获取模型。请检查这个 Agent 是否已登录，或使用默认模型。');
    }
    final results = <String, LaunchModel>{};
    for (final row in (data['models'] as List).whereType<Map>()) {
      final id = row['id'], label = row['name'];
      if (id is! String || !validToken(id)) continue;
      results.putIfAbsent(
        id,
        () => LaunchModel(
          engine,
          id,
          label is String && label.trim().isNotEmpty ? label.trim() : id,
        ),
      );
    }
    return results.values.toList();
  }
}

typedef Call = Future<Object?> Function(String, Map<String, Object?>);

class Routing {
  const Routing(this.agent, this.available, {this.model});
  final String? model;
  final String agent;
  final List<String> available;
  static Routing? parse(Object? view) {
    if (view is! Map ||
        view['selected'] is! Map ||
        view['providers'] is! List) {
      return null;
    }
    final current = view['selected']['harness'];
    if (current is! String || current.isEmpty) return null;
    final ids = (view['providers'] as List)
        .whereType<Map>()
        .map((item) => item['id'])
        .toSet();
    return Routing(
      current,
      [
        for (final id in agents.keys)
          if (id != 'dsh' && ids.contains(id)) id,
      ],
      model: view['selected']['model'] is String
          ? view['selected']['model']
          : null,
    );
  }
}

class Together {
  Together(this.call);
  final Call call;
  Future<r.SessionProjections> snapshot(String id) async =>
      r.SessionProjections.fromJson(
        await call('session/projections', {
          'request': {'sessionId': id},
        }),
      );

  Future<Routing?> read(String id) async =>
      Routing.parse((await snapshot(id)).values['federatedHarness']);

  Future<Routing> select(
    String id,
    String target, {
    String? model,
    bool reset = false,
  }) async {
    if (reset && (model != null || target == 'dsh')) {
      throw const Issue('这个助手不支持重置模型。');
    }
    if (model != null && (target == 'dsh' || !LaunchModel.validToken(model))) {
      throw const Issue('模型标识无效，请重新选择。');
    }
    if (!agents.containsKey(target)) throw const Issue('请选择电脑提供的 Agent。');
    final before = await read(id);
    if (before == null ||
        (target != 'dsh' && !before.available.contains(target))) {
      throw const Issue('请先在电脑上启用这个助手。');
    }
    if (before.agent == target &&
        (reset
            ? before.model == null
            : model == null || before.model == model)) {
      return before;
    }
    final result = await call('commands/execute', {
      'agentId': id,
      'line': reset
          ? '/harness $target @native'
          : model == null
          ? '/harness $target'
          : '/harness $target $model',
      'submittedAttachments': <Object>[],
    });
    if (result is! Map ||
        result['result'] is! Map ||
        result['result']['kind'] != 'success') {
      throw const Issue('切换没有成功。请确认电脑已启用这个 Agent，且当前轮次已经结束。');
    }
    final actual = await read(id);
    if (actual == null ||
        actual.agent != target ||
        reset && actual.model != null ||
        model != null && actual.model != model) {
      throw const Issue('电脑没有确认这次切换，消息未发送。');
    }
    return actual;
  }
}

/// Must match the Host's digest of the exact engine + opaque native ID.
/// Titles, directories and dates never participate in matching.
String bindingTag(String engine, String sessionId) =>
    sha256.convert(utf8.encode(jsonEncode([engine, sessionId]))).toString();

Set<String>? readTags(Object? data) {
  if (data is! List ||
      !data.every(
        (item) => item is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(item),
      )) {
    return null;
  }
  return data.cast<String>().toSet();
}
