import 'dart:async';
import 'dart:math';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/foundation.dart';
import 'catalog.dart';
import 'session_search.dart';
import 'chat_preview.dart';
import 'alerts.dart';
import 'session_flow.dart';
import 'files.dart' show splitUploads;
import 'direct_recovery.dart';
import 'quota.dart';
import 'favorites.dart';
import 'outgoing.dart';
import 'together.dart';
export 'together.dart';

String _errorCode(Object error) => switch (error) {
  r.PairingException e => e.code,
  r.RemoteConnectException e => e.code,
  r.DshRemoteException e => e.code,
  r.DshCarrierRefusedException e => e.code,
  r.RemoteApiException e => e.code,
  r.RemoteRpcException e => e.code,
  r.RemoteFailure e => e.code,
  r.DshTransportException(:final cause) => switch (cause) {
    r.RemoteRpcException e => e.code,
    r.RemoteFailure e => e.code,
    TimeoutException _ => 'RPC_TIMEOUT',
    _ => 'CONNECTION_FAILED',
  },
  r.DshCarrierLostException _ || r.DshClosedException _ => 'TRANSPORT_CLOSED',
  TimeoutException _ => 'RPC_TIMEOUT',
  _ => '',
};

bool transientConnectionError(Object error) => const {
  'CONNECTION_FAILED',
  'RPC_TIMEOUT',
  'HEARTBEAT_TIMEOUT',
  'TRANSPORT_CLOSED',
  'CLIENT_CLOSED',
  'CONNECTION_NOT_FOUND',
  'SLOW_CONSUMER',
  'RELAY_UNAVAILABLE',
  'HOST_OFFLINE',
}.contains(_errorCode(error));

String explain(Object error) {
  if (error is Issue) return error.message;
  final code = _errorCode(error);
  return switch (code) {
    'PAIRING_SCAN_INVALID' => '请使用 DSH Remote 生成的配对二维码或链接。',
    'PAIRING_EXPIRED' ||
    'PAIRING_CODE_REJECTED' ||
    'PAIRING_CANCELLED' => '本次配对已结束，请在电脑上重新生成二维码。',
    'PAIRING_UNSUPPORTED' => '这台服务器不支持扫码，请改用账号连接。',
    'PAIRING_ACCOUNT_CONFLICT' => '设备上已有其他账号，请先退出。',
    'ACCOUNT_AUTH_REQUIRED' ||
    'DEVICE_REVOKED' ||
    'DEVICE_NOT_FOUND' => '登录已失效，请重新连接电脑。',
    'PEER_IDENTITY_MISMATCH' ||
    'PAIRING_IDENTITY_MISMATCH' => '电脑身份已改变，已停止连接。请核实后重新配对。',
    'HOST_OFFLINE' => '电脑不在线，请确认 DSH 和 Remote 正在运行。',
    'METHOD_NOT_ALLOWED' ||
    'method-not-found' ||
    'gateway/method-not-found' => '电脑尚未开放这个功能，请在潮信管理页检查 DSH 和 Remote 版本。',
    'session/queue-item-not-found' ||
    'queue-item-not-found' => '这条消息已被处理或取消，队列已变化。',
    'session/steer-unavailable' => '本轮已结束，请检查队列。',
    'RATE_LIMITED' => '请求过于频繁，请稍后再试。',
    'HOST_NOT_TRUSTED' => '尚未确认电脑身份。',
    'HARNESS_VERSION_INCOMPATIBLE' => '电脑上的 DSH 或 Remote 版本不兼容。',
    'CONNECTION_REPLACED' => '同一设备已在别处连接。',
    'CONNECTION_FAILED' ||
    'TRANSPORT_CLOSED' ||
    'CLIENT_CLOSED' => '与电脑的连接已中断。',
    'RPC_TIMEOUT' || 'HEARTBEAT_TIMEOUT' => '等待电脑响应超时。',
    'CONNECTION_NOT_FOUND' => '这条连接已失效，需要重新连接。',
    'SLOW_CONSUMER' => '消息同步较慢，请稍后重试。',
    'RELAY_UNAVAILABLE' => '中继暂时不可用，请稍后再试。',
    'session/not-found' => '会话已不存在，请返回列表刷新。',
    'INVALID_CREDENTIALS' || 'UNAUTHORIZED' => '登录失败，请检查账号和密码。',
    _ =>
      error is FormatException || error is ArgumentError
          ? '地址格式不正确，请检查服务器地址。'
          : (code.isEmpty ? '无法确认结果，请检查网络和电脑连接。' : '请求未完成（$code），请检查电脑端。'),
  };
}

/// The prompt has not been dispatched. A retry is a user decision.
class UnsentPrompt extends Issue {
  const UnsentPrompt() : super('连接有变化，消息未发送。草稿已保留。');
}

/// Reading records are owned by DSH. Only the stream may change our copy.
class ReadState {
  final int completed, read;
  final bool manual, failed;
  const ReadState(
    this.completed,
    this.read, {
    this.manual = false,
    this.failed = false,
  });
  bool get unread => manual || completed > read;
  static ReadState? parse(Map m) {
    if (m['completedTurn'] is! int ||
        m['readTurn'] is! int ||
        m['manualUnread'] is! bool) {
      return null;
    }
    return ReadState(
      m['completedTurn'],
      m['readTurn'],
      manual: m['manualUnread'],
      failed: m['failed'] == true,
    );
  }
}

class ReadFeed {
  bool ready = false;
  Map<String, ReadState> records = {};
  void accept(Object? frame) {
    if (frame is! Map) return;
    void put(Map<String, ReadState> target, Object? item) {
      if (item is! Map || item['sessionId'] is! String) return;
      final record = ReadState.parse(item);
      if (record != null) target[item['sessionId']] = record;
    }

    if (frame['type'] == 'baseline' && frame['items'] is List) {
      final next = <String, ReadState>{};
      for (final m in frame['items']) {
        put(next, m);
      }
      records = next;
      ready = true;
    } else if (ready && frame['type'] == 'changed') {
      put(records, frame['state']);
    }
  }

  Map<String, Object> payload(String id, String action, {int? visibleTurn}) {
    if (!ready) throw const Issue('正在同步已读状态，请稍后再试。');
    final known = records[id]?.completed ?? 0;
    return {
      'sessionId': id,
      'action': {
        'type': action,
        if (action != 'unread')
          'throughTurn': visibleTurn == null ? known : min(known, visibleTurn),
      },
    };
  }
}

/// If the management plugin supplies tags, keep all independent external
/// conversations. Missing bindings are never evidence of a duplicate.
Set<String> foldedCopies(Iterable<Topic> rows) {
  final owners = rows.where((e) => e.native == null).toList();
  if (owners.isEmpty) return {};

  final tags = owners.expand((e) => e.tags ?? const <String>{}).toSet();
  return {
    for (final row in rows)
      if (row.native != null &&
          tags.contains(bindingTag(row.native!, row.nativeId)))
        row.id,
  };
}

/// Source identifies the conversation owner; the selected engine can change.
/// Only accept a recognised Remote prefix or explicit backend, never a title.
String? nativeAgent(String id, [String? origin]) {
  final index = id.indexOf(':');
  final prefix = index > 0 ? id.substring(0, index) : origin;
  if (prefix == 'acp' || prefix == 'agy') return 'antigravity';
  if (prefix == null || prefix == 'dsh' || prefix == 'harness') return null;
  if (agents.containsKey(prefix) ||
      ['pi', 'hermes', 'gemini', 'qwen'].contains(prefix)) {
    return prefix;
  }
  return null;
}

class Topic {
  final String id, title, folder;
  final DateTime time;
  final List<r.TodoItem> todos;
  final bool busy;
  final String? agent;
  final String? original;
  String? get native => nativeAgent(id, original);
  String get engine => native ?? agent ?? unresolved;
  final Set<String>? tags;
  String get nativeId =>
      id.contains(':') ? id.substring(id.indexOf(':') + 1) : id;
  const Topic(
    this.id,
    this.title,
    this.folder,
    this.time, {
    this.busy = false,
    this.todos = const [],
    this.agent,
    this.original,
    this.tags,
  });
  Topic update({
    String? agent,
    bool? busy,
    List<r.TodoItem>? todos,
    String? title,
    DateTime? time,
  }) => Topic(
    id,
    title ?? this.title,
    folder,
    time ?? this.time,
    agent: agent ?? this.agent,
    original: original,
    tags: tags,
    busy: busy ?? this.busy,
    todos: todos ?? this.todos,
  );
}

class Task {
  final String id, label;
  final Object? request;
  final bool active;
  const Task(this.id, this.label, {this.request, this.active = false});
  String? get eventId => switch (request) {
    r.ApprovalRequest a => a.eventId,
    r.UserQuestionRequest q => q.eventId,
    _ => null,
  };
  String get kind => request is r.ApprovalRequest
      ? '待批准'
      : request != null
      ? '待回复'
      : active
      ? '进行中'
      : '待办';
}

String shortPath(String? path) =>
    (path ?? '')
        .split(RegExp(r'[/\\]'))
        .where((s) => s.isNotEmpty)
        .lastOrNull ??
    '默认目录';

String connectionMode(r.RemoteConnectionState? value, {required bool online}) {
  if (!online) return '重连中';
  if (value == null) return '识别中';
  if (!value.isConnected) {
    return switch (value.phase) {
      r.RemoteConnectionPhase.failed || r.RemoteConnectionPhase.closed => '已断开',
      r.RemoteConnectionPhase.connecting => '连接中',
      _ => '重连中',
    };
  }
  return switch (value.transport) {
    'lan' => '局域网直连',
    'p2p' => 'P2P 直连',
    'turn' => 'TURN 中继',
    'relay' => 'Relay 中继',
    _ => '识别中',
  };
}

enum ReconnectStage { quiet, restoring, slow, stopped }

class Desk extends ChangeNotifier {
  Desk(
    this.hostName, {
    this.client,
    this.account,
    this.host,
    this.attachmentScope,
    this.signOut,
    this.alerts,
    this.demo = false,
    this.showExtra = false,
    this.saveExtra,
    this.splitPreferred = true,
    this.saveSplit,
    String? lastWorkspace,
    this.saveWorkspace,
    List<LaunchModel> initialFavorites = const [],
  }) : _newProject = lastWorkspace,
       _favorites = ModelFavorites(initialFavorites) {
    _scope = (
      query: '',
      engine: '',
      workspace: '',
      tab: 'all',
      extra: showExtra,
    );
    if (client != null) {
      together = Together(
        (method, args) =>
            client!.rpc.call(method, args, const Duration(seconds: 8)),
      );
    }
  }
  final String hostName;
  final TideAlerts? alerts;
  final bool demo;
  bool showExtra, splitPreferred;
  final Future<void> Function(bool)? saveExtra, saveSplit;
  Future<void> setExtras(bool value) async {
    if (showExtra == value) return;
    await saveExtra?.call(value);
    showExtra = value;
    emit();
  }

  Future<void> setSplit(bool value) async {
    if (splitPreferred == value) return;
    splitPreferred = value;
    emit();
    await saveSplit?.call(value);
  }

  String? _newAgent, _newProject;
  LaunchModel? newModel;
  String? get newAgent => _newAgent;
  set newAgent(String? value) {
    if (value != _newAgent) newModel = null;
    _newAgent = value;
  }

  final _catalogs = <String, List<LaunchModel>>{};
  final sessionModels = <String, LaunchModel>{};
  // An external CLI can set an effort while keeping the model implicit.
  // Do not invent a model ID for it or send one back to the computer.
  final _implicitEffort = <String, String>{};
  String? implicitEffortLabel(String id) {
    final level = _implicitEffort[id];
    return level == null ? null : LaunchModel.levelLabel(level);
  }

  LaunchModel? nativeDefault, inheritedModel;
  LaunchModel? get computerModel =>
      available(inheritedModel?.engine) ? inheritedModel : null;
  ModelFavorites _favorites;
  List<LaunchModel> get favorites => _favorites.visible(availableAgents);
  final pinned = <String>{};
  final recentVisits = <String>[];
  List<r.SessionSummary> _suggestionRows = [];
  Iterable<Topic> get suggestions => demo || _suggestionRows.isEmpty
      ? topics.take(12)
      : _suggestionRows.map((s) => find(s.sessionId)).whereType<Topic>();
  List<String> get availableAgents => [
    for (final id in agents.keys)
      if (id == 'dsh' || enabled.contains(id)) id,
  ];
  bool available(String? engine) =>
      engine == null || engine == 'dsh' || enabled.contains(engine);
  void visited(String id) {
    recentVisits.remove(id);
    recentVisits.insert(0, id);
    if (recentVisits.length > 24) recentVisits.removeLast();
  }

  Future<void> pin(String id, bool value) async {
    if (!online || needsAccess) throw const Issue('请先连接电脑。');
    if (demo) {
      if (value) {
        pinned.add(id);
      } else {
        pinned.remove(id);
      }
    } else {
      final ids = value
          ? await client!.pinSession(id)
          : await client!.unpinSession(id);
      if (_closed) return;
      pinned
        ..clear()
        ..addAll(ids);
      _syncSoon(fresh: false);
    }
    emit();
  }

  final r.RemoteAccount? account;
  final r.RemoteHost? host;
  final String? attachmentScope;
  final r.DshClient? client;
  final Future<void> Function(bool revoke)? signOut;
  late final Together together;
  final feed = ReadFeed();
  final recentMessages = RecentMessages();
  bool mayPreview(String id) =>
      !_closed &&
      !demo &&
      !needsAccess &&
      !failed &&
      client?.mux.state != r.DshConnectionState.unauthorized &&
      client?.mux.state != r.DshConnectionState.closed &&
      !_archive.contains(id) &&
      find(id) != null;

  final drafts = <String, String>{};
  final _attachments = <String, List<DraftFile>>{};
  final uploads = <String, String>{};
  List<DraftFile> filesFor(String id) => _attachments[id] ?? const [];
  // A draft and an in-flight envelope never share ownership of a file.
  // Creating a new chat widget must not create a second submission slot.
  final _sending = <String, OutgoingDraft>{};
  final _held = <String, OutgoingDraft>{};
  final _sendIssues = <String, String>{};
  bool sending(String id) => _sending.containsKey(id);
  OutgoingDraft? heldDraft(String id) => _held[id];
  String? sendIssue(String id) => _sendIssues[id];
  void dismissSendIssue(String id) {
    if (!_held.containsKey(id)) _sendIssues.remove(id);
    emit();
  }

  void resolveDraft(String id, OutgoingDraft draft, {required bool restore}) {
    if (_closed || !identical(_held[id], draft)) return;
    _held.remove(id);
    if (restore) {
      final text = [
        draft.text,
        drafts[id] ?? '',
      ].where((s) => s.isNotEmpty).join('\n\n');
      if (text.isNotEmpty) drafts[id] = text;
      if (draft.files.isNotEmpty) {
        _attachments[id] = [...draft.files, ...filesFor(id)];
      }
    } else {
      draft.release();
    }
    _sendIssues.remove(id);
    emit();
  }

  bool get hasDrafts =>
      drafts.isNotEmpty ||
      _attachments.isNotEmpty ||
      _sending.isNotEmpty ||
      _held.isNotEmpty;
  bool hasDraft(String id) => drafts.containsKey(id) || filesFor(id).isNotEmpty;
  void attach(String id, List<DraftFile> picked) {
    if (picked.isEmpty) return;
    if (_closed) {
      for (final f in picked) {
        unawaited(f.release());
      }
      return;
    }
    _attachments[id] = [...filesFor(id), ...picked];
    emit();
  }

  void unattach(String id, DraftFile item) {
    final files = _attachments[id];
    if (files == null || !files.remove(item)) return;
    unawaited(item.release());
    if (files.isEmpty) _attachments.remove(id);
    emit();
  }

  void moveAttachments(String to) {
    final files = _attachments.remove('');
    if (files != null) _attachments[to] = files;
  }

  void clearAttachments(String id) {
    for (final file in _attachments.remove(id) ?? const <DraftFile>[]) {
      unawaited(file.release());
    }
  }

  final Map<String, String> selected = {};
  final List<String> enabled = [];
  bool togetherReady = false, discovering = false;
  List<Topic> topics = [];
  final localWorkspaces = <String, String>{};
  final Future<void> Function(String)? saveWorkspace;
  final _awaitingFirstSend = <String>{};
  bool _workspacesReady = false;
  bool get workspacesReady => _workspacesReady;
  List<r.Workspace> _spaces = const [];
  List<r.Workspace> get spaces => _spaces;
  set spaces(List<r.Workspace> value) {
    // Never redirect a draft to the remaining project after a deletion.
    final canSelectOnly =
        _newProject == null && (_spaces.isEmpty || !hasDraft(''));
    _spaces = List.unmodifiable(
      value.where((w) => w.workspaceId.trim().isNotEmpty),
    );
    _workspacesReady = true;
    if (canSelectOnly && _spaces.length == 1) {
      _newProject = _spaces.single.workspaceId;
    }
  }

  bool hasWorkspace(String? id) =>
      id != null && spaces.any((w) => w.workspaceId == id);
  // Keep a missing selection distinct from a first visit, including on restart.
  String? get newProject => hasWorkspace(_newProject) ? _newProject : null;
  set newProject(String? id) => _newProject = id;
  bool get projectMissing => _newProject != null && newProject == null;
  Map<String, String> _labels = {};
  final _spaceIds = <String, String>{};
  String? workspaceOf(String id) {
    if (demo) {
      return localWorkspaces[id] ??
          spaces
              .where((w) => w.sessionIds.contains(id))
              .firstOrNull
              ?.workspaceId;
    }
    return _spaceIds[id] ?? localWorkspaces[id];
  }

  void _indexSpaces() {
    _spaceIds.clear();
    final labels = <String, String>{};
    for (final w in spaces) {
      final label = w.title.isEmpty ? shortPath(w.path) : w.title;
      for (final id in w.sessionIds) {
        labels[id] = label;
        _spaceIds[id] = w.workspaceId;
      }
    }
    _labels = labels;
  }

  List<Task> requests = [];
  bool online = true, loading = true, readUnsupported = false;
  String? problem;
  final _subs = <StreamSubscription>[];
  final _archive = <String>{};
  // A chat outside the current page or workspace can still need attention.
  // Only explicit child or removal events make it ineligible.
  final _unlisted = <String>{};
  bool _hidden(String id) => _archive.contains(id) || _unlisted.contains(id);
  bool searchable(String id) => !isBackgroundSession(id) && !_hidden(id);
  Stream<SearchFrame> search(String query, List<String> seen) =>
      searchSessions(client!, query, seen);
  bool _child(r.SessionSummary s) => s.isSubagent || s.parentSessionId != null;

  List<r.SessionSummary> _rows = [];
  final _hints = <String, r.SessionProjections>{};
  final _selectionSeq = <String, int>{};
  final _running = <String, bool>{};
  final _activity = <String, DateTime>{};
  bool _closed = false, _refreshAgain = false;
  final _known = <String, Topic>{};
  CatalogFilter _scope = allTopics;
  PageCursor? _next;
  bool needsAccess = false;
  List<String> knownEngines = [];
  int? unreadCount;
  bool fetchingMore = false, filtering = false;
  String? moreProblem;
  int _generation = 0;
  Timer? _scopeTimer;
  bool get hasMore => _next != null;

  // Called on layout so that folding, removing a workspace, and an external
  // change of the duplicate preference all invalidate the same query.
  void applyFilters({
    required String query,
    required String tab,
    String? engine,
    String? workspace,
  }) {
    if (demo || _closed || client == null) return;
    final value = (
      query: String.fromCharCodes(query.runes.take(256)),
      tab: tab,
      engine: engine ?? '',
      workspace: workspace ?? '',
      extra: showExtra,
    );
    if (value == _scope) return;
    final typing = _scope.query != value.query;
    // A slow previous page must not hold the new query hostage. Its
    // response and completion handler are both fenced by _abandonPage.
    _abandonPage();
    _scope = value;
    filtering = true;
    problem = null;
    _next = null;
    moreProblem = null;
    _scopeTimer = Timer(Duration(milliseconds: typing ? 220 : 0), () {
      if (!_closed) refresh(fresh: false);
    });
  }

  Timer? _debounce, _feedRetry;
  StreamSubscription? _reader;
  int _readGen = 0;
  Future<void>? _fetch;
  void emit() {
    if (!_closed) notifyListeners();
  }

  Topic? find(String id) => demo
      ? topics.where((s) => s.id == id).firstOrNull
      : _known[id] ?? topics.where((s) => s.id == id).firstOrNull;
  ReadState state(String id) => feed.records[id] ?? const ReadState(0, 0);
  // Agent checklists are informational; only a live waterfall needs the user.
  List<Task> get tasks => List.unmodifiable(requests);
  bool get canRead => online && feed.ready;
  int connectionEpoch = 0;
  Timer? _offlineTimer;
  DirectRecovery? _direct;
  bool _foreground = true;

  void setForeground(bool value) {
    if (_foreground == value || _closed) return;
    _foreground = value;
    if (!online) {
      _resetReconnectNotice();
      emit();
    }
    alerts?.foreground = value;
    if (value && alerts?.enabled == true) {
      unawaited(alerts!.checkPermission().then((_) => emit()));
    }
    if (!value) {
      _direct?.stop();
    } else if (online) {
      _direct?.start();
    }
  }

  bool get failed =>
      link?.phase == r.RemoteConnectionPhase.failed ||
      link?.phase == r.RemoteConnectionPhase.closed;
  ReconnectStage _notice = ReconnectStage.quiet;
  ReconnectStage get reconnectStage => online
      ? ReconnectStage.quiet
      : failed
      ? ReconnectStage.stopped
      : _notice;

  // UI time belongs to one visible wait. Transport retries continue on their
  // own schedule. Neither time in the background nor a previous retry counts.
  void _resetReconnectNotice({bool manual = false}) {
    _offlineTimer?.cancel();
    _notice = ReconnectStage.quiet;
    if (online || !_foreground || _closed) return;

    void restoring() {
      _notice = ReconnectStage.restoring;
      _offlineTimer = Timer(Duration(seconds: manual ? 12 : 9), () {
        _notice = ReconnectStage.slow;
        emit();
      });
    }

    if (manual) {
      restoring();
    } else {
      _offlineTimer = Timer(const Duration(seconds: 3), () {
        restoring();
        emit();
      });
    }
  }

  Future<void>? _wake;
  int _wakeEpoch = 0;
  DateTime? _wakeStarted;
  DateTime? _startedPage;
  String? workspaceProblem;
  final _metadata = <String, StreamSubscription>{};
  final _retries = <String, Timer>{};
  int _metaEpoch = 0;
  void _stopMetadata() {
    _workspacesReady = false;
    _metaEpoch++;
    for (final timer in _retries.values) {
      timer.cancel();
    }
    _retries.clear();
    for (final sub in _metadata.values) {
      unawaited(sub.cancel());
    }
    _metadata.clear();
  }

  void _watch<T>(
    String name,
    Stream<T> Function() open,
    void Function(T) receive,
  ) {
    final epoch = _metaEpoch;
    var failures = 0;
    bool current() => !_closed && online && _metaEpoch == epoch;
    void subscribe() {
      if (!current()) return;
      void failed([Object? error]) {
        if (!current()) return;
        _metadata.remove(name);
        _retries.remove(name)?.cancel();
        failures++;
        if (name == 'workspace') {
          _workspacesReady = false;
          if (failures >= 2) workspaceProblem = '工作区暂未同步';
          emit();
        }
        _retries[name] = Timer(
          Duration(seconds: min(12, 1 << min(4, failures - 1))),
          subscribe,
        );
      }

      try {
        _metadata[name] = open().listen(
          (event) {
            if (!current()) return;
            failures = 0;
            if (name == 'workspace') workspaceProblem = null;
            receive(event);
          },
          onDone: failed,
          onError: failed,
          cancelOnError: true,
        );
      } catch (e) {
        failed(e);
      }
    }

    subscribe();
  }

  void _abandonPage() {
    _generation++;
    _fetch = null;
    _startedPage = null;
    fetchingMore = false;
    _refreshAgain = false;
    _scopeTimer?.cancel();
    _debounce?.cancel();
    _debounce = null;
    _refreshIndex = false;
  }

  r.RemoteConnectionState? link;
  bool get onRelay => link?.transport == 'relay' || link?.transport == 'turn';
  // An RPC error may be delivered ahead of the asynchronous mux state change.
  bool get linkReady =>
      online &&
      !_closed &&
      (client == null || client!.mux.state == r.DshConnectionState.connected) &&
      (client?.remoteCarrier == null ||
          client!.remoteCarrier!.session?.isClosed == false);

  Future<bool> checkReadConnection() async {
    if (!linkReady || !_foreground) return false;
    final carrier = client?.remoteCarrier;
    if (carrier == null) return true;
    final session = carrier.session;
    try {
      await carrier.probe(timeout: const Duration(seconds: 1));
    } on Exception {
      // A closed channel will signal the mux. A live one can reissue a read.
    }
    return linkReady && _foreground && identical(session, carrier.session);
  }

  String? get recoveryDetail {
    final carrier = client?.carrier;
    if (!online || !onRelay || carrier is! r.RemoteTunnelCarrier) return null;
    if (_direct?.trying == true) return '正在尝试恢复直连';
    return switch (carrier.directAttemptPhase) {
      'offer' => '暂未收到直连握手回复',
      'answer' => '未能应用直连响应',
      'empty' => '手机未获得直连地址',
      'ice' => '未能建立直连通道',
      'pair' => '未能确认直连线路',
      'activate' || 'drain' => '直连切换尚未完成',
      _ => null,
    };
  }

  String? get responseLabel {
    final carrier = client?.remoteCarrier;
    if (!online ||
        link?.isConnected != true ||
        carrier?.session?.transport != link?.transport) {
      return null;
    }
    final response = carrier?.lastResponse;
    if (response == null) return null;
    final ms = (response.inMicroseconds / 1000).round();
    return ms < 1 ? '<1 ms' : '$ms ms';
  }

  String get connection => !online
      ? failed
            ? '连接已断开'
            : '重连中'
      : demo
      ? '离线体验'
      : connectionMode(link, online: online);

  void start() {
    final c = client!;
    alerts?.hidden = _hidden;
    final carrier = c.carrier;
    if (carrier is r.RemoteTunnelCarrier) {
      link = carrier.state;
      _subs.add(carrier.probeUpdates.listen((_) => emit()));
      _direct = DirectRecovery(carrier, changed: emit);
      if (_foreground && online) _direct!.start();
      _subs.add(
        carrier.states.listen((state) {
          if (host != null && host!.id != state.hostId) return;
          link = state;
          emit();
        }),
      );
    }
    _subs.add(
      c.mux.states.listen((s) {
        if (_closed) return;
        if (s == r.DshConnectionState.unauthorized ||
            s == r.DshConnectionState.closed) {
          recentMessages.clear();
        }
        final wasOnline = online;
        online = s == r.DshConnectionState.connected;
        if (online == wasOnline) {
          emit();
          return;
        }
        _wake = null;
        _resetReconnectNotice();
        workspaceProblem = null;
        problem = moreProblem = null;
        if (!online) {
          _direct?.stop();
          _abandonPage();
          _stopMetadata();
          feed.ready = false;
          _readGen++;
          _reader?.cancel();
          _feedRetry?.cancel();
          requests = [];
          _running.clear();
          _activity.clear();
        } else {
          connectionEpoch++;
          if (_foreground) _direct?.start();
          _beginMetadata();
          _listenRead();
          _pending();
          refresh();
        }
        emit();
      }),
    );
    _subs.add(
      c.hostEvents.listen(
        (event) {
          _pending();
          switch (event) {
            case r.SessionStatusEvent e:
              _running[e.sessionId] = e.running;
              if (find(e.sessionId) == null || _scope.tab == 'running') {
                _syncSoon();
              }
            case r.SessionActivityEvent e:
              _activity[e.sessionId] = e.updatedAt;
              if (find(e.sessionId) == null) _syncSoon();
            case r.SessionRemovedEvent e:
              _unlisted.add(e.sessionId);
              alerts?.pruneHidden();
              recentMessages.remove(e.sessionId);
              _rows.removeWhere((row) => row.sessionId == e.sessionId);
              _known.remove(e.sessionId);
              _hints.remove(e.sessionId);
              _selectionSeq.remove(e.sessionId);
              _implicitEffort.remove(e.sessionId);
              selected.remove(e.sessionId);
              sessionModels.remove(e.sessionId);
              recentVisits.remove(e.sessionId);
              _receipts.remove(e.sessionId);
              pinned.remove(e.sessionId);
              _suggestionRows.removeWhere((s) => s.sessionId == e.sessionId);
              localWorkspaces.remove(e.sessionId);
              _awaitingFirstSend.remove(e.sessionId);
              _syncSoon();
            case r.SessionAddedEvent e:
              final id = e.summary.sessionId;
              if (_child(e.summary)) {
                _unlisted.add(id);
                alerts?.pruneHidden();
              } else {
                _unlisted.remove(id);
              }
              _syncSoon();
            case r.SessionErrorEvent e:
              if (!isBackgroundSession(e.sessionId) && !_hidden(e.sessionId)) {
                problem = '电脑端报告会话执行失败，请打开对应会话查看。';
              }
            default:
              break;
          }
          _project();
        },
        onError: (_) {
          _syncSoon();
        },
      ),
    );
    _beginMetadata();
    _listenRead();
    _pending();
    refresh();
  }

  void _beginMetadata() {
    final c = client!;
    _watch('workspace', c.watchWorkspaces, (e) {
      switch (e) {
        case r.WorkspaceBaseline b:
          spaces = b.workspaces;
          pinned
            ..clear()
            ..addAll(b.pinnedSessionIds);
          _archive
            ..clear()
            ..addAll(b.archivedSessionIds);
        case r.WorkspaceUpsert u:
          spaces = [
            for (final w in spaces)
              if (w.workspaceId == u.workspace.workspaceId) u.workspace else w,
            if (!hasWorkspace(u.workspace.workspaceId)) u.workspace,
          ];
          if (_scope.workspace.isNotEmpty) _syncSoon();
        case r.WorkspaceRemoved x:
          spaces = spaces.where((w) => w.workspaceId != x.workspaceId).toList();
        case r.WorkspacePinnedUpdate p:
          pinned
            ..clear()
            ..addAll(p.pinnedSessionIds);
          _syncSoon(fresh: false);
        case r.WorkspaceArchivedUpdate u:
          _archive
            ..clear()
            ..addAll(u.archivedSessionIds);
          _syncSoon();
        default:
          break;
      }
      if (e is r.WorkspaceBaseline || e is r.WorkspaceArchivedUpdate) {
        alerts?.pruneHidden();
        _archive.forEach(recentMessages.remove);
      }
      _indexSpaces();
      _project();
    });
    _watch('control', c.watchSessionControl, (e) {
      switch (e) {
        case r.SessionControlBaseline b:
          _hints
            ..clear()
            ..addAll(b.projections);
          for (final entry in b.projections.entries) {
            if (!_acceptSelection(entry.key, entry.value.asOfSeq)) continue;
            _takeRouting(
              entry.key,
              Routing.parse(entry.value.values['federatedHarness']),
            );
            _takeNativeModel(entry.key, entry.value);
          }
        case r.SessionControlProjection p:
          if (![
            'title',
            'todos',
            'sessionListMetadata',
            'federatedHarness',
            'modelSelection',
            'tideLinks',
          ].contains(p.key)) {
            return;
          }
          final selection =
              p.key == 'federatedHarness' || p.key == 'modelSelection';
          if (selection && !_acceptSelection(p.sessionId, p.seq)) return;
          final before = _selection(p.sessionId);
          if (p.key == 'federatedHarness') {
            _takeRouting(p.sessionId, Routing.parse(p.value));
            if (_scope.engine.isNotEmpty) _syncSoon();
          }
          final prev = _hints[p.sessionId] ?? findRow(p.sessionId)?.projections;
          _hints[p.sessionId] = r.SessionProjections(p.seq, {
            ...?prev?.values,
            p.key: p.value,
          });
          if (selection) {
            _takeNativeModel(p.sessionId, _hints[p.sessionId]!);
            if (before != _selection(p.sessionId)) _syncSoon(fresh: false);
          }
      }
      _project();
    });
  }

  r.SessionSummary? findRow(String id) =>
      _rows.where((x) => x.sessionId == id).firstOrNull;
  void _pending() {
    requests = [];
    for (final event in client!.mux.pendingRequests) {
      switch (event) {
        case r.ApprovalRequestedEvent(:final request):
          requests.add(
            Task(
              request.sessionId,
              request.describe('zh-CN'),
              request: request,
            ),
          );
        case r.UserQuestionRequestedEvent(:final request):
          requests.add(
            Task(
              request.sessionId,
              request.questions.firstOrNull?.question ?? '需要你回复',
              request: request,
            ),
          );
        default:
          break;
      }
    }
    alerts?.requests([
      for (final task in requests)
        if (task.eventId != null)
          (
            id: task.id,
            request: task.eventId,
            kind: task.request is r.ApprovalRequest
                ? AlertKind.approval
                : AlertKind.question,
          ),
    ]);
  }

  void _listenRead() {
    _feedRetry?.cancel();
    _reader?.cancel();
    final gen = ++_readGen;
    feed.ready = false;
    void lost([Object? error]) {
      if (_closed || gen != _readGen) return;
      feed.ready = false;
      readUnsupported = error is r.DshRemoteException;
      if (readUnsupported) alerts?.baselineReady();
      if (online && !readUnsupported) {
        _feedRetry = Timer(const Duration(seconds: 4), _listenRead);
      }
      emit();
    }

    try {
      _reader = client!.mux
          .open('sessionStatus/follow', {})
          .items
          .listen(
            (frame) {
              if (gen != _readGen) return;
              readUnsupported = false;
              feed.accept(frame);
              if (alerts != null && feed.ready && frame is Map) {
                void observe(String id, ReadState state) {
                  alerts!.read(
                    id,
                    state.completed,
                    state.read,
                    failed: state.failed,
                  );
                }

                if (frame['type'] == 'baseline') {
                  feed.records.forEach(observe);
                  alerts!.baselineReady();
                } else if (frame['type'] == 'changed' &&
                    frame['state'] is Map) {
                  final id = frame['state']['sessionId'];
                  if (id is String && feed.records.containsKey(id)) {
                    observe(id, feed.records[id]!);
                  }
                }
              }
              if (frame is Map &&
                  frame['type'] == 'changed' &&
                  (hasMore || _scope.tab == 'unread' || unreadCount != null)) {
                _syncSoon(fresh: false);
              }
              emit();
            },
            onDone: lost,
            onError: lost,
            cancelOnError: true,
          );
    } catch (e) {
      lost(e);
    }
  }

  Future<void> mark(String id, String action, {int? through}) async {
    if (!canRead) throw const Issue('已读状态尚未同步。');
    final args = feed.payload(id, action, visibleTurn: through);
    await client!.rpc.call('sessionStatus/mark', args);
  }

  void _project() {
    topics = [];
    final seen = <String>{};
    final extra = _suggestionRows.where((s) => !_rows.contains(s)).toSet();
    for (final s in _rows.followedBy(_suggestionRows)) {
      final id = s.sessionId;
      if (id.isEmpty ||
          !seen.add(id) ||
          _child(s) ||
          id.startsWith('fedsa-') ||
          _hidden(id)) {
        continue;
      }
      final hint = _hints[id];
      final title =
          (hint?.title ??
                  s.projections.title ??
                  (s.raw['title'] is String ? s.raw['title'] as String : ''))
              .trim();
      final busy = _running[id] ?? s.running;
      if ((hint?.blank ?? s.blank) &&
          !busy &&
          title.isEmpty &&
          !hasDraft(id) &&
          !_sending.containsKey(id) &&
          !_held.containsKey(id)) {
        continue;
      }
      final topic = Topic(
        id,
        title.isEmpty ? '新会话' : title,
        _labels[id] ?? shortPath(s.cwd),
        _activity[id] ?? s.updatedAt,
        busy: busy,
        todos: hint?.todos ?? s.projections.todos ?? [],
        agent: selected[id],
        original: s.origin,
        tags: readTags(
          hint?.values.containsKey('tideLinks') == true
              ? hint!.values['tideLinks']
              : s.projections.values['tideLinks'],
        ),
      );
      if (!extra.contains(s)) topics.add(topic);
      _known[id] = topic;
    }
    topics.sort((a, b) {
      final byTime = b.time.compareTo(a.time);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    emit();
  }

  bool _refreshIndex = false;
  void _syncSoon({bool fresh = true}) {
    _refreshIndex |= fresh;
    _debounce ??= Timer(const Duration(milliseconds: 650), () {
      _debounce = null;
      final rebuild = _refreshIndex;
      _refreshIndex = false;
      refresh(fresh: rebuild);
    });
  }

  Future<void> refresh({bool fresh = true}) {
    if (_closed || demo || !online) return Future.value();
    if (_fetch != null) {
      _refreshAgain = true;
      return _fetch!;
    }
    return _begin(more: false, fresh: fresh);
  }

  Future<void> loadMore() {
    if (_closed || demo || !online || !hasMore || filtering || _fetch != null) {
      return Future.value();
    }
    return _begin(more: true, fresh: false);
  }

  Future<void> _begin({required bool more, required bool fresh}) {
    fetchingMore = more;
    moreProblem = null;
    final generation = _generation;
    _startedPage = DateTime.now();
    late final Future<void> job;
    job = _load(generation, more: more, fresh: fresh).whenComplete(() {
      if (!identical(job, _fetch)) return;
      _startedPage = null;
      _fetch = null;
      fetchingMore = false;
      if (_closed) return;
      emit();
      if (_refreshAgain && online) {
        _refreshAgain = false;
        if (filtering) {
          unawaited(refresh());
        } else {
          _syncSoon();
        }
      }
    });
    _fetch = job;
    if (more) emit();
    return job;
  }

  Future<void> _load(
    int generation, {
    required bool more,
    required bool fresh,
  }) async {
    bool stale() => _closed || generation != _generation || !online;
    try {
      final page = await CatalogPage.read(
        (name, args) =>
            client!.rpc.call(name, args, const Duration(seconds: 24)),
        _scope,
        after: more ? _next : null,
        fresh: fresh,
      );
      if (stale()) return;
      final keepTail =
          !filtering && !more && _rows.length > pageSize && page.next != null;
      final existing = _rows;
      final merged = <String, r.SessionSummary>{
        if (more || keepTail)
          for (final row in existing) row.sessionId: row,
        for (final row in page.rows) row.sessionId: row,
      };
      _rows = merged.values.toList();
      if (!keepTail) _next = page.next;
      needsAccess = false;
      if (!more) {
        _suggestionRows = page.suggestions;
        _favorites = ModelFavorites(page.favorites);
        inheritedModel = page.inherited;
      }
      knownEngines = page.engines;
      unreadCount = page.unread;
      togetherReady = page.providers != null;
      if (page.providers != null) {
        enabled
          ..clear()
          ..addAll(page.providers!);
      } else {
        enabled.clear();
      }
      for (final row in page.rows.followedBy(_suggestionRows)) {
        final value = row.raw['engine'];
        final hint = _hints[row.sessionId];
        if (value is String &&
            (hint?.values['federatedHarness'] == null ||
                hint!.asOfSeq < row.projections.asOfSeq)) {
          selected[row.sessionId] = value;
        }
      }
      _accept([
        ...page.rows,
        ..._suggestionRows.where((row) => !page.rows.contains(row)),
      ]);
    } catch (e) {
      if (stale()) return;
      if (unavailableExtension(e)) {
        needsAccess = true;
        recentMessages.clear();
        problem = null;
        _next = null;
        unreadCount = null;
        _rows = [];
        _known.clear();
        topics = [];
        _suggestionRows = [];
        enabled.clear();
        _favorites = ModelFavorites(const []);
        inheritedModel = null;
      } else if (more) {
        moreProblem = explain(e);
      } else {
        problem = explain(e);
      }
      loading = false;
      filtering = false;
      emit();
    }
  }

  void _accept(List<r.SessionSummary> rows) {
    for (final row in rows) {
      if (_child(row)) _unlisted.add(row.sessionId);
      final old = _hints[row.sessionId];
      final list = row.projections;
      if (old != null &&
          list.asOfSeq >= old.asOfSeq &&
          row.projectionsKind != 'cached') {
        _hints[row.sessionId] = r.SessionProjections(list.asOfSeq, {
          ...old.values,
          ...list.values,
        });
      }
      if (old?.values.containsKey('federatedHarness') != true ||
          (row.projectionsKind != 'cached' && list.asOfSeq >= old!.asOfSeq)) {
        _takeRouting(
          row.sessionId,
          Routing.parse(row.projections.values['federatedHarness']),
        );
      }
    }
    alerts?.pruneHidden();
    loading = filtering = false;
    problem = null;
    _pending();
    _project();
  }

  (String?, String?, String?) _selection(String id) => (
    selected[id],
    sessionModels[id]?.key,
    sessionModels[id]?.effort ?? _implicitEffort[id],
  );

  // An older RPC can finish after a live projection. Several keys from the
  // same journal event intentionally share a sequence number.
  bool _acceptSelection(String id, int seq) {
    if (seq < 0) return true;
    if (seq < (_selectionSeq[id] ?? -1)) return false;
    _selectionSeq[id] = seq;
    return true;
  }

  LaunchModel _model(String engine, String id, [String? provider]) =>
      _catalogs[engine]
          ?.where((m) => m.id == id && m.provider == provider)
          .firstOrNull ??
      LaunchModel(engine, id, id, provider: provider);

  void _rememberSessionModel(
    String id,
    LaunchModel model,
    String? effort, {
    bool reset = false,
  }) {
    final before = sessionModels[id];
    final cleared =
        reset ||
        (model.same(before) &&
            (before!.resetEffort || before.effort != null && effort == null));
    sessionModels[id] = model.withEffort(effort, reset: cleared);
  }

  void _takeNativeModel(String id, r.SessionProjections view) {
    if ((selected[id] ?? 'dsh') != 'dsh' ||
        !view.values.containsKey('modelSelection')) {
      return;
    }
    final info = view.nextModel;
    if (info == null) {
      sessionModels.remove(id);
      return;
    }
    _rememberSessionModel(
      id,
      _model('dsh', info.model, info.provider),
      info.reasoningEffort,
    );
  }

  void _takeRouting(String id, Routing? route) {
    if (route == null) return;
    // A session projection may include registered but absent adapters.
    // Only the Host discovery result populates the picker.
    if (selected[id] != route.agent) sessionModels.remove(id);
    selected[id] = route.agent;
    _implicitEffort.remove(id);
    if (route.agent != 'dsh') {
      if (route.model == null) {
        sessionModels.remove(id);
        final level = route.effort;
        if (level != null && LaunchModel.validEffort(level)) {
          _implicitEffort[id] = level;
        }
      } else {
        _rememberSessionModel(
          id,
          _model(route.agent, route.model!),
          route.effort,
        );
      }
    }
  }

  Future<void> discover() async {
    if (demo || discovering || _closed) return;
    discovering = true;
    emit();
    try {
      await refresh();
    } finally {
      discovering = false;
      emit();
    }
  }

  // Model discovery starts Together's native quota probe. Read its independent
  // result after the catalog is usable. A slow provider cannot block selection.
  Future<List<Allowance>> allowance(String engine) async {
    if (!online || !enabled.contains(engine) || engine == 'dsh') {
      return const [];
    }
    try {
      Future<Object?> read() => client!.rpc.call('tideMobile/models', {
        'request': {'engine': engine, 'refresh': false, 'quotaOnly': true},
      }, const Duration(seconds: 8));
      var result = await read();
      if (result is Map && result['refreshing'] == true) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (_closed || !online || !enabled.contains(engine)) return const [];
        result = await read();
      }
      return Allowance.parse(result);
    } catch (_) {
      return const [];
    }
  }

  Future<List<LaunchModel>> _nativePreferences(List<LaunchModel> rows) async {
    if (!togetherReady || rows.isEmpty) return rows;
    final offered = rows.where((row) => row.efforts.length > 1).toList();
    if (offered.isEmpty) return rows;
    final saved = <String, String>{};
    try {
      for (int start = 0; start < offered.length; start += 256) {
        final group = offered.sublist(start, min(start + 256, offered.length));
        final answer = await client!.rpc.call('tideMobile/models', {
          'request': {
            'engine': 'dsh',
            'refresh': false,
            'native': [
              for (final model in group)
                {'provider': model.provider, 'id': model.id},
            ],
          },
        }, const Duration(seconds: 3));
        if (answer is! Map || answer['efforts'] is! List) return rows;
        final values = answer['efforts'] as List;
        if (values.length != group.length) return rows;
        for (final (i, level) in values.indexed) {
          if (level is String && group[i].efforts.containsKey(level)) {
            saved[group[i].key] = level;
          }
        }
      }
    } catch (_) {
      // Optional Together metadata cannot make native models unavailable.
      return rows;
    }
    return [for (final model in rows) model.withMemory(saved[model.key])];
  }

  Future<List<LaunchModel>> models(String engine, {bool force = false}) async {
    if (!online) throw const Issue('请先恢复电脑连接。');
    if (engine != 'dsh' && !enabled.contains(engine)) {
      throw const Issue('请在电脑上启用这个 Agent。');
    }
    final List<LaunchModel> rows;
    if (engine == 'dsh') {
      nativeDefault = null;
      final catalog = await client!.listModels().timeout(
        const Duration(seconds: 20),
      );
      rows = await _nativePreferences(LaunchModel.native(catalog));
      final choice = catalog.defaultSelection;
      nativeDefault = rows
          .where((m) => m.id == choice?.model && m.provider == choice?.provider)
          .firstOrNull
          ?.withEffort(choice?.reasoningEffort);
    } else {
      final data = await client!.rpc.call('tideMobile/models', {
        'request': {'engine': engine, 'refresh': force},
      }, const Duration(seconds: 30));
      rows = LaunchModel.external(engine, data);
    }
    if (!_closed) _catalogs[engine] = rows;
    return rows;
  }

  Future<LaunchModel> resolveFavorite(LaunchModel entry) async {
    if (!available(entry.engine)) throw const Issue('电脑没有识别到这个 Agent。');
    final catalog = await models(entry.engine);
    final live = catalog
        .where(
          (r) =>
              r.id == entry.id &&
              (entry.provider == null || entry.provider == r.provider),
        )
        .toList();
    if (live.length != 1) throw const Issue('收藏的模型已变化，请从该 Agent 的列表中重新选择。');
    return live.single;
  }

  Future<void> configureNew(String id, String target, LaunchModel? model) =>
      configureSession(id, target, model, existing: false);

  Future<void> configureSession(
    String id,
    String target,
    LaunchModel? model, {
    bool existing = true,
  }) async {
    if (!online) throw const Issue('正在重连，请稍后再切换。');
    if ((find(id)?.native ?? nativeAgent(id)) != null) {
      throw const Issue('独立会话的模型由原客户端管理。');
    }
    if (existing && find(id)?.busy == true) throw const Issue('请等本轮结束后再切换。');
    if (!available(target) || (target != 'dsh' && !togetherReady)) {
      throw const Issue('电脑没有识别到这个 Agent。');
    }
    if (model != null &&
        (target != model.engine ||
            !(_catalogs[target]?.any(model.same) ?? false))) {
      throw const Issue('模型列表已变化，请重新选择。');
    }
    if (model?.effort case final String effort) {
      final live = _catalogs[target]?.where(model!.same).firstOrNull;
      if (!LaunchModel.validEffort(effort) ||
          live?.efforts.containsKey(effort) != true) {
        throw const Issue('可用思考强度已变化，请重新选择。');
      }
    }
    if (target != 'dsh') {
      final route = await together.select(
        id,
        target,
        model: model?.id,
        reset: existing && model == null,
        effort: model?.effort,
        resetEffort: model?.resetEffort ?? false,
      );
      _takeRouting(id, route);
      if (model != null && model.resetEffort) {
        _rememberSessionModel(id, model, route.effort, reset: true);
      }
      _project();
      return;
    }
    if (togetherReady) {
      final route = await together.select(id, 'dsh');
      _takeRouting(id, route);
    }
    if (model != null) {
      final answer = await client!.rpc.call('session/selectModel', {
        'request': {
          'sessionId': id,
          'provider': model.provider,
          'model': model.id,
          if (model.effort != null) 'reasoningEffort': model.effort,
        },
      });
      final applied = answer is Map
          ? r.ModelSelection.fromJson(answer['selected'])
          : null;
      if (applied?.provider != model.provider || applied?.model != model.id) {
        throw const Issue('电脑没有确认所选模型，请重新选择。');
      }
      if (model.effort != null && applied?.reasoningEffort != model.effort ||
          model.resetEffort &&
              applied?.reasoningEffort != null &&
              applied?.reasoningEffort != model.defaultEffort) {
        throw const Issue('电脑没有确认思考强度，请重新选择。');
      }
      _rememberSessionModel(
        id,
        model,
        applied?.reasoningEffort,
        reset: model.resetEffort,
      );
    }
    selected[id] = 'dsh';
    _project();
  }

  Future<String?> readAgent(String id) async {
    final direct = find(id)?.native ?? nativeAgent(id);
    if (direct != null) return direct;
    return applyAgentSnapshot(id, await together.snapshot(id));
  }

  String? applyAgentSnapshot(String id, r.SessionProjections snapshot) {
    if (_closed || !_acceptSelection(id, snapshot.asOfSeq)) return selected[id];
    final route = Routing.parse(snapshot.values['federatedHarness']);
    final previous = selected[id];
    final before = sessionModels[id];
    final oldImplicit = _implicitEffort[id];
    if (route == null) {
      _implicitEffort.remove(id);
      if (previous != 'dsh') sessionModels.remove(id);
      selected[id] = 'dsh';
    } else {
      _takeRouting(id, route);
    }
    _takeNativeModel(id, snapshot);
    final after = sessionModels[id];
    if (previous != selected[id] ||
        before?.key != after?.key ||
        before?.name != after?.name ||
        before?.effort != after?.effort ||
        oldImplicit != _implicitEffort[id]) {
      _project();
    }
    return selected[id];
  }

  Future<void> switchAgent(String id, String target) async {
    if ((find(id)?.native ?? nativeAgent(id)) != null) {
      throw const Issue('这是独立会话，无法切换执行助手。');
    }
    if (!online || !togetherReady || !available(target)) {
      throw const Issue('请先在电脑上启用这个助手。');
    }
    _takeRouting(id, await together.select(id, target));
    _project();
  }

  void checkWorkspace(String workspace) {
    if (_closed || !online) throw const Issue('正在重连，草稿已保留。');
    if (!workspacesReady) throw const Issue('工作区正在同步，请稍后再试。');
    if (!hasWorkspace(workspace)) throw const Issue('工作区已不可用，请重新选择。');
  }

  Future<String> create(String workspace) async {
    checkWorkspace(workspace);
    final String id;
    try {
      id = (await client!.createSession(workspaceId: workspace)).sessionId;
    } catch (e) {
      // A deletion can reach the RPC before the workspace/follow stream.
      if (!const {
        'workspace/not-found',
        'workspace-not-found',
        'workspace/invalid-path',
        'WORKSPACE_UNAVAILABLE',
      }.contains(_errorCode(e))) {
        rethrow;
      }
      if (!_closed) {
        spaces = spaces.where((w) => w.workspaceId != workspace).toList();
        _indexSpaces();
        emit();
      }
      throw const Issue('工作区已不可用，请重新选择。草稿已保留。');
    }
    if (id.isEmpty) throw const Issue('电脑未返回会话，请刷新后检查。');
    localWorkspaces[id] = workspace;
    _awaitingFirstSend.add(id);
    return id;
  }

  // Keep short-lived receipts across the home → conversation transition.
  final _receipts = <String, List<PromptEcho>>{};
  List<PromptEcho> receipts(String id) => _receipts[id] ?? const [];
  void reconcile(String id, SessionFlow flow) {
    final items = _receipts[id];
    if (items == null) return;
    items.removeWhere((echo) => flow.observed(echo.key));
    if (items.isEmpty) _receipts.remove(id);
  }

  Future<void> updateQueued(
    String id,
    r.QueuedPrompt item,
    QueueAction action, {
    String? text,
  }) async {
    if (_closed || !online) throw const Issue('连接已断开，队列未修改。');
    if ((find(id)?.native ?? nativeAgent(id)) != null ||
        !item.message.source.isHuman ||
        item.id.isEmpty) {
      throw const Issue('无法修改这条消息。');
    }
    if (action == QueueAction.steer && item.steering) {
      throw const Issue('这条消息已插队。');
    }
    String? edit;
    if (action == QueueAction.edit) {
      edit = text?.trim();
      if (edit == null || edit.isEmpty) throw const Issue('请输入消息内容。');
      if (!editablePrompt(item)) throw const Issue('保留图片或文件的消息不能直接改写。');
      final visible = splitUploads(item.text);
      if (visible.files.isNotEmpty) {
        final suffix = item.text.substring(visible.text.length).trimLeft();
        edit = '$edit\n\n$suffix';
      }
    }
    await client!.updateQueue(
      id,
      item.id,
      editText: edit,
      remove: action == QueueAction.remove,
      steer: action == QueueAction.steer,
    );
  }

  Future<void> send(
    String id,
    String message,
    String? expected, {
    LaunchModel? model,
    bool existing = false,
    bool steer = false,
    bool photosAsFiles = false,
  }) async {
    if (_closed) throw const UnsentPrompt();
    if (sending(id)) throw const Issue('上一条还在发送中。');
    if (_held.containsKey(id)) throw const Issue('请先处理上一条草稿。');
    final source = drafts[id];
    final current = source != null && source.trim() == message.trim();
    final envelope = OutgoingDraft(
      current ? source : message,
      List.unmodifiable(_attachments.remove(id) ?? const <DraftFile>[]),
    );
    if (current) drafts.remove(id);
    _sendIssues.remove(id);
    _sending[id] = envelope;
    emit();
    try {
      await transmit(
        id,
        message,
        expected,
        envelope.files,
        model: model,
        existing: existing,
        steer: steer,
        photosAsFiles: photosAsFiles,
      );
      envelope.release();
    } catch (error) {
      if (_closed) {
        envelope.release();
      } else {
        if (hasDraft(id)) {
          _held[id] = envelope;
        } else {
          if (envelope.text.isNotEmpty) drafts[id] = envelope.text;
          if (envelope.files.isNotEmpty) {
            _attachments[id] = List.of(envelope.files);
          }
        }
        _sendIssues[id] = error is Issue
            ? error.message
            : '${explain(error)} 请先检查会话，再决定是否重发。';
      }
      rethrow;
    } finally {
      _sending.remove(id);
      emit();
    }
  }

  @protected
  Future<void> transmit(
    String id,
    String message,
    String? expected,
    List<DraftFile> files, {
    required LaunchModel? model,
    required bool existing,
    required bool steer,
    required bool photosAsFiles,
  }) async {
    if (!linkReady) throw const UnsentPrompt();
    final generation = client!.mux.generation;
    void checkLink() {
      if (!linkReady || !identical(generation, client!.mux.generation)) {
        throw const UnsentPrompt();
      }
    }

    final direct = (find(id)?.native ?? nativeAgent(id)) != null;
    final implicitBefore = _implicitEffort[id];
    if (steer && direct) throw const Issue('独立会话不支持插队。');
    Future<void> validate() async {
      checkLink();
      if (expected == null) return;
      final String? actual;
      try {
        actual = await readAgent(id);
      } catch (error) {
        if (transientConnectionError(error)) throw const UnsentPrompt();
        rethrow;
      }
      checkLink();
      if (actual != expected ||
          (existing || model != null) && model?.key != sessionModels[id]?.key) {
        throw const Issue('电脑已更改 Agent 或模型。请确认后再发送。');
      }
      if ((existing || model?.effort != null) &&
          (model?.effort != sessionModels[id]?.effort ||
              implicitBefore != _implicitEffort[id])) {
        throw const Issue('电脑已更改思考强度。请确认后再发送。');
      }
    }

    await validate();
    checkLink();
    final names = [for (final f in files) f.name];
    final mode = steer ? r.PromptMode.steer : r.PromptMode.queue;
    final String requestId;
    if (files.isEmpty) {
      requestId = await client!.prompt(id, message, mode: mode);
    } else {
      final key = existing ? id : '';
      try {
        requestId = await sendWithFiles(
          client!,
          id,
          message,
          files,
          validate: validate,
          mode: mode,
          photosAsFiles: photosAsFiles,
          progress: (label) {
            if (label != null) uploads[key] = label;
            emit();
          },
        );
      } finally {
        uploads.remove(key);
        emit();
      }
    }
    if (!direct && !_closed) {
      final list = _receipts.putIfAbsent(id, () => []);
      list.add(
        PromptEcho(message, names, DateTime.now(), requestId: requestId),
      );
      if (list.length > 32) list.removeAt(0);
      if (_receipts.length > 24) _receipts.remove(_receipts.keys.first);
      emit();
    }
    visited(id);
    _syncSoon();
    // Creation, model selection and attachment upload do not count. A retry
    // in the newly created chat may be the first prompt the host accepts.
    if (_awaitingFirstSend.remove(id)) {
      final workspace = localWorkspaces[id];
      if (workspace != null && hasWorkspace(workspace)) {
        try {
          await saveWorkspace?.call(workspace);
        } catch (_) {
          // A preference write must never turn an accepted prompt into a retry.
        }
      }
    }
  }

  Future<void> respond(
    Object request, {
    bool? grant,
    List<r.QuestionAnswer>? answers,
  }) async {
    if (!online || !requests.any((e) => identical(e.request, request))) {
      throw const Issue('这条请求已经失效，请刷新。');
    }
    if (request is r.ApprovalRequest && grant != null) {
      await client!.respondApproval(
        request,
        grant ? r.ApprovalDecision.allowOnce : r.ApprovalDecision.reject,
      );
    } else if (request is r.UserQuestionRequest && answers != null) {
      await client!.answerQuestion(request, answers);
    }
    _pending();
    emit();
  }

  Future<void> resume({bool force = false, bool networkChanged = false}) async {
    if (demo || _closed) return;
    final c = client!;
    final carrier = c.carrier;
    if (networkChanged) {
      _wakeEpoch++;
      _wake = null;
      _direct?.stop();
      account?.networkChanged();
    }
    if (!online || c.mux.state != r.DshConnectionState.connected) {
      if (force && !online) {
        _resetReconnectNotice(manual: true);
        emit();
      }
      if (c.mux.state == r.DshConnectionState.unauthorized && force) {
        if (carrier is r.RemoteTunnelCarrier) {
          carrier.reconnect();
        } else {
          c.mux.reconnect();
        }
      } else if (carrier is r.RemoteTunnelCarrier && force) {
        carrier.retryPending();
      } else {
        c.mux.retryWaitingConnection();
      }
      return;
    }
    final active = _wake;
    // A foreground callback can arrive while a pre-suspension RPC is
    // still waiting for its timeout. Only coalesce recent, healthy probes.
    final now = DateTime.now();
    if (active != null &&
        !force &&
        _wakeStarted != null &&
        now.difference(_wakeStarted!) < const Duration(seconds: 3)) {
      return active;
    }
    _wakeStarted = now;
    late final Future<void> check;
    check = _checkLink(c, force, networkChanged, _wakeEpoch).whenComplete(() {
      if (identical(check, _wake)) _wake = null;
    });
    _wake = check;
    return check;
  }

  Future<void> _checkLink(
    r.DshClient c,
    bool force,
    bool networkChanged,
    int epoch,
  ) async {
    final generation = c.mux.generation;
    bool current() =>
        !_closed &&
        epoch == _wakeEpoch &&
        online &&
        generation != null &&
        identical(generation, c.mux.generation);
    final carrier = c.carrier;
    if (carrier is r.RemoteTunnelCarrier) {
      final initial = carrier.session;
      final mode = initial?.transport;
      final elapsed = Stopwatch()..start();
      // A real handover gets two short probes; a normal foreground event
      // still tolerates slow links. Never interrupt an acknowledged drain.
      final probe = networkChanged
          ? const Duration(milliseconds: 600)
          : const Duration(seconds: 2);
      final limit = networkChanged
          ? const Duration(milliseconds: 1350)
          : const Duration(milliseconds: 3600);
      bool healthy;
      try {
        healthy =
            carrier.session != null &&
            await carrier
                .probe(timeout: probe)
                .timeout(
                  limit,
                  onTimeout: () =>
                      initial != null &&
                      !initial.isClosed &&
                      (initial.rpc.channel.awaitingDrain ||
                          initial.transport != mode ||
                          initial.rpc.sinceInbound < elapsed.elapsed),
                );
      } catch (_) {
        healthy = false;
      }
      if (epoch != _wakeEpoch) return;
      if (!healthy) {
        if (!_foreground) return;
        if (current() &&
            (carrier.session == null || identical(initial, carrier.session))) {
          c.mux.reconnect();
        } else if (!_closed) {
          c.mux.retryWaitingConnection();
        }
        return;
      }
    }
    if (!current()) return;
    if (_foreground) _direct?.wake(manual: force || networkChanged);
    if (!feed.ready && !readUnsupported) _listenRead();
    if (!_metadata.containsKey('workspace') ||
        !_metadata.containsKey('control')) {
      _stopMetadata();
      _beginMetadata();
    }
    final started = _startedPage;
    if (networkChanged ||
        force ||
        started != null &&
            DateTime.now().difference(started) > const Duration(seconds: 3)) {
      _abandonPage();
      if (force) {
        _next = null;
        filtering = true;
      }
    }
    await refresh();
  }

  @override
  void dispose() {
    _closed = true;
    recentMessages.clear();
    alerts?.dispose();
    for (final draft in _held.values) {
      draft.release();
    }
    _held.clear();
    _direct?.stop();
    _offlineTimer?.cancel();
    _stopMetadata();
    for (final id in _attachments.keys.toList()) {
      clearAttachments(id);
    }
    _debounce?.cancel();
    _scopeTimer?.cancel();
    _feedRetry?.cancel();
    _reader?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
