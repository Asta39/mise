// M-Pesa confirmation messages -> food spending. Runs on the phone only.
//
// Only payments to merchants ("... paid to NAIVAS SUPERMARKET. on ...", Buy Goods
// and Pay Bill). Money sent to people, withdrawals, airtime and reversals are ignored.

class MpesaPayment {
  MpesaPayment(this.code, this.kes, this.merchant, this.at, this.kind);
  final String code; // the transaction code, so a message is only ever added once
  final double kes;
  final String merchant;
  final DateTime at;
  final String? kind; // Groceries | Eating out | null (not recognised as food)
  bool get food => kind != null;
}

final _paid = RegExp(
  r'^([A-Z0-9]{8,12})\s+Confirmed\.?\s+Ksh\s?([\d,]+(?:\.\d{1,2})?)\s+(?:paid to|sent to)\s+(.+?)\.?\s+(?:for account\s+\S+\s+)?on\s+(\d{1,2})/(\d{1,2})/(\d{2,4})\s+at\s+(\d{1,2}):(\d{2})\s*([AP]M)',
  caseSensitive: false,
);

final _grocer = RegExp(
  r'naivas|carrefour|quick ?mart|chandarana|cleanshelf|clean shelf|tuskys|magunas|eastmatt|uchumi|khetia|mulleys|jaharis|super ?market|supermkt|minimart|mini mart|grocer|greengrocer|mama mboga|mboga|fruits|vegetable|butcher|butchery|meat|poultry|kuku|dairy|milk|bakery|bread|green ?spoon|zucchini|foodplus|shop ?n ?save',
  caseSensitive: false,
);

final _eatOut = RegExp(
  r'kfc|java|chicken inn|pizza inn|pizza|galito|artcaffe|art caffe|cafe|coffee|restaurant|hotel|grill|kitchen|eatery|burger|chips|nyama ?choma|glovo|uber ?eats|bolt ?food|jumia food|dominos|domino|subway|debonairs|steers|creamy inn|mcdonald|wendy|kilimanjaro|big square|cj.?s',
  caseSensitive: false,
);

/// Looks like a person (a name and a phone number), not a business.
final _person = RegExp(r'\b0?7\d{8}\b|\b0?1\d{8}\b|\+?2547\d{8}');

/// One M-Pesa message, or null if it isn't a merchant payment.
MpesaPayment? parseMpesa(String body) {
  final m = _paid.firstMatch(body.trim());
  if (m == null) return null;
  final to = m.group(3)!.trim();
  if (_person.hasMatch(to)) return null; // money to a person
  if (RegExp(r'airtime|safaricom offers|kplc|water|zuku|dstv|gotv|loan|fuliza|m-shwari|reversal', caseSensitive: false).hasMatch(to)) return null;
  final kes = double.parse(m.group(2)!.replaceAll(',', ''));
  var year = int.parse(m.group(6)!);
  if (year < 100) year += 2000;
  var hour = int.parse(m.group(7)!) % 12;
  if (m.group(9)!.toUpperCase() == 'PM') hour += 12;
  final at = DateTime(year, int.parse(m.group(5)!), int.parse(m.group(4)!), hour, int.parse(m.group(8)!));
  final merchant = _tidy(to);
  final kind = _eatOut.hasMatch(to) ? 'Eating out' : _grocer.hasMatch(to) ? 'Groceries' : null;
  return MpesaPayment(m.group(1)!.toUpperCase(), kes, merchant, at, kind);
}

/// "NAIVAS SUPERMARKET THIKA RD" -> "Naivas Supermarket Thika Rd"
String _tidy(String s) => s
    .split(RegExp(r'\s+'))
    .map((w) => w.length <= 2 && w == w.toUpperCase() && !RegExp(r'[A-Z]{2}').hasMatch(w) ? w : (w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()))
    .join(' ');
