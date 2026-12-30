import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kotabi/config/top_bar_sizes.dart';
import 'package:Kotabi/main.dart';

void main() {
  testWidgets('all appearance themes use the compact standard toolbar',
      (tester) async {
    final themes = [
      AppTheme.light,
      AppTheme.dark,
      AppTheme.animeLight,
      AppTheme.animeDark,
      AppTheme.sakuraLight,
      AppTheme.sakuraDark,
    ];
    for (final theme in themes) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(appBar: AppBar(title: const Text('菜单'))),
      ));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AppBar)).height, TopBarSizes.standard);
    }
  });
}
