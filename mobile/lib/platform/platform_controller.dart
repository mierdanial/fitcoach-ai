import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform_api.dart';
import 'platform_models.dart';

final platformApiProvider = Provider<PlatformApi>((ref) {
  final api = PlatformApi();
  ref.onDispose(api.dispose);
  return api;
});

/// The signed-in user's account, roles and home screen, from the server.
///
/// Auto-disposed when the signed-in area unmounts, so signing out and in as
/// someone else never shows the previous user's workspaces.
class PlatformController extends AsyncNotifier<MeData> {
  PlatformApi get _api => ref.read(platformApiProvider);

  @override
  Future<MeData> build() => _api.me();

  /// Reload without flashing a loading screen; errors keep the old data.
  Future<void> refresh() async {
    final me = await _api.me();
    state = AsyncData(me);
  }

  /// Full retry after a load error (shows the loading screen).
  void retry() => ref.invalidateSelf();

  Future<void> setAccountType(AccountType type, {String? displayName}) async {
    state = AsyncData(await _api.setAccountType(type, displayName: displayName));
  }

  Future<void> createWorkspace({required String type, required String name}) async {
    await _api.createWorkspace(type: type, name: name);
    await refresh();
  }

  Future<void> acceptInvitation(String invitationId) async {
    state = AsyncData(await _api.acceptInvitation(invitationId));
  }

  Future<void> declineInvitation(String invitationId) async {
    await _api.declineInvitation(invitationId);
    await refresh();
  }
}

final platformProvider = AsyncNotifierProvider.autoDispose<PlatformController, MeData>(
  PlatformController.new,
  // Show the error with a Try again button instead of retrying silently,
  // so the user can choose to continue offline with personal training.
  retry: (_, __) => null,
);

/// Workspace the user is currently looking at; null means their default home.
class SelectedWorkspace extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? workspaceId) => state = workspaceId;
}

final selectedWorkspaceProvider =
    NotifierProvider.autoDispose<SelectedWorkspace, String?>(SelectedWorkspace.new);
