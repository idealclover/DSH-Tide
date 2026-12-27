import 'package:dsh_remote/dsh_remote.dart' as r;
import 'together.dart';

const pageSize = 30;
typedef CatalogFilter = ({
  String query,
  String tab,
  String engine,
  String workspace,
  bool extra,
});
const allTopics = (
  query: '',
  tab: 'all',
  engine: '',
  workspace: '',
  extra: false,
);
typedef PageCursor = ({int at, String id});

/// Distinguish an ungranted extension from a temporary network problem.
bool unavailableExtension(Object error) {
  final code = switch (error) {
    r.DshRemoteException e => e.code,
    r.DshCarrierRefusedException e => e.code,
    r.RemoteApiException e => e.code,
    _ => '',
  };
  return const {
    'METHOD_NOT_ALLOWED',
    'METHOD_NOT_FOUND',
    'gateway/method-not-found',
    'method-not-found',
    'gateway/not-found',
    'gateway/unknown-method',
    'gateway/endpoint-not-found',
  }.contains(code);
}

class CatalogPage {
  const CatalogPage(
    this.rows,
    this.next,
    this.unread,
    this.engines,
    this.providers,
    this.pinned,
    this.favorites,
  );
  final List<r.SessionSummary> rows;
  final PageCursor? next;
  final int unread;
  final List<String> engines;
  final List<String>? providers;
  final List<r.SessionSummary> pinned;
  final List<LaunchModel> favorites;

  static Future<CatalogPage> read(
    Call call,
    CatalogFilter filter, {
    PageCursor? after,
    bool fresh = false,
  }) async {
    final value = await call('tideMobile/page', {
      'request': {
        'query': filter.query,
        'workspace': filter.workspace,
        'tab': filter.tab,
        'engine': filter.engine,
        'extra': filter.extra,
        'fresh': fresh,
        if (after != null) 'cursor': {'at': after.at, 'id': after.id},
      },
    });
    const problem = Issue('电脑返回的会话分页不完整，请刷新后重试。');
    if (value is! Map ||
        value['items'] is! List ||
        value['unreadCount'] is! int ||
        value['engines'] is! List ||
        !value.containsKey('next')) {
      throw problem;
    }
    final raw = value['items'] as List;
    if (raw.length > pageSize) throw problem;
    final items = raw.map(r.SessionSummary.fromJson).toList();
    final seen = <String>{};
    var previous = after;
    for (final row in items) {
      final at = row.updatedAt.millisecondsSinceEpoch;
      if (row.sessionId.isEmpty ||
          !seen.add(row.sessionId) ||
          (previous != null &&
              (at > previous.at ||
                  at == previous.at &&
                      row.sessionId.compareTo(previous.id) <= 0))) {
        throw problem;
      }
      previous = (at: at, id: row.sessionId);
    }
    final next = value['next'];
    if (next != null &&
        (next is! Map ||
            items.isEmpty ||
            next['at'] != previous?.at ||
            next['id'] != previous?.id)) {
      throw problem;
    }
    return CatalogPage(
      items,
      next == null ? null : previous,
      value['unreadCount'],
      (value['engines'] as List).whereType<String>().toList(),
      (value['providers'] as List?)
          ?.whereType<String>()
          .where((id) => id != 'dsh' && agents.containsKey(id))
          .toSet()
          .toList(),
      (value['pinned'] as List? ?? const [])
          .take(4)
          .map(r.SessionSummary.fromJson)
          .where((row) => row.sessionId.isNotEmpty)
          .toList(),
      (value['favorites'] as List? ?? const [])
          .take(96)
          .map(LaunchModel.parse)
          .whereType<LaunchModel>()
          .toList(),
    );
  }
}
