import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dsh_remote/dsh_remote.dart' as r;

const unresolved = "__pending__";

/// Together finishes its own reply and rejects the next native DSH step.
/// Keep the actual turn outcome intact. Only the redundant chat row is hidden.
bool togetherAnswered(r.SessionLogView events, r.TurnEndedEvent end) {
  if (end.reason.kind != 'blocked' ||
      end.reason.raw.keys.any((key) => key != 'kind') ||
      end.turn <= 0) {
    return false;
  }
  // A page can start in the middle of a turn. Never use the currently
  // selected agent or a reply from an older step to explain this ending.
  final tail = events.eventsFrom(end.seq - 2).takeWhile((e) => e.seq < end.seq);
  r.AssistantMessageEvent? reply;
  r.StepEndedEvent? closedStep;
  for (final e in tail) {
    if (e is r.AssistantMessageEvent) reply = e;
    if (e is r.StepEndedEvent && e.seq == end.seq - 1) closedStep = e;
  }
  if (reply == null ||
      reply.turn != end.turn ||
      reply.interrupted ||
      reply.seq != end.seq - (closedStep == null ? 1 : 2) ||
      (closedStep != null &&
          (closedStep.turn != end.turn || closedStep.step != reply.step))) {
    return false;
  }
  final message = reply.message;
  final source = message.source;
  final provider = source.provider;
  if (message.role != r.MessageRole.assistant ||
      source.kind != 'model' ||
      provider == null ||
      !provider.startsWith('federated/') ||
      message.isError ||
      message.parts.any((part) => part is r.ToolCallPart) ||
      message.text.trim().isEmpty) {
    return false;
  }
  final harness = provider.substring('federated/'.length);
  if (harness.isEmpty || harness == 'dsh' || harness.contains('/')) {
    return false;
  }
  // Remote strips replayState in compact snapshots and history pages. In
  // those frames require the complete reply → step/end → turn/end sequence.
  if (!source.raw.containsKey('replayState')) return closedStep != null;
  final replay = source.raw['replayState'];
  return replay is Map &&
      replay['schema'] == 'dsh.federated.replay.v1' &&
      replay['harness'] == harness &&
      replay['phase'] == 'final';
}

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
    this.efforts = const {},
    this.defaultEffort,
    this.rememberedEffort,
    this.effort,
    this.resetEffort = false,
  });
  final String engine, id, name;
  final String? provider, group;
  final Map<String, String> efforts;
  // Only effort is part of a session receipt. The other fields are picker
  // preferences and must never be used for the pre-send equality check.
  final String? defaultEffort, rememberedEffort, effort;
  // A model tap keeps Together's remembered level. Only an explicit reset
  // should send @native for the effort.
  final bool resetEffort;

  static bool validEffort(String id) =>
      id.length <= 64 && RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:+-]*$').hasMatch(id);
  static Map<String, String> _levels(Iterable<(String, String)> source) {
    final levels = <String, String>{};
    for (final (key, label) in source) {
      if (!validEffort(key)) continue;
      levels.putIfAbsent(
        key,
        () =>
            label.trim().isNotEmpty && label.length <= 64 ? label.trim() : key,
      );
      if (levels.length == 16) break;
    }
    return Map.unmodifiable(levels);
  }

  String labelFor(String level) => levelLabel(level, fallback: efforts[level]);
  static String levelLabel(String level, {String? fallback}) =>
      switch (level.toLowerCase()) {
        'off' || 'none' || 'disabled' => '关闭',
        'on' || 'enabled' => '开启',
        'minimal' || 'min' => '极低',
        'low' => '低',
        'medium' => '中',
        'high' => '高',
        'xhigh' || 'extra_high' => '极高',
        'max' => '最高',
        'ultra' => 'Ultra',
        'auto' || 'adaptive' => '自动',
        _ => fallback ?? level,
      };
  String? get effortLabel => effort == null ? null : labelFor(effort!);

  /// Pick an offered level without confusing another session's choice with
  /// the one actually committed for this conversation.
  String? preferredEffort(LaunchModel? selection) {
    if (same(selection)) {
      if (selection!.resetEffort) return null;
      if (efforts.containsKey(selection.effort)) return selection.effort;
    }
    if (efforts.containsKey(rememberedEffort)) return rememberedEffort;
    return efforts.containsKey(defaultEffort) ? defaultEffort : null;
  }

  LaunchModel withMemory(String? saved) => LaunchModel(
    engine,
    id,
    name,
    provider: provider,
    group: group,
    efforts: efforts,
    defaultEffort: defaultEffort,
    effort: effort,
    resetEffort: resetEffort,
    rememberedEffort: efforts.containsKey(saved) ? saved : null,
  );

  LaunchModel withEffort(String? level, {bool reset = false}) => LaunchModel(
    engine,
    id,
    name,
    provider: provider,
    group: group,
    efforts: efforts,
    defaultEffort: defaultEffort,
    rememberedEffort: rememberedEffort,
    effort: level,
    resetEffort: reset && level == null,
  );
  // Favorite identity stays independent from the per-session choice.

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

  static LaunchModel? inherited(Object? data) {
    final model = parse(data);
    if (model == null ||
        data is! Map ||
        model.engine == 'dsh' && model.provider == null) {
      return null;
    }
    final value = data['effort'];
    return model.withEffort(
      value is String && validEffort(value) ? value : null,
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
              efforts: _levels(entry.efforts.map((e) => (e.id, e.name))),
              defaultEffort: entry.defaultEffort,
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
      final levels = _levels([
        if (row['reasoningEfforts'] case final List options)
          for (final opt in options.whereType<Map>())
            if (opt['id'] case final String key)
              (key, opt['name'] is String ? opt['name'] as String : key),
      ]);
      results.putIfAbsent(
        id,
        () => LaunchModel(
          engine,
          id,
          label is String && label.trim().isNotEmpty ? label.trim() : id,
          efforts: levels,
          rememberedEffort: levels.containsKey(row['rememberedEffort'])
              ? row['rememberedEffort']
              : null,
          defaultEffort: levels.containsKey(row['defaultReasoningEffort'])
              ? row['defaultReasoningEffort']
              : null,
        ),
      );
    }
    return results.values.toList();
  }
}

typedef Call = Future<Object?> Function(String, Map<String, Object?>);

class Routing {
  const Routing(this.agent, this.available, {this.model, this.effort});
  final String? model, effort;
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
      effort: view['selected']['effort'] is String
          ? view['selected']['effort']
          : null,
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
    String? effort,
    bool resetEffort = false,
  }) async {
    if (effort != null &&
            (model == null ||
                !LaunchModel.validEffort(effort) ||
                resetEffort) ||
        resetEffort && target == 'dsh') {
      throw const Issue('这个模型不支持所选思考强度。');
    }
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
    final clear = resetEffort || reset && before.effort != null;
    if (before.agent == target &&
        (clear
            ? before.effort == null
            : effort == null || before.effort == effort) &&
        (reset
            ? before.model == null
            : model == null || before.model == model)) {
      return before;
    }
    final result = await call('commands/execute', {
      'agentId': id,
      'line': [
        '/harness',
        target,
        if (reset || resetEffort && model == null) '@native' else ?model,
        if (clear) '@native' else ?effort,
      ].join(' '),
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
    if (clear && actual.effort != null ||
        effort != null && actual.effort != effort) {
      throw const Issue('电脑没有确认思考强度，请重新选择。');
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
