import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/home/presentation/widgets/lobby_header_bar.dart';

void main() {
  testWidgets('header touch targets stay separate across mobile widths',
      (tester) async {
    final oldSize = tester.view.physicalSize;
    final oldPixelRatio = tester.view.devicePixelRatio;
    tester.view.devicePixelRatio = 1;

    for (final width in [
      320.0,
      350.0,
      360.0,
      375.0,
      390.0,
      430.0,
      480.0,
      496.0,
      650.0,
    ]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(_headerHarness());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'width: $width');
      final profileRect = tester.getRect(
        find.byKey(const ValueKey('lobby-profile-action')),
      );
      final settingsRect = tester.getRect(
        find.byKey(const ValueKey('lobby-settings-action')),
      );
      final inboxRect = tester.getRect(
        find.byKey(const ValueKey('lobby-inbox-action')),
      );
      final coinRect = tester.getRect(
        find.byKey(const ValueKey('lobby-coin-pill')),
      );
      final diamondRect = tester.getRect(
        find.byKey(const ValueKey('lobby-diamond-pill')),
      );

      expect(profileRect.size, const Size(44, 44), reason: 'width: $width');
      expect(settingsRect.size, const Size(44, 44), reason: 'width: $width');
      expect(inboxRect.size, const Size(44, 44), reason: 'width: $width');
      expect(profileRect.right, lessThanOrEqualTo(settingsRect.left));
      expect(settingsRect.right, lessThanOrEqualTo(inboxRect.left));
      expect(coinRect.left, greaterThanOrEqualTo(inboxRect.right));
      expect(coinRect.right, lessThanOrEqualTo(width));
      expect(diamondRect.right, lessThanOrEqualTo(width));

      if (width < 390) {
        expect(coinRect.size, const Size(78, 24));
        expect(diamondRect.size, const Size(78, 24));
      }
    }

    tester.view.physicalSize = oldSize;
    tester.view.devicePixelRatio = oldPixelRatio;
  });

  testWidgets('profile, settings and inbox taps are independent',
      (tester) async {
    final oldSize = tester.view.physicalSize;
    final oldPixelRatio = tester.view.devicePixelRatio;
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    final taps = <String>[];

    await tester.pumpWidget(_headerHarness(
      onProfile: () => taps.add('profile'),
      onSettings: () => taps.add('settings'),
      onInbox: () => taps.add('inbox'),
      unreadAnnouncementCount: 1,
    ));

    for (final entry in [
      (
        key: const ValueKey('lobby-profile-action'),
        expected: 'profile',
      ),
      (
        key: const ValueKey('lobby-settings-action'),
        expected: 'settings',
      ),
      (
        key: const ValueKey('lobby-inbox-action'),
        expected: 'inbox',
      ),
    ]) {
      taps.clear();
      await tester.tap(find.byKey(entry.key));
      await tester.pump();
      expect(taps, [entry.expected]);
    }

    tester.view.physicalSize = oldSize;
    tester.view.devicePixelRatio = oldPixelRatio;
  });
}

Widget _headerHarness({
  VoidCallback? onProfile,
  VoidCallback? onSettings,
  VoidCallback? onInbox,
  int unreadAnnouncementCount = 0,
}) =>
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            LobbyHeaderBar(
              playerName: 'Player',
              avatarUrl: null,
              countryFlag: '🌐',
              diamonds: 100,
              coins: 14500,
              coinWalletKey: const ValueKey('lobby-coin-pill'),
              onProfilePressed: onProfile ?? () {},
              onSettingsPressed: onSettings ?? () {},
              onInboxPressed: onInbox ?? () {},
              onFeedbackPressed: () {},
              unreadAnnouncementCount: unreadAnnouncementCount,
              onShopPressed: () {},
            ),
            const Expanded(child: SizedBox.expand()),
          ],
        ),
      ),
    );
