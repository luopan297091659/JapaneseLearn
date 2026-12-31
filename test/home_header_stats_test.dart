import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kotabi/screens/home/home_header_stats.dart';

void main() {
  testWidgets('check-in remains visible and tappable in a narrow header',
      (tester) async {
    var tapped = false;
    const headerKey = Key('header');
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              key: headerKey,
              width: 200,
              height: 32,
              child: HomeHeaderStats(
                level: 'N1',
                totalXp: 123456,
                todayXp: 1234,
                checkedIn: true,
                onCheckin: () => tapped = true,
              ),
            ),
          ),
        ),
      ),
    ));

    final header = tester.getRect(find.byKey(headerKey));
    final label = tester.getRect(find.text('已签到'));
    final icon = tester.getRect(find.byIcon(Icons.check_circle_rounded));
    expect(header.contains(label.topLeft), isTrue);
    expect(header.contains(label.bottomRight), isTrue);
    expect(header.contains(icon.topLeft), isTrue);
    expect(header.contains(icon.bottomRight), isTrue);
    await tester.tap(find.text('已签到'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
