import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/mpesa.dart';

void main() {
  test('a supermarket Buy Goods payment', () {
    final p = parseMpesa('TKT1AB2CD3 Confirmed. Ksh1,250.00 paid to NAIVAS SUPERMARKET THIKA RD. on 29/11/26 at 6:05 PM.New M-PESA balance is Ksh3,210.50. Transaction cost, Ksh0.00. Amount you can transact within the day is 498,750.00.');
    expect(p, isNotNull);
    expect(p!.code, 'TKT1AB2CD3');
    expect(p.kes, 1250);
    expect(p.merchant, 'Naivas Supermarket Thika Rd');
    expect(p.at, DateTime(2026, 11, 29, 18, 5));
    expect(p.kind, 'Groceries');
  });

  test('eating out, including delivery apps', () {
    expect(parseMpesa('TKT9ZZ8YY7 Confirmed. Ksh850.00 paid to JAVA HOUSE ABC PLACE. on 28/11/26 at 1:15 PM.New M-PESA balance is Ksh2,000.00.')!.kind, 'Eating out');
    expect(parseMpesa('TKT8XX1WW2 Confirmed. Ksh1,120.00 paid to GLOVO KENYA. on 27/11/26 at 8:40 PM.New M-PESA balance is Ksh900.00.')!.kind, 'Eating out');
  });

  test('a butchery counts as groceries; an unknown shop is found but not food', () {
    expect(parseMpesa('TKT2BB3CC4 Confirmed. Ksh600.00 paid to KAMAU BUTCHERY. on 26/11/26 at 10:02 AM.New M-PESA balance is Ksh500.00.')!.kind, 'Groceries');
    final shop = parseMpesa('TKT3DD4EE5 Confirmed. Ksh2,400.00 paid to TECHZONE ELECTRONICS. on 26/11/26 at 11:30 AM.New M-PESA balance is Ksh100.00.');
    expect(shop, isNotNull);
    expect(shop!.food, isFalse);
  });

  test('money to people, airtime and bills are ignored', () {
    expect(parseMpesa('TKT4FF5GG6 Confirmed. Ksh500.00 sent to JOHN DOE 0712345678 on 25/11/26 at 9:00 AM. New M-PESA balance is Ksh1,000.00.'), isNull);
    expect(parseMpesa('TKT5HH6II7 Confirmed. Ksh1,000.00 sent to KPLC PREPAID for account 12345678 on 25/11/26 at 9:10 AM New M-PESA balance is Ksh0.00.'), isNull);
    expect(parseMpesa('TKT6JJ7KK8 Confirmed. You bought Ksh100.00 of airtime on 25/11/26 at 9:20 AM.'), isNull);
    expect(parseMpesa('Dear customer, your M-PESA statement is ready.'), isNull);
  });

  test('morning and noon times', () {
    expect(parseMpesa('TKT7LL8MM9 Confirmed. Ksh90.00 paid to MAMA MBOGA SHOP. on 1/12/26 at 12:30 PM.New M-PESA balance is Ksh10.00.')!.at, DateTime(2026, 12, 1, 12, 30));
    expect(parseMpesa('TKT7LL8MN0 Confirmed. Ksh90.00 paid to MAMA MBOGA SHOP. on 1/12/26 at 12:05 AM.New M-PESA balance is Ksh10.00.')!.at, DateTime(2026, 12, 1, 0, 5));
  });
}
