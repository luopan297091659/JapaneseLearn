import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kotabi/widgets/automatic_study_button.dart';

void main() {
  testWidgets('automatic study button shows its state and toggles',
      (tester) async {
    var active = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, setState) => AutomaticStudyButton(
        active: active,
        onPressed: () => setState(() => active = !active),
      ),
    ))));
    expect(find.text('自动学习'), findsOneWidget);
    await tester.tap(find.text('自动学习'));
    await tester.pump();
    expect(find.text('自动中'), findsOneWidget);
  });
}
