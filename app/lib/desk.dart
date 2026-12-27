import 'dart:async';
import 'dart:math';
import 'package:dsh_remote/dsh_remote.dart' as r;
import 'package:flutter/foundation.dart';
import 'catalog.dart';
import 'favorites.dart';
import 'outgoing.dart';
import 'together.dart';
export 'together.dart';

String explain(Object error) {
  if (error is Issue) return error.message;
  final code = switch (error) {
    r.PairingException e => e.code,
    r.RemoteConnectException e => e.code,
    r.DshRemoteException e => e.code,
    r.DshCarrierRefusedException e => e.code,
    r.RemoteApiException e => e.code,
    _ => '',
  };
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
    'RATE_LIMITED' => '请求过于频繁，请稍后再试。',
    'HOST_NOT_TRUSTED' => '尚未确认电脑身份。',
    'HARNESS_VERSION_INCOMPATIBLE' => '电脑上的 DSH 或 Remote 版本不兼容。',
    'CONNECTION_REPLACED' => '同一设备已在别处连接。',
    'INVALID_CREDENTIALS' || 'UNAUTHORIZED' => '登录失败，请检查账号和密码。',
    _ =>
      error is FormatException || error is ArgumentError
          ? '地址格式不正确，请检查服务器地址。'
          : (code.isEmpty ? '无法确认结果，请检查网络和电脑连接。' : '请求未完成（$code），请检查电脑端。'),
  };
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

class Desk extends ChangeNotifier {
  Desk(
    this.hostName, {
    this.client,
    this.account,
    this.host,
    this.signOut,
    this.demo = false,
    this.showExtra = false,
    this.saveExtra,
    this.splitPreferred = true,
    this.saveSplit,
    List<LaunchModel> initialFavorites = const [],
  }) : _favorites = ModelFavorites(initialFavorites) {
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

  String? _newAgent, newProject;
  LaunchModel? newModel;
  String? get newAgent => _newAgent;
  set newAgent(String? value) {
    if (value != _newAgent) newModel = null;
    _newAgent = value;
  }

  final _catalogs = <String, List<LaunchModel>>{};
  final sessionModels = <String, LaunchModel>{};
  LaunchModel? nativeDefault;
  ModelFavorites _favorites;
  List<LaunchModel> get favorites => _favorites.visible(availableAgents);
  final pinned = <String>{};
  final recentVisits = <String>[];
  List<r.SessionSummary> _pinRows = [];
  List<Topic> pinExtras = [];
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
  final r.DshClient? client;
  final Future<void> Function(bool revoke)? signOut;
  late final Together together;
  final feed = ReadFeed();
  final drafts = <String, String>{};
  final _attachments = <String, List<DraftFile>>{};
  final uploads = <String, String>{};
  List<DraftFile> filesFor(String id) => _attachments[id] ?? const [];
  bool get hasDrafts => drafts.isNotEmpty || _attachments.isNotEmpty;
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
  List<r.Workspace> spaces = [];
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
  List<r.SessionSummary> _rows = [];
  final _hints = <String, r.SessionProjections>{};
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
    _scope = value;
    _generation++;
    filtering = true;
    _scopeTimer?.cancel();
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
  bool prolonged = false;
  bool get failed =>
      link?.phase == r.RemoteConnectionPhase.failed ||
      link?.phase == r.RemoteConnectionPhase.closed;
  Future<void>? _wake;
  DateTime? _wakeStarted;
  DateTime? _startedPage;
  String? workspaceProblem;
  final _metadata = <String, StreamSubscription>{};
  final _retries = <String, Timer>{};
  int _metaEpoch = 0;
  void _stopMetadata() {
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
        if (name == 'workspace' && failures >= 2) {
          workspaceProblem = '工作区暂未同步';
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
  String get connection => !online && failed
      ? '连接已断开'
      : demo
      ? '离线体验'
      : connectionMode(link, online: online);

  void start() {
    final c = client!;
    final carrier = c.carrier;
    if (carrier is r.RemoteTunnelCarrier) {
      link = carrier.state;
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
        final wasOnline = online;
        online = s == r.DshConnectionState.connected;
        if (online == wasOnline) {
          emit();
          return;
        }
        _wake = null;
        _offlineTimer?.cancel();
        prolonged = false;
        workspaceProblem = null;
        problem = moreProblem = null;
        if (!online) {
          _offlineTimer = Timer(const Duration(milliseconds: 2300), () {
            if (!_closed && !online) {
              prolonged = true;
              emit();
            }
          });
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
              _rows.removeWhere((row) => row.sessionId == e.sessionId);
              _known.remove(e.sessionId);
              _hints.remove(e.sessionId);
              selected.remove(e.sessionId);
              sessionModels.remove(e.sessionId);
              recentVisits.remove(e.sessionId);
              pinned.remove(e.sessionId);
              _pinRows.removeWhere((s) => s.sessionId == e.sessionId);
              localWorkspaces.remove(e.sessionId);
              _syncSoon();
            case r.SessionAddedEvent _:
              _syncSoon();
            case r.SessionErrorEvent _:
              problem = '电脑端报告会话执行失败，请打开对应会话查看。';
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
          spaces = [...b.workspaces];
          pinned
            ..clear()
            ..addAll(b.pinnedSessionIds);
          _archive
            ..clear()
            ..addAll(b.archivedSessionIds);
        case r.WorkspaceUpsert u:
          spaces.removeWhere((w) => w.workspaceId == u.workspace.workspaceId);
          spaces.add(u.workspace);
          if (_scope.workspace.isNotEmpty) _syncSoon();
        case r.WorkspaceRemoved x:
          spaces.removeWhere((w) => w.workspaceId == x.workspaceId);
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
          if (p.key == 'federatedHarness') {
            _takeRouting(p.sessionId, Routing.parse(p.value));
            if (_scope.engine.isNotEmpty) _syncSoon();
          }
          final prev = _hints[p.sessionId] ?? findRow(p.sessionId)?.projections;
          _hints[p.sessionId] = r.SessionProjections(p.seq, {
            ...?prev?.values,
            p.key: p.value,
          });
          if (p.key == 'modelSelection' || p.key == 'federatedHarness') {
            _takeNativeModel(p.sessionId, _hints[p.sessionId]!);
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
    pinExtras = [];
    final seen = <String>{};
    for (final s in _rows.followedBy(_pinRows)) {
      final id = s.sessionId;
      if (id.isEmpty ||
          !seen.add(id) ||
          s.origin == 'subagent' ||
          id.startsWith('fedsa-') ||
          s.parentSessionId != null ||
          _archive.contains(id)) {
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
          !drafts.containsKey(id)) {
        continue;
      }
      final extra = _pinRows.contains(s);
      if (extra && !pinned.contains(id)) continue;
      (extra ? pinExtras : topics).add(
        Topic(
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
        ),
      );
    }
    topics.sort((a, b) {
      final byTime = b.time.compareTo(a.time);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    for (final topic in topics.followedBy(pinExtras)) {
      _known[topic.id] = topic;
    }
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
        _pinRows = [...page.pinned];
        _favorites = ModelFavorites(page.favorites);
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
      for (final row in page.rows.followedBy(_pinRows)) {
        final value = row.raw['engine'];
        final hint = _hints[row.sessionId];
        if (value is String &&
            (hint?.values['federatedHarness'] == null ||
                hint!.asOfSeq < row.projections.asOfSeq)) {
          selected[row.sessionId] = value;
        }
      }
      _accept(page.rows);
    } catch (e) {
      if (stale()) return;
      if (unavailableExtension(e)) {
        needsAccess = true;
        problem = null;
        _next = null;
        unreadCount = null;
        _rows = [];
        _known.clear();
        topics = [];
        pinExtras = [];
        _pinRows = [];
        enabled.clear();
        _favorites = ModelFavorites(const []);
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
    loading = filtering = false;
    problem = null;
    _pending();
    _project();
  }

  LaunchModel _model(String engine, String id, [String? provider]) =>
      _catalogs[engine]
          ?.where((m) => m.id == id && m.provider == provider)
          .firstOrNull ??
      LaunchModel(engine, id, id, provider: provider);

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
    sessionModels[id] = _model('dsh', info.model, info.provider);
  }

  void _takeRouting(String id, Routing? route) {
    if (route == null) return;
    // A session projection may include registered but absent adapters.
    // Only the Host discovery result populates the picker.
    if (selected[id] != route.agent) sessionModels.remove(id);
    selected[id] = route.agent;
    if (route.agent != 'dsh') {
      if (route.model == null) {
        sessionModels.remove(id);
      } else {
        sessionModels[id] = _model(route.agent, route.model!);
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
      rows = LaunchModel.native(catalog);
      final choice = catalog.defaultSelection;
      nativeDefault = rows
          .where((m) => m.id == choice?.model && m.provider == choice?.provider)
          .firstOrNull;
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
    if (target != 'dsh') {
      final route = await together.select(
        id,
        target,
        model: model?.id,
        reset: existing && model == null,
      );
      _takeRouting(id, route);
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
        },
      });
      final applied = answer is Map
          ? r.ModelSelection.fromJson(answer['selected'])
          : null;
      if (applied?.provider != model.provider || applied?.model != model.id) {
        throw const Issue('电脑没有确认所选模型，请重新选择。');
      }
      sessionModels[id] = model;
    }
    selected[id] = 'dsh';
    _project();
  }

  Future<String?> readAgent(String id) async {
    final direct = find(id)?.native ?? nativeAgent(id);
    if (direct != null) return direct;
    final snapshot = await together.snapshot(id);
    final route = Routing.parse(snapshot.values['federatedHarness']);
    final previous = selected[id];
    final before = sessionModels[id];
    if (route == null) {
      if (previous != 'dsh') sessionModels.remove(id);
      selected[id] = 'dsh';
    } else {
      _takeRouting(id, route);
    }
    _takeNativeModel(id, snapshot);
    final after = sessionModels[id];
    if (previous != selected[id] ||
        before?.key != after?.key ||
        before?.name != after?.name) {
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

  Future<String> create(String? workspace) async {
    final id = (await client!.createSession(workspaceId: workspace)).sessionId;
    if (id.isEmpty) throw const Issue('电脑未返回会话，请刷新后检查。');
    if (workspace != null) localWorkspaces[id] = workspace;
    return id;
  }

  Future<void> send(
    String id,
    String message,
    String? expected, {
    LaunchModel? model,
    bool existing = false,
  }) async {
    if (!online) throw const Issue('正在重连，草稿已保留。');
    Future<void> validate() async {
      if (_closed || !online) throw const Issue('连接已变化，草稿已保留。');
      if (expected == null) return;
      final actual = await readAgent(id);
      if (actual != expected ||
          (existing || model != null) && model?.key != sessionModels[id]?.key) {
        throw const Issue('电脑已更改 Agent 或模型。请确认后再发送。');
      }
    }

    await validate();
    final files = filesFor(id);
    if (files.isEmpty) {
      await client!.prompt(id, message);
    } else {
      final key = existing ? id : '';
      try {
        await sendWithFiles(
          client!,
          id,
          message,
          List.of(files),
          validate: validate,
          progress: (label) {
            if (label != null) uploads[key] = label;
            emit();
          },
        );
        clearAttachments(id);
      } finally {
        uploads.remove(key);
        emit();
      }
    }
    visited(id);
    drafts.remove(id);
    _syncSoon();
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

  Future<void> resume({bool force = false}) async {
    if (demo || _closed) return;
    final c = client!;
    final carrier = c.carrier;
    if (!online || c.mux.state != r.DshConnectionState.connected) {
      if (c.mux.state == r.DshConnectionState.unauthorized && force) {
        if (carrier is r.RemoteTunnelCarrier) {
          carrier.reconnect();
        } else {
          c.mux.reconnect();
        }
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
    check = _checkLink(c, force).whenComplete(() {
      if (identical(check, _wake)) _wake = null;
    });
    _wake = check;
    return check;
  }

  Future<void> _checkLink(r.DshClient c, bool force) async {
    final generation = c.mux.generation;
    bool current() =>
        !_closed &&
        online &&
        generation != null &&
        identical(generation, c.mux.generation);
    final carrier = c.carrier;
    if (carrier is r.RemoteTunnelCarrier) {
      bool healthy;
      try {
        healthy =
            carrier.session != null &&
            await carrier
                .probe(timeout: const Duration(seconds: 2))
                .timeout(
                  const Duration(milliseconds: 2500),
                  onTimeout: () => false,
                );
      } catch (_) {
        healthy = false;
      }
      if (!healthy) {
        if (current()) {
          c.mux.reconnect();
        } else if (!_closed) {
          c.mux.retryWaitingConnection();
        }
        return;
      }
    }
    if (!current()) return;
    if (!feed.ready && !readUnsupported) _listenRead();
    if (!_metadata.containsKey('workspace') ||
        !_metadata.containsKey('control')) {
      _stopMetadata();
      _beginMetadata();
    }
    final started = _startedPage;
    if (force ||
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
