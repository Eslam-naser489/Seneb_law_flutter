import 'dart:async';
import 'package:flutter/material.dart';
import '../subscription/subscription_service.dart';
import 'account_auth.dart';
import '../sync/office_sync.dart';

class AccountSession extends StatefulWidget {
  const AccountSession({
    super.key,
    required this.auth,
    this.sync,
    required this.onRevoked,
    required this.child,
  });
  final AccountAuth auth;
  final OfficeSync? sync;
  final VoidCallback onRevoked;
  final Widget child;
  static AccountSession? of(BuildContext context) =>
      context.findAncestorWidgetOfExactType<AccountSession>();
  @override
  State<AccountSession> createState() => _AccountSessionState();
}

class _AccountSessionState extends State<AccountSession>
    with WidgetsBindingObserver {
  late final Timer timer;
  bool checking = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(minutes: 1), (_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused) {
      unawaited(widget.sync?.sync());
    }
  }

  Future<void> _check() async {
    if (checking || !mounted) return;
    checking = true;
    try {
      await widget.auth.check();
    } on AuthRejected catch (e) {
      if (mounted && AccountAuth.isRevoked(e)) widget.onRevoked();
    } catch (_) {
      // A temporary network failure is retried on resume or the next tick.
    } finally {
      checking = false;
    }
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
