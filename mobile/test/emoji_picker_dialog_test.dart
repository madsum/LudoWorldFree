import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/game/presentation/widgets/emoji_picker_dialog.dart';
import 'package:mobile/features/game/presentation/widgets/mjolnir_icon.dart';

void main() {
  testWidgets('ShinyEmoji renders opaque bright text under darkTheme',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Center(
            child: ShinyEmoji(emoji: '😀', size: 42),
          ),
        ),
      ),
    );

    final textWidget = tester.widget<Text>(find.text('😀'));
    expect(textWidget.style?.color, const Color(0xFFFFFFFF));
    expect(textWidget.textScaler, TextScaler.noScaling);
    expect(find.byType(ColorFiltered), findsOneWidget);
  });

  testWidgets('ShinyEmoji renders MjolnirIcon for mjolnir', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: ShinyEmoji(emoji: 'mjolnir', size: 44),
          ),
        ),
      ),
    );

    expect(find.byType(MjolnirIcon), findsOneWidget);
  });

  testWidgets('EmojiPickerDialog navigates categories and returns selected emoji',
      (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  picked = await EmojiPickerDialog.show(context);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Smileys & Emotion'), findsOneWidget);
    expect(find.text('1 / 10'), findsOneWidget);

    await tester.tap(find.text('NEXT'));
    await tester.pumpAndSettle();
    expect(find.text('Symbols'), findsOneWidget);
    expect(find.text('2 / 10'), findsOneWidget);

    await tester.tap(find.text('BACK'));
    await tester.pumpAndSettle();
    expect(find.text('Smileys & Emotion'), findsOneWidget);

    await tester.tap(find.text('😀'));
    await tester.pumpAndSettle();
    expect(picked, '😀');
  });
}
