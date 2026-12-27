import 'package:flutter/material.dart';

import '../services.dart';
import 'components.dart';
import '../words/words.dart';

String traktSyncStatus(AppServices services) {
  if (services.movies.syncing) return tr('Syncing with Trakt…');
  if (services.movies.lastError != null || services.trakt.lastError != null) {
    return tr('Trakt needs attention · progress stays on this device');
  }
  if (services.movies.hasPendingResume) {
    return tr('Some progress is only on this device');
  }
  if (services.movies.lastProgressSentAt != null) {
    return tr('Last playback update sent to Trakt');
  }
  return tr('Connected · no playback updates sent this session');
}

String accountSyncSummary(AppServices services) {
  final auth = services.auth;
  final account = services.accountSyncText?.call();
  if (!auth.hasAccounts && !services.trakt.signedIn) {
    return account ?? tr('Progress saved on this device');
  }
  if (auth.accounts.values.any((a) => a.expired)) {
    return tr('Sign in again to sync progress');
  }
  if (auth.accounts.keys.any(services.tracking.updateFailed) ||
      (services.trakt.signedIn &&
          (services.movies.lastError != null ||
              services.trakt.lastError != null))) {
    return tr('Sync needs attention · open Accounts');
  }
  if (services.tracking.sendingProgress ||
      services.movies.syncing ||
      services.listSync.running) {
    return tr('Syncing… · progress stays on this device');
  }
  if (auth.accounts.keys.any(services.tracking.hasPendingCompletion)) {
    return tr('Progress saved on this device · waiting to sync');
  }
  if (services.trakt.signedIn && services.movies.hasPendingResume) {
    return tr('Some progress is only on this device · open Accounts');
  }
  final sent = [
    for (final service in auth.accounts.keys)
      if (services.tracking.lastSentTo(service) != null) service,
    if (services.trakt.signedIn && services.movies.lastProgressSentAt != null)
      'Trakt',
  ];
  if (sent.isNotEmpty) {
    return tr('Last update sent to {services}', {'services': sent.join(' & ')});
  }
  // The Otakase account carries progress between devices, so its state is
  // the one to show; Accounts says the same.
  if (account != null) return account;
  return tr('Progress saved on this device');
}

/// A live, non-interactive subtitle inside the existing Accounts card.
class AccountSyncStatus extends StatelessWidget {
  const AccountSyncStatus({super.key, required this.services});
  final AppServices services;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      services.auth,
      services.tracking,
      services.listSync,
      services.trakt,
      services.movies,
      services.store,
      services.accountSyncChanged,
    ]),
    builder: (context, _) => Text(
      accountSyncSummary(services),
      style: uiStyle(context, size: 15, color: muted),
    ),
  );
}
