// ABOUTME: Widget tests for how a finished drill session leaves the screen and logs history.
// ABOUTME: A session that ends under an open sheet or dialog must close itself and log only once.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermit_prov_app/app.dart';
import 'package:hermit_prov_app/core/di/app_services.dart';
import 'package:hermit_prov_app/data/crash/no_op_crash_report_service.dart';
import 'package:hermit_prov_app/data/device/fake_screen_awake_service.dart';
import 'package:hermit_prov_app/data/repositories/in_memory_app_preferences_repository.dart';
import 'package:hermit_prov_app/data/repositories/in_memory_drill_settings_repository.dart';
import 'package:hermit_prov_app/data/repositories/in_memory_journal_repository.dart';
import 'package:hermit_prov_app/data/repositories/in_memory_practice_history_repository.dart';
import 'package:hermit_prov_app/data/repositories/in_memory_prompt_repository.dart';
import 'package:hermit_prov_app/data/tts/fake_tts_service.dart';
import 'package:hermit_prov_app/domain/drills/drill_id.dart';
import 'package:hermit_prov_app/domain/drills/drill_segment.dart';
import 'package:hermit_prov_app/domain/drills/drill_session_controller.dart';
import 'package:hermit_prov_app/features/practice/drill_session_shell.dart';

/// Default Character Creation: 2 characters, first and return pass, 60 s each.
const _sessionLength = Duration(minutes: 4);

void main() {
  late InMemoryPracticeHistoryRepository history;

  /// Starts Character Creation and runs it to ten seconds before the end.
  Future<void> runNearlyToEnd(WidgetTester tester) async {
    history = InMemoryPracticeHistoryRepository();
    await tester.pumpWidget(
      AppServices(
        promptRepository: InMemoryPromptRepository(),
        drillSettingsRepository: InMemoryDrillSettingsRepository(),
        practiceHistoryRepository: history,
        journalRepository: InMemoryJournalRepository(),
        appPreferencesRepository: InMemoryAppPreferencesRepository(),
        ttsService: FakeTtsService(),
        crashReportService: const NoOpCrashReportService(),
        screenAwakeService: FakeScreenAwakeService(),
        child: const HermitProvApp(),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.text('Character Creation', skipOffstage: false);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start_button')));
    await tester.pump();
    await tester.pump(_sessionLength - const Duration(seconds: 10));
  }

  Future<void> runPastEnd(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
  }

  Future<void> expectClosedAndLoggedOnce() async {
    expect(find.byType(DrillSessionShell, skipOffstage: false), findsNothing);
    expect(find.text('Choose Your Drill'), findsWidgets);
    expect(await history.getSessions(), hasLength(1));
  }

  testWidgets('ending with nothing open returns to Practice', (tester) async {
    await runNearlyToEnd(tester);

    await runPastEnd(tester);

    await expectClosedAndLoggedOnce();
  });

  testWidgets('ending under the instructions sheet closes the session',
      (tester) async {
    await runNearlyToEnd(tester);
    await tester.tap(find.byKey(const Key('session_info_button')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    await runPastEnd(tester);

    expect(find.byType(BottomSheet), findsNothing);
    await expectClosedAndLoggedOnce();
  });

  testWidgets('ending under "Leave drill?" closes the session', (tester) async {
    await runNearlyToEnd(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave drill?'), findsOneWidget);

    await runPastEnd(tester);

    expect(find.text('Leave drill?'), findsNothing);
    await expectClosedAndLoggedOnce();
  });

  testWidgets('Stop on a finished session does not log it again',
      (tester) async {
    final repo = InMemoryPracticeHistoryRepository();
    final controller = DrillSessionController(
      segments: [
        const DrillSegment(
          id: 'only',
          type: DrillSegmentType.timed,
          duration: Duration(seconds: 40),
          label: 'Only',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DrillSessionShell(
          controller: controller,
          // A caller that leaves the finished session on screen.
          onSessionEnd: () {},
          historyRepository: repo,
          drillId: DrillId.characterCreation,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('start_button')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 41));
    expect(await repo.getSessions(), hasLength(1));

    await tester.tap(find.byKey(const Key('stop_end_button')));
    await tester.pump();

    expect(await repo.getSessions(), hasLength(1));
  });
}
