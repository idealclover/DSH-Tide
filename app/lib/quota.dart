/// Only the default model's remaining allowance. The host filters secondary
/// pools and never forwards billing, identity or account details.
class Allowance {
  const Allowance(
    this.remaining, {
    this.minutes,
    this.monthly = false,
    this.pool,
    this.reset,
  });
  final double remaining;
  final int? minutes;
  final bool monthly;
  final String? pool;
  final DateTime? reset;

  String get percent =>
      '${remaining.toStringAsFixed(remaining == remaining.round() ? 0 : 1)}%';
  String get title {
    final n = minutes;
    final period = monthly
        ? '本月'
        : n == null
        ? ''
        : n % 1440 == 0
        ? '${n ~/ 1440} 天'
        : n % 60 == 0
        ? '${n ~/ 60} 小时'
        : '$n 分钟';
    final label = [?pool, if (period.isNotEmpty) period].join(' · ');
    return label.isEmpty ? '可用额度' : label;
  }

  static List<Allowance> parse(Object? value, {DateTime? now}) {
    if (value is! Map || value['windows'] is! List) return const [];
    final primary = <Allowance>[], fallback = <Allowance>[];
    final clock = now ?? DateTime.now();
    for (final w in (value['windows'] as List).take(12)) {
      if (w is! Map) continue;
      final left = w['remaining'],
          minutes = w['minutes'],
          reset = w['resetsAt'];
      if (left is! num || !left.isFinite || left < 0 || left > 100) continue;
      if (reset != null &&
          (reset is! int ||
              reset <= clock.millisecondsSinceEpoch ||
              reset > 8640000000000000)) {
        continue;
      }
      (w['secondary'] == true ? fallback : primary).add(
        Allowance(
          left.toDouble(),
          minutes: minutes is int && minutes > 0 ? minutes : null,
          monthly: w['monthly'] == true,
          pool: const {'Gemini', 'Claude / GPT'}.contains(w['pool'])
              ? w['pool']
              : null,
          reset: reset == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(reset),
        ),
      );
    }
    return primary.isEmpty ? fallback : primary;
  }
}
