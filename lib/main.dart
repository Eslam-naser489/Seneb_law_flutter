import 'dart:io';
import 'features/auth/account_screen.dart';
import 'features/auth/account_auth.dart';
import 'features/auth/account_session.dart';
import 'features/backup/presentation/backup_screen.dart';
import 'features/splash/presentation/splash_screen.dart';
import 'features/subscription/subscription_controller.dart';
import 'features/subscription/subscription_service.dart';
import 'features/subscription/subscription_ui.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'app/settings/appearance_settings.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seneb_law/app/router.dart';
import 'package:seneb_law/features/treasury/presentation/cubit/treasury_cubit.dart';
import 'package:seneb_law/app/theme/app_theme.dart';
import 'package:seneb_law/features/lawyers/presentation/office_gate.dart';

import 'package:seneb_law/core/database/app_repository.dart';

import 'package:seneb_law/features/clients/presentation/cubit/clients_cubit.dart';
import 'package:seneb_law/features/cases/presentation/cubit/cases_cubit.dart';
import 'package:seneb_law/features/sessions/presentation/cubit/sessions_cubit.dart';

import 'package:seneb_law/l10n/app_localizations.dart';

RandomAccessFile? _instanceLease;

class StartupSplashApp extends StatelessWidget {
  const StartupSplashApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: SplashScreen(startup: true),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(const StartupSplashApp());
  await WidgetsBinding.instance.endOfFrame;
  final splashTime = Future<void>.delayed(const Duration(seconds: 3));

  try {
    final root = Directory(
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
    final settings = AppearanceSettings(
      file: File(p.join(root.path, 'appearance.json')),
    );
    await settings.load();
    AppearanceSettings.current = settings;
    await splashTime;
    _showAccounts(root);
  } catch (_) {
    await _instanceLease?.close();
    _instanceLease = null;
    runApp(
      MaterialApp(
        key: const ValueKey('startup-error'),
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: AppearanceSettings.current.themeMode,
        locale: AppearanceSettings.current.locale,
        localizationsDelegates: AppearanceSettings.delegates,
        supportedLocales: AppearanceSettings.locales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.bilingual(
                        'تعذر فتح البيانات بأمان. راجع مساحة التخزين والمستندات الأصلية والنسخة الاحتياطية قبل المحاولة.',
                        'Could not open the data safely. Check available storage, original documents, and the backup before retrying.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: main,
                      child: Text(context.bilingual('إعادة المحاولة', 'Retry')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _showAccounts(Directory root, {bool restoreSession = true}) {
  final auth = AccountAuth();
  final settings = AppearanceSettings.current;
  runApp(
    MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: AppearanceSettings.locales,
      localizationsDelegates: AppearanceSettings.delegates,
      home: AccountScreen(
        auth: auth,
        restoreSession: restoreSession,
        root: root,
        onOpen: (office, subscriptions, store) {
          final access = office.access;
          runApp(
            OfficeGate(
              access: access,
              onLocked: () async {
                runApp(const StartupSplashApp());
                await WidgetsBinding.instance.endOfFrame;
                try {
                  await Future.wait([auth.signOut(), office.close()]);
                } finally {
                  _showAccounts(root, restoreSession: false);
                }
              },
              workspace: (scoped) => AccountSession(
                auth: auth,
                sync: office.sync,
                onRevoked: access.lock,
                child: RecoveryDetails(
                  phrase: scoped.isOwner ? office.phrase : null,
                  pin: scoped.isOwner && office.phrase == store.generatedPhrase
                      ? store.ownerPin
                      : null,
                  child: SenebLawApp(
                    key: ObjectKey(scoped.session),
                    repository: scoped,
                    subscriptions: subscriptions,
                    onLock: access.lock,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class SenebLawApp extends StatefulWidget {
  final AppRepository repository;
  final VoidCallback? onLock;

  final SubscriptionService? subscriptions;
  const SenebLawApp({
    super.key,
    required this.repository,
    this.onLock,
    this.subscriptions,
  });

  @override
  State<SenebLawApp> createState() => _SenebLawAppState();
}

class _SenebLawAppState extends State<SenebLawApp> {
  late final ScopedAppRepository? _workspace =
      widget.repository is ScopedAppRepository
      ? widget.repository as ScopedAppRepository
      : null;
  late final _subscription =
      widget.subscriptions?.enabled == true && _workspace != null
      ? SubscriptionController(
          service: widget.subscriptions!,
          staffId: _workspace.staff.id,
        )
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

        child: ListenableBuilder(
          listenable: AppearanceSettings.current,
          builder: (context, _) => MaterialApp.router(
            locale: AppearanceSettings.current.locale,
            localizationsDelegates: AppearanceSettings.delegates,
            supportedLocales: AppearanceSettings.locales,
            onGenerateTitle: (context) =>
                AppLocalizations.of(context)!.appTitle,

            theme: AppTheme.lightTheme,

            darkTheme: AppTheme.darkTheme,
            themeMode: AppearanceSettings.current.themeMode,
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
                    child: Focus(
                      autofocus: true,
                      child: _subscription == null
                          ? child!
                          : Column(
                              children: [
                                SubscriptionBanner(
                                  controller: _subscription,
                                  onOpen: () {
                                    if (_router
                                            .routeInformationProvider
                                            .value
                                            .uri
                                            .path !=
                                        '/subscription') {
                                      _router.push('/subscription');
                                    }
                                  },
                                ),
                                Expanded(child: child!),
                              ],
                            ),
                    ),
                  ),

            debugShowCheckedModeBanner: false,
          ),
        ),
      ),
    );
  }
}
