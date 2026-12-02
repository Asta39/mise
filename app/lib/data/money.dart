// Money: budgets over a period, where the money went, and what to change.
// Pure functions over plain data so they can be tested without the app.

enum Period { day, week, month, year }

extension PeriodX on Period {
  String get label => switch (this) { Period.day => 'Day', Period.week => 'Week', Period.month => 'Month', Period.year => 'Year' };
  String get noun => switch (this) { Period.day => 'today', Period.week => 'this week', Period.month => 'this month', Period.year => 'this year' };
  String get per => switch (this) { Period.day => 'a day', Period.week => 'a week', Period.month => 'a month', Period.year => 'a year' };
  static Period parse(String? s) => Period.values.firstWhere((p) => p.name == s, orElse: () => Period.week);
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// [from, to) of the period that contains [now]. Weeks start on Monday.
(DateTime, DateTime) periodRange(Period p, DateTime now) {
  final d = _d(now);
  return switch (p) {
    Period.day => (d, d.add(const Duration(days: 1))),
    Period.week => (d.subtract(Duration(days: d.weekday - 1)), d.subtract(Duration(days: d.weekday - 1)).add(const Duration(days: 7))),
    Period.month => (DateTime(d.year, d.month), DateTime(d.year, d.month + 1)),
    Period.year => (DateTime(d.year), DateTime(d.year + 1)),
  };
}

int daysIn(Period p, DateTime now) {
  final (a, b) = periodRange(p, now);
  return (b.difference(a).inHours / 24).round();
}

/// A budget set for one period, expressed for another (by its daily rate).
double convertBudget(double kes, Period from, Period to, DateTime now) => from == to ? kes : kes / daysIn(from, now) * daysIn(to, now);

/// One chart bucket.
class Bucket {
  Bucket(this.from, this.to, this.label, {this.isNow = false});
  final DateTime from, to;
  final String label;
  final bool isNow;
  double kes = 0;
}

const _wd = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _mo = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

/// Day: the last 7 days. Week: Mon–Sun. Month: each day. Year: each month.
List<Bucket> bucketsFor(Period p, DateTime now) {
  final t = _d(now);
  switch (p) {
    case Period.day:
      return [
        for (var k = 6; k >= 0; k--)
          Bucket(t.subtract(Duration(days: k)), t.subtract(Duration(days: k - 1)), _wd[t.subtract(Duration(days: k)).weekday - 1], isNow: k == 0)
      ];
    case Period.week:
      final (a, _) = periodRange(p, now);
      return [for (var k = 0; k < 7; k++) Bucket(a.add(Duration(days: k)), a.add(Duration(days: k + 1)), _wd[k], isNow: a.add(Duration(days: k)) == t)];
    case Period.month:
      final n = DateTime(t.year, t.month + 1, 0).day;
      return [
        for (var k = 1; k <= n; k++)
          Bucket(DateTime(t.year, t.month, k), DateTime(t.year, t.month, k + 1), k == 1 || k % 5 == 0 ? '$k' : '', isNow: k == t.day)
      ];
    case Period.year:
      return [for (var m = 1; m <= 12; m++) Bucket(DateTime(t.year, m), DateTime(t.year, m + 1), _mo[m - 1], isNow: m == t.month)];
  }
}

// ---------------- spend rows ----------------

/// How a spend row is grouped on the page.
const kinds = ['Fresh produce', 'Meat & fish', 'Dairy & eggs', 'Cupboard', 'Groceries', 'Drinks & snacks', 'Eating out', 'Other'];

/// Manual entries pick one of these.
const manualKinds = ['Groceries', 'Eating out', 'Snacks & drinks', 'Other'];

class Spend {
  Spend({required this.t, required this.kes, this.key, this.name = '', this.cat = 'other', this.shop, this.src = 'tick', this.rid, this.kind});
  final int t;
  final num kes;
  final String? key, shop, rid;
  final String name, cat, src;
  final String? kind; // manual entries only
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(t);

  /// Old rows only had {t, kes, key}; [label] / [catOf] fill in the rest.
  static Spend from(Map m, {String Function(String key)? label, String Function(String? key)? catOf}) {
    final key = m['key'] as String?;
    return Spend(
      t: m['t'] as int,
      kes: m['kes'] as num,
      key: key,
      name: '${m['name'] ?? (key == null ? '' : key.startsWith('x_') ? key.substring(2).replaceAll('_', ' ') : (label?.call(key) ?? key))}',
      cat: '${m['cat'] ?? (catOf?.call(key) ?? 'other')}',
      shop: m['shop'] as String?,
      src: '${m['src'] ?? 'tick'}',
      rid: m['rid'] as String?,
      kind: m['kind'] as String?,
    );
  }

  String get group {
    if (kind == 'Eating out') return 'Eating out';
    if (kind == 'Snacks & drinks' || isTreat(name, key)) return 'Drinks & snacks';
    if (kind == 'Other') return 'Other';
    if (kind == 'Groceries') return 'Groceries';
    return switch (cat) {
      'veg' || 'fruit' || 'herb' => 'Fresh produce',
      'meat' || 'seafood' => 'Meat & fish',
      'dairy' => 'Dairy & eggs',
      'grain' || 'baking' || 'spice' || 'condiment' || 'oil' => 'Cupboard',
      'drink' => 'Drinks & snacks',
      _ => name.contains('egg') ? 'Dairy & eggs' : 'Other',
    };
  }
}

final _treat = RegExp(
    r'\b(soda|coke|coca|fanta|sprite|pepsi|krest|stoney|mirinda|juice|energy drink|red ?bull|monster|crisps|chevda|popcorn|biscuits?|cookies?|chocolate|choc|sweets|candy|lollipop|cake|cupcake|doughnut|donut|ice ?cream|wine|beer|tusker|guinness|whisk(e)?y|vodka|gin|alcohol|soft drink|sprinkles|caramel|condensed milk|whipped cream|marshmallow)\b',
    caseSensitive: false);

bool isTreat(String name, [String? key]) => _treat.hasMatch(name) || (key != null && _treat.hasMatch(key.replaceAll('_', ' ')));

/// Things that keep for weeks: not "wasted" just because they weren't used this month.
final _longLife = RegExp(
    r'\b(salt|sugar|oil|flour|rice|pasta|spaghetti|penne|noodles|sauce|vinegar|honey|tea|coffee|stock|cube|masala|powder|spice|pepper|cumin|paprika|turmeric|cinnamon|cloves|cardamom|seasoning|baking|yeast|vanilla|cocoa|beans|lentils|ndengu|oats|tinned|paste|ketchup|mustard|jam|peanut butter)\b',
    caseSensitive: false);

bool isLongLife(Spend s) => const {'spice', 'baking', 'grain', 'condiment', 'oil'}.contains(s.cat) || _longLife.hasMatch(s.name);

double total(Iterable<Spend> l) => l.fold(0.0, (a, s) => a + s.kes);

List<Spend> inRange(List<Spend> all, DateTime from, DateTime to) =>
    all.where((s) => !s.at.isBefore(from) && s.at.isBefore(to)).toList();

// ---------------- the report ----------------

class Item {
  Item(this.label, this.kes, {this.key, this.n = 1, this.extra});
  final String label;
  final String? key;
  num kes;
  int n;
  final String? extra;
}

class Insight {
  Insight(this.id, this.title, this.body, {this.kes, this.items = const [], this.tone = 'info'});
  final String id, title, body;
  final num? kes;
  final List<Item> items;
  final String tone; // info | good | watch
}

/// A cooked meal reduced to what money needs: when, and which ingredient keys it used.
typedef CookedKeys = (DateTime at, Set<String> keys);

class MoneyReport {
  MoneyReport({
    required this.period,
    required this.from,
    required this.to,
    required this.spent,
    required this.budget,
    required this.buckets,
    required this.byKind,
    required this.rows,
    required this.insights,
    required this.daysLeft,
    required this.projected,
    this.dailyShare,
    this.budgetFrom,
    this.trackFrom,
    this.catBudget = const {},
  });
  final Period period;
  final DateTime from, to;
  final double spent;
  final double? budget; // for this period, converted
  final List<Bucket> buckets;
  final Map<String, double> byKind;
  final List<Spend> rows; // in the period, newest first
  final List<Insight> insights;
  final int daysLeft;
  final double projected;

  /// The budget as a flat amount per day.
  final double? dailyShare;

  /// When the view is longer than the budget's own period (a weekly budget seen
  /// over a month), the budget only counts from the start of the budget period
  /// you began in. Null when the whole view counts.
  final DateTime? budgetFrom;

  /// The day you set the budget: days before it aren't judged.
  final DateTime? trackFrom;

  /// Category budgets (set per month), converted to this view's period.
  final Map<String, double> catBudget;

  bool get partial => budgetFrom != null;

  double? get left => budget == null ? null : budget! - spent;
  /// What you can spend a day for the rest of the period. Over a longer view
  /// (a weekly budget seen by month or year) it's the flat daily share.
  double? get perDayLeft => budget == null || daysLeft <= 0 ? null : (partial ? dailyShare : (budget! - spent) / daysLeft);
  double get used => budget == null || budget! <= 0 ? 0 : spent / budget!;
}

MoneyReport buildMoney({
  required List<Spend> all,
  required Period period,
  required DateTime now,
  double? budgetKes,
  Period budgetPeriod = Period.week,
  List<CookedKeys> cooked = const [],
  DateTime? budgetSince,
  Map<String, double> catBudgets = const {}, // per month
}) {
  final (from, to) = periodRange(period, now);
  final rows = inRange(all, from, to)..sort((a, b) => b.t.compareTo(a.t));
  final spent = total(rows);
  final dayAllow = budgetKes == null ? null : convertBudget(budgetKes, budgetPeriod, Period.day, now);
  final trackFrom = budgetKes == null ? null : _d(budgetSince ?? now);

  // A budget only covers time since you started. Viewing a period longer than
  // the budget's own (weekly budget, month view), count it from the start of the
  // budget period you started in, at the budget's daily rate.
  double? budget;
  DateTime? budgetFrom;
  var spanFrom = from;
  if (budgetKes != null) {
    final anchor = periodRange(budgetPeriod, trackFrom!).$1;
    if (daysIn(period, now) > daysIn(budgetPeriod, now) && anchor.isAfter(from)) {
      budgetFrom = anchor;
      spanFrom = anchor;
      budget = dayAllow! * (to.difference(anchor).inHours / 24).round();
    } else {
      budget = convertBudget(budgetKes, budgetPeriod, period, now);
    }
  }

  final buckets = bucketsFor(period, now);
  for (final s in all) {
    for (final b in buckets) {
      if (!s.at.isBefore(b.from) && s.at.isBefore(b.to)) b.kes += s.kes.toDouble();
    }
  }
  final byKind = <String, double>{};
  for (final s in rows) {
    byKind[s.group] = (byKind[s.group] ?? 0) + s.kes;
  }

  // days left always counts to the end of the view; pace is judged over the counted span
  final totalDays = daysIn(period, now).clamp(1, 366);
  final daysLeft = totalDays - (_d(now).difference(from).inHours / 24).round();
  final spanDays = ((to.difference(spanFrom).inHours / 24).round()).clamp(1, 366);
  final elapsed = ((_d(now).difference(spanFrom).inHours / 24).round() + 1).clamp(1, spanDays);
  final projected = spent / elapsed * spanDays;

  final insights = <Insight>[];

  // pace
  if (budget != null && period != Period.day && spent > 0 && daysLeft > 1) {
    final diff = budget - projected;
    insights.add(Insight(
      'pace',
      diff >= 0 ? 'On pace to finish under' : 'On pace to go over',
      diff >= 0
          ? 'At this rate you\'ll spend about KES ${kesStr(projected)} ${period.noun}, ${kesStr(diff)} under budget.'
          : 'At this rate you\'ll spend about KES ${kesStr(projected)} ${period.noun}, ${kesStr(-diff)} over. Keep to KES ${kesStr(((budget - spent) / daysLeft).clamp(0, double.infinity))} a day to land on it.',
      kes: diff.abs(),
      tone: diff >= 0 ? 'good' : 'watch',
    ));
  }

  // never cooked with: bought in the last 30 days (not in the last 3), nothing cooked since used it
  final cut = now.subtract(const Duration(days: 30)), fresh = now.subtract(const Duration(days: 3));
  final unused = <String, Item>{};
  for (final s in all) {
    if (s.key == null || s.src == 'manual' || s.at.isBefore(cut) || s.at.isAfter(fresh) || isLongLife(s) || isTreat(s.name, s.key)) continue;
    final used = cooked.any((c) => !c.$1.isBefore(s.at) && c.$2.contains(s.key));
    if (used) continue;
    final it = unused.putIfAbsent(s.key!, () => Item(s.name, 0, key: s.key, n: 0));
    it.kes += s.kes;
    it.n++;
  }
  if (unused.isNotEmpty) {
    final items = unused.values.toList()..sort((a, b) => b.kes.compareTo(a.kes));
    final sum = items.fold<num>(0, (a, i) => a + i.kes);
    insights.add(Insight('unused', 'Never made it into a meal',
        'KES ${kesStr(sum)} in the last month on things no meal you logged has used yet. Plan them in, or buy less of them.',
        kes: sum, items: items.take(6).toList(), tone: 'watch'));
  }

  // treats and eating out, in home dinners
  final month = inRange(all, now.subtract(const Duration(days: 30)), now.add(const Duration(minutes: 1)));
  final treats = month.where((s) => s.group == 'Drinks & snacks' || s.group == 'Eating out').toList();
  if (treats.isNotEmpty) {
    final t = total(treats);
    final meals = cooked.where((c) => c.$1.isAfter(now.subtract(const Duration(days: 30)))).length;
    final food = total(month.where((s) => s.group != 'Eating out' && s.group != 'Drinks & snacks' && s.group != 'Other'));
    final perMeal = meals == 0 ? null : food / meals;
    final groups = <String, Item>{};
    for (final s in treats) {
      final k = s.group == 'Eating out' ? 'Eating out' : s.name;
      final it = groups.putIfAbsent(k, () => Item(k, 0, key: s.group == 'Eating out' ? null : s.key, n: 0));
      it.kes += s.kes;
      it.n++;
    }
    final items = groups.values.toList()..sort((a, b) => b.kes.compareTo(a.kes));
    insights.add(Insight(
      'treats',
      'Snacks, drinks and eating out',
      perMeal != null && perMeal > 0
          ? 'KES ${kesStr(t)} in the last 30 days. That\'s ${(t / perMeal).round()} home meals at your average of KES ${kesStr(perMeal)}.'
          : 'KES ${kesStr(t)} in the last 30 days.',
      kes: t,
      items: items.take(5).toList(),
      tone: 'watch',
    ));
  }

  // bought often (60 days)
  final often = <String, Item>{};
  for (final s in inRange(all, now.subtract(const Duration(days: 60)), now.add(const Duration(minutes: 1)))) {
    if (s.src == 'manual' || s.src == 'mpesa') continue;
    final k = s.key ?? s.name;
    final it = often.putIfAbsent(k, () => Item(s.name, 0, key: s.key, n: 0));
    it.kes += s.kes;
    it.n++;
  }
  final oft = often.values.where((i) => i.n >= 2).toList()..sort((a, b) => b.n != a.n ? b.n.compareTo(a.n) : b.kes.compareTo(a.kes));
  if (oft.isNotEmpty) {
    insights.add(Insight('often', 'What you buy most',
        'Your regulars over the last two months. Buying the top one in bulk is usually cheaper.',
        items: oft.take(5).toList()));
  }

  // price creep
  final byKey = <String, List<Spend>>{};
  for (final s in all.where((s) => s.key != null && s.src != 'manual')) {
    (byKey[s.key!] ??= []).add(s);
  }
  final creep = <Item>[];
  byKey.forEach((k, l) {
    if (l.length < 2) return;
    l.sort((a, b) => a.t.compareTo(b.t));
    final first = l.first.kes, last = l.last.kes;
    if (first > 0 && last >= first * 1.1) creep.add(Item(l.last.name, last, key: k, extra: 'was ${kesStr(first)}'));
  });
  // the opposite: cheaper than the first time
  final cheaper = <Item>[];
  byKey.forEach((k, l) {
    if (l.length < 2) return;
    final first = l.first.kes, last = l.last.kes;
    if (first > 0 && last <= first * .9) cheaper.add(Item(l.last.name, last, key: k, extra: 'was ${kesStr(first)}'));
  });
  if (cheaper.isNotEmpty) {
    insights.add(Insight('cheaper', 'Cheaper now', 'These cost less than when you first bought them. A good week to cook with them.',
        items: cheaper.take(5).toList(), tone: 'good'));
  }
  if (creep.isNotEmpty) {
    insights.add(Insight('creep', 'Prices going up', 'These cost more than the first time you bought them.', items: creep.take(5).toList(), tone: 'watch'));
  }

  // cost per home meal (this period)
  final mealsHere = cooked.where((c) => !c.$1.isBefore(from) && c.$1.isBefore(to)).length;
  final foodHere = total(rows.where((s) => s.group != 'Eating out' && s.group != 'Other'));
  if (mealsHere > 0 && foodHere > 0) {
    insights.add(Insight('per_meal', 'Each home meal',
        'KES ${kesStr(foodHere / mealsHere)} a meal ${period.noun}, from $mealsHere meal${mealsHere == 1 ? '' : 's'} cooked.',
        kes: foodHere / mealsHere, tone: 'good'));
  }

  // streak under the daily allowance
  if (dayAllow != null) {
    var n = 0;
    for (var k = 0; k < 365; k++) {
      final d = _d(now).subtract(Duration(days: k));
      if (d.isBefore(trackFrom!)) break; // no budget yet that day: nothing to judge
      final spentDay = total(inRange(all, d, d.add(const Duration(days: 1))));
      if (k == 0 && spentDay <= dayAllow) {
        n++;
        continue;
      }
      if (k == 0) break;
      if (spentDay <= dayAllow) {
        n++;
      } else {
        break;
      }
    }
    if (n >= 2) {
      insights.add(Insight('streak', '$n days on budget', 'Every day this run you\'ve stayed under KES ${kesStr(dayAllow)}.', tone: 'good'));
    }
  }

  // category budgets: over this month already, or on pace to be
  if (catBudgets.isNotEmpty) {
    final (m0, m1) = periodRange(Period.month, now);
    final monthRows = inRange(all, m0, m1);
    final mDays = daysIn(Period.month, now), mElapsed = now.day;
    final over = <Item>[];
    catBudgets.forEach((kind, b) {
      if (b <= 0) return;
      final spentK = total(monthRows.where((s) => s.group == kind));
      final proj = spentK / mElapsed * mDays;
      if (spentK > b) {
        over.add(Item(kind, spentK, extra: 'of ${kesStr(b)}'));
      } else if (proj > b * 1.05 && mElapsed >= 5) {
        over.add(Item(kind, spentK, extra: 'heading for ${kesStr(proj)} of ${kesStr(b)}'));
      }
    });
    if (over.isNotEmpty) {
      insights.add(Insight('cat_over', over.length == 1 ? '${over.first.label} is over budget' : 'Over budget this month',
          'Categories past (or on pace to pass) the monthly budget you gave them.', items: over, tone: 'watch'));
    }
  }

  return MoneyReport(
    catBudget: {for (final e in catBudgets.entries) e.key: convertBudget(e.value, Period.month, period, now)},
    period: period,
    from: from,
    to: to,
    spent: spent,
    budget: budget,
    buckets: buckets,
    byKind: byKind,
    rows: rows,
    insights: insights,
    daysLeft: daysLeft,
    projected: projected,
    dailyShare: dayAllow,
    budgetFrom: budgetFrom,
    trackFrom: trackFrom,
  );
}

/// "1,250", no decimals.
String kesStr(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
