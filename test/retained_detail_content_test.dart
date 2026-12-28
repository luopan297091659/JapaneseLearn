import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kotabi/widgets/retained_detail_content.dart';

void main() {
  testWidgets('loading keeps content in place and blocks interaction', (tester) async {
    var taps = 0;
    Widget page(bool loading) => MaterialApp(
      home: Scaffold(
        body: RetainedDetailContent(
          loading: loading,
          child: Center(child: TextButton(
            onPressed: () => taps++,
            child: const Text('当前内容'),
          )),
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    final position = tester.getCenter(find.text('当前内容'));
    await tester.pumpWidget(page(true));
    expect(tester.getCenter(find.text('当前内容')), position);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('当前内容'), warnIfMissed: false);
    expect(taps, 0);
    await tester.pumpWidget(page(false));
    await tester.tap(find.text('当前内容'));
    expect(taps, 1);
  });
}
