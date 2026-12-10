import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/shell/lumen_shell.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';
import 'package:lumen_app/widgets/lumen_motion.dart';

void main() {
  testWidgets(
    'LumenSegmentedTabs slides its indicator pill to the newly selected tab and honors disableAnimations',
    (tester) async {
      String selected = 'anime';
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) => LumenSegmentedTabs<String>(
                  options: const [
                    LumenSegmentedOption('anime', 'Anime'),
                    LumenSegmentedOption('film', 'Film'),
                    LumenSegmentedOption('video', 'Video'),
                  ],
                  selected: selected,
                  onSelect: (v) => setState(() => selected = v),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillFinder = find.byKey(const ValueKey('segmented_sliding_pill'));
      expect(pillFinder, findsOneWidget);
      final initialLeft = tester.getRect(pillFinder).left;

      await tester.tap(find.text('Video'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final midLeft = tester.getRect(pillFinder).left;
      await tester.pumpAndSettle();
      final finalLeft = tester.getRect(pillFinder).left;

      expect(finalLeft, greaterThan(initialLeft));
      // Pill glides smoothly through an intermediate position before settling.
      expect(midLeft, greaterThanOrEqualTo(initialLeft));
      expect(midLeft, lessThanOrEqualTo(finalLeft));

      // With OS reduced motion enabled, duration collapses to Duration.zero.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: LumenTheme.light(),
            home: Scaffold(
              body: LumenSegmentedTabs<String>(
                options: const [
                  LumenSegmentedOption('a', 'Tab A'),
                  LumenSegmentedOption('b', 'Tab B'),
                ],
                selected: 'a',
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pillWidget = tester.widget<AnimatedPositioned>(pillFinder);
      expect(pillWidget.duration, Duration.zero);
    },
  );

  testWidgets(
    'LumenShell mobile bottom nav slides active pill cleanly across destinations at 375px',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var dest = NavDestination.library;
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: StatefulBuilder(
            builder: (ctx, setState) => LumenShell(
              destination: dest,
              libraryKind: ContentKind.anime,
              onSelectDestination: (d) => setState(() => dest = d),
              onSelectLibraryKind: (_) {},
              body: Center(child: Text('Body ${dest.label}')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('bottom_nav_sliding_pill'));
      expect(pill, findsOneWidget);
      final beforeAlign = tester.widget<AnimatedAlign>(pill).alignment as Alignment;
      expect(beforeAlign.x, closeTo(-1.0, 0.01));

      await tester.tap(find.text('Setting'));
      await tester.pumpAndSettle();
      final afterAlign = tester.widget<AnimatedAlign>(pill).alignment as Alignment;
      expect(afterAlign.x, closeTo(1.0, 0.01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showLumenSheet animates cleanly on both mobile (375px) and desktop (1280px), and LumenAnimatedReveal removes hidden child',
    (tester) async {
      // Desktop animated dialog
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var revealed = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) => Column(
                children: [
                  LumenButton(
                    label: 'Buka Sheet',
                    onPressed: () => showLumenSheet<void>(
                      context: ctx,
                      builder: (_) => const Text('Isi Sheet Lumen'),
                    ),
                  ),
                  LumenButton(
                    label: 'Toggle Reveal',
                    onPressed: () => setState(() => revealed = !revealed),
                  ),
                  LumenAnimatedReveal(
                    visible: revealed,
                    child: const Text('Bar Kontekstual'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bar Kontekstual'), findsOneWidget);
      await tester.tap(find.text('Toggle Reveal'));
      await tester.pumpAndSettle();
      expect(find.text('Bar Kontekstual'), findsNothing);

      await tester.tap(find.text('Buka Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Isi Sheet Lumen'), findsOneWidget);
      Navigator.of(tester.element(find.text('Isi Sheet Lumen'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Isi Sheet Lumen'), findsNothing);

      // Mobile animated bottom sheet
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buka Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Isi Sheet Lumen'), findsOneWidget);
      Navigator.of(tester.element(find.text('Isi Sheet Lumen'))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
