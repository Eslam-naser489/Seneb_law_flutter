import 'dart:io';
import 'features/backup/presentation/vault_unlock.dart';
import 'features/splash/presentation/splash_screen.dart';
import 'core/storage/office_cipher.dart';
import 'features/subscription/subscription_controller.dart';
import 'features/subscription/subscription_service.dart';
import 'features/subscription/subscription_ui.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seneb_law/app/router.dart';
import 'package:seneb_law/features/treasury/presentation/cubit/treasury_cubit.dart';
import 'package:seneb_law/app/theme/app_theme.dart';
import 'package:seneb_law/features/lawyers/presentation/office_gate.dart';

import 'package:seneb_law/core/database/database.dart';
import 'package:seneb_law/core/database/app_repository.dart';
import 'package:seneb_law/features/finance/data/installment_reminders.dart';

import 'package:seneb_law/features/clients/presentation/cubit/clients_cubit.dart';
import 'package:seneb_law/features/cases/presentation/cubit/cases_cubit.dart';
import 'package:seneb_law/features/sessions/presentation/cubit/sessions_cubit.dart';

import 'package:seneb_law/l10n/app_localizations.dart';

RandomAccessFile? _instanceLease;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SplashScreen(startup: true),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  final splashTime = Future<void>.delayed(const Duration(seconds: 3));

  try {
    var root = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'seneb_law'),
    );
    await root.create(recursive: true);
    if (_instanceLease == null) {
      final lease = await File(
        p.join(root.path, 'instance.lock'),
      ).open(mode: FileMode.append);
      try {
        await lease.lock(FileLock.exclusive);
        _instanceLease = lease;
      } catch (_) {
        await lease.close();
        rethrow;
      }
    }
    final recovered = Directory(p.join(root.path, 'recovered-office'));
    if (await recovered.exists()) root = recovered;
    final file = File(p.join(root.path, 'seneb_law_db.sqlite'));
    final setup = !await file.exists() || await OfficeCipher.isPlain(file);
    await splashTime;
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: VaultUnlock(
          setup: setup,
          restore: !await file.exists()
              ? (cipher, archive) async {
                  await cipher.restore(archive, recovered);
                  root = recovered;
                }
              : null,
          unlock: (cipher) async {
            final db = AppDatabase.secured(root, cipher);
            final repository = AppRepository(db, storageRoot: root);
            try {
              await repository.initialize();
            } catch (_) {
              await db.close();
              rethrow;
            }
            final access = OfficeAccess(repository);
            InstallmentReminders(db).start();
            final subscriptions = SubscriptionService(directory: root, cipher: cipher);
            runApp(
              OfficeGate(
                access: access,
                workspace: (scoped) =>
                    SenebLawApp(key: ObjectKey(scoped.session), repository: scoped,
                      subscriptions: subscriptions, onLock: access.lock),
              ),
            );
          },
        ),
      ),
    );
  } catch (_) {
    await _instanceLease?.close();
    _instanceLease = null;
    runApp(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('ar')],
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'تعذر فتح البيانات بأمان. لم يبدأ تشغيل البرنامج. '
                    'راجع مساحة التخزين والمستندات الأصلية والنسخة الاحتياطية قبل المحاولة.',
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: main,
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SenebLawApp extends StatefulWidget {
  final AppRepository repository;
  final VoidCallback? onLock;

  final SubscriptionService? subscriptions;
  const SenebLawApp({super.key, required this.repository, this.onLock, this.subscriptions});

  @override
  State<SenebLawApp> createState() => _SenebLawAppState();
}

class _SenebLawAppState extends State<SenebLawApp> {
  late final ScopedAppRepository? _workspace =
      widget.repository is ScopedAppRepository
      ? widget.repository as ScopedAppRepository
      : null;
  late final _subscription = widget.subscriptions?.enabled == true && _workspace != null
      ? SubscriptionController(service: widget.subscriptions!, staffId: _workspace.staff.id)
      : null;

  @override
  void initState() {
    super.initState();
    _subscription?.start();
  }

  late final _router = createAppRouter(
    subscription: _subscription,
    workspace: _workspace,
    onLock: widget.onLock,
  );

  @override
  void dispose() {
    _router.dispose();
    _subscription?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    return RepositoryProvider.value(
      value: repository,

      child: MultiBlocProvider(
        providers: [
          // إدارة الموكلين
          BlocProvider(create: (context) => ClientsCubit(repository)),

          // إدارة القضايا
          BlocProvider(create: (context) => CasesCubit(repository)),

          // إدارة الجلسات
          BlocProvider(create: (context) => SessionsCubit(repository)),

          // إدارة الخزينة
          BlocProvider(create: (context) => TreasuryCubit(repository)),
        ],

        child: MaterialApp.router(
          locale: const Locale('ar'),

          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],

          supportedLocales: const [Locale('ar'), Locale('en')],

          onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,

          theme: AppTheme.lightTheme,

          routerConfig: _router,
          builder: _workspace == null
              ? null
              : (context, child) => CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.keyK,
                      control: true,
                    ): () {
                      if (_router.routeInformationProvider.value.uri.path !=
                          '/search') {
                        _router.push('/search');
                      }
                    },
                  },
                    child: Focus(autofocus: true, child: _subscription == null ? child! :
                      Column(children: [
                        SubscriptionBanner(controller: _subscription, onOpen: () {
                          if (_router.routeInformationProvider.value.uri.path != '/subscription') {
                            _router.push('/subscription');
                          }
                        }),
                        Expanded(child: child!),
                      ])),
                  ),

          debugShowCheckedModeBanner: false,
        ),
      ),
    );
  }
}
