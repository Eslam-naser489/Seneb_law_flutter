import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/core/database/database.dart';
import 'package:seneb_law/features/lawyers/domain/office_models.dart';
import 'package:seneb_law/features/sessions/presentation/daily_court_roll.dart';

void main() {
  late AppDatabase db;
  late OfficeAccess access;
  late ScopedAppRepository repo;
  late String caseId;
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 10, 15);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    access = OfficeAccess(AppRepository(db));
    await access.bootstrapOwner('مالك', '481637');
    await access.signIn((await access.unlockProfiles()).single.id, '481637');
    repo = access.workspace(access.session!);
    final client = await repo.addClient(name: 'موكل');
    caseId = await repo.addCase(clientId: client, caseNumber: '123');
    await repo.addSession(
      caseId: caseId,
      sessionDate: now,
      courtLocation: 'محكمة القاهرة',
      circleNumber: '3',
    );
  });
  tearDown(() async {
    access.dispose();
    await db.close();
  });

  test(
    'decision and adjournment commit together; stale and invalid edits cannot duplicate the next hearing',
    () async {
      final initial = (await repo.getTodaySessions()).single.session;
      Future<void> record(int revision, DateTime day, {int? nextRevision}) =>
          repo.recordHearingResult(
            sessionId: initial.id,
            revision: revision,
            decision: 'تأجيل',
            reason: 'قرار المحكمة',
            nextDate: day,
            nextRevision: nextRevision,
          );
      await expectLater(
        record(initial.revision, now),
        throwsA(isA<OfficeFailure>()),
      );
      expect((await repo.getTodaySessions()).single.session.decision, isNull);
      await record(initial.revision, tomorrow);
      await expectLater(
        record(initial.revision, tomorrow),
        throwsA(isA<OfficeFailure>()),
      );
      final result = (await repo.getTodaySessions()).single;
      expect(result.session.decision, 'تأجيل');
      final next = (await repo.getTomorrowSessions()).single.session;
      expect(result.nextHearing?.id, next.id);
      expect(next.sessionDate, tomorrow);
      expect(next.circleNumber, '3');
      final later = DateTime(now.year, now.month, now.day + 3);
      await record(result.session.revision, later, nextRevision: next.revision);
      expect(await repo.getTomorrowSessions(), isEmpty);
      expect(
        (await repo.getTodaySessions()).single.nextHearing?.sessionDate,
        later,
      );
      expect(await repo.getCaseSessions(caseId), hasLength(2));
    },
  );

  testWidgets('roll groups hearings and opens the decision from its case', (
    tester,
  ) async {
    final rows = await tester.runAsync(() async {
      await repo.addSession(
        caseId: caseId,
        sessionDate: now,
        courtLocation: 'محكمة القاهرة',
      );
      return repo.getTodaySessions();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyCourtRoll(
              sessions: rows!,
              workspace: repo,
              reload: () async {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('محكمة القاهرة'), findsOneWidget);
    expect(find.text('تسجيل القرار والميعاد'), findsNWidgets(2));
    await tester.tap(find.text('تسجيل القرار والميعاد').first);
    await tester.pumpAndSettle();
    expect(find.text('قرار الجلسة · 123'), findsOneWidget);
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('هذا الحقل مطلوب.'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
  });
}
