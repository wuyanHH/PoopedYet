import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/calendar/layout.dart';
import 'package:pooped_yet/src/data/database.dart';
import 'package:pooped_yet/src/data/queries.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/calendar/day_cell.dart';

void main() {
  testWidgets('DayCell 在 1.3× 大字号 + 休角标 + 2行成员徽标 + 纪念日微点下零溢出', (tester) async {
    final p1 = Pooper(
      id: 'p1',
      name: '我',
      iconKey: 'dog',
      avatarBlob: null,
      remark: null,
      isDefault: true,
      archivedAt: null,
      sortOrder: 0,
      createdAt: DateTime(2026),
      updatedAtMs: 0,
      archiveUpdatedAtMs: 0,
    );
    final p2 = Pooper(
      id: 'p2',
      name: '她',
      iconKey: 'cat',
      avatarBlob: null,
      remark: null,
      isDefault: false,
      archivedAt: null,
      sortOrder: 1,
      createdAt: DateTime(2026),
      updatedAtMs: 0,
      archiveUpdatedAtMs: 0,
    );
    final badges = [
      PooperCount(pooper: p1, count: 2),
      PooperCount(pooper: p2, count: 1),
    ];

    const scale = 1.3;
    final h = cellHeightFor(scale, badgeRows: 2);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light().copyWith(extensions: const [PoopTokens.light]),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 46,
                height: h,
                child: DayCell(
                  date: DateTime(2026, 12, 28),
                  inMonth: true,
                  isToday: true,
                  isSelected: false,
                  isWeekend: false,
                  badges: badges,
                  holiday: HolidayKind.off,
                  hasTimeMarker: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
