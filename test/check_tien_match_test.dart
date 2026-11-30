import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/check_tien_match.dart';
import 'package:so_thu_nhap/check_tien_models.dart';
import 'package:so_thu_nhap/db.dart';

Trip t(String code, int price, {String date = '2026-11-01'}) => Trip(
      date: date, route: 'Nội Thành', from: ['A'], to: ['B'], price: price, note: '$code · 10:00–12:00', vehicle: vehicles[0]);

void main() {
  test('chia nhóm khớp, lệch, thiếu, công ty chưa có', () {
    final cty = [
      const CompanyTrip(code: 'LT9DMS7UZ5B7H', date: '2026-11-01', fee: 198400),
      const CompanyTrip(code: 'LT9DMRN4YWN74', date: '2026-11-15', fee: 226560),
      const CompanyTrip(code: 'LT9DM73F3MK97', date: '2026-11-29', fee: 176640),
    ];
    final so = [
      t('LT9DMS7UZ5B7H', 198400),
      t('LT9DMRN4YWN74', 198400), // lệch
      t('LT9DM6YTAJ4HA', 78080, date: '2026-11-30'), // sổ có, công ty chưa
    ];
    final m = matchCompanyWithSo(cty, so);
    expect(m.khop.single.code, 'LT9DMS7UZ5B7H');
    expect(m.lech.single.code, 'LT9DMRN4YWN74');
    expect(m.lech.single.so!.price, 198400);
    expect(m.lech.single.company!.feeRound, 226560);
    expect(m.thieu.single.code, 'LT9DM73F3MK97');
    expect(m.chuaCo.single.code, 'LT9DM6YTAJ4HA');
    expect(m.companyCount, 3);
    expect(m.pct, 33); // 1/3
    expect(m.soTripMoney, 198400 + 198400 + 78080);
  });

  test('đúng tiền sai ngày vẫn là khớp tiền (không vào lệch tiền); chuyến sổ không mã đứng riêng', () {
    final cty = [
      const CompanyTrip(code: 'LT9DMSYNTH0011', date: '2026-11-19', fee: 176640),
      const CompanyTrip(code: 'LT9DMSYNTH0022', date: '2026-11-04', fee: 198400),
      const CompanyTrip(code: 'LT9DMSYNTH0033', date: '2026-11-16', fee: 198400),
    ];
    final so = [
      t('LT9DMSYNTH0011', 176640, date: '2026-11-20'), // đúng tiền, lệch ngày
      t('LT9DMSYNTH0022', 176640, date: '2026-11-04'), // lệch tiền
      Trip(date: '2026-11-16', route: 'Nội Thành', from: ['A'], to: ['B'], price: 198400, note: '', vehicle: vehicles[0]), // không mã
    ];
    final m = matchCompanyWithSo(cty, so);
    expect(m.khop.single.code, 'LT9DMSYNTH0011');
    expect(m.saiNgay.single.code, 'LT9DMSYNTH0011');
    expect(m.lech.single.code, 'LT9DMSYNTH0022');
    expect(m.thieu.single.code, 'LT9DMSYNTH0033', reason: 'không tự nối chuyến không mã');
    expect(m.khongMa, hasLength(1));
    expect(m.chuaCo, isEmpty);
  });
}
