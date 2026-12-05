// Models for the multi-tenant platform API (accounts, workspaces, roles).
import 'package:flutter/material.dart' show DateUtils;

enum AccountType { personalTrainer, gymOwner, gymStaff, client }

const _accountTypeWire = {
  AccountType.personalTrainer: 'personal_trainer',
  AccountType.gymOwner: 'gym_owner',
  AccountType.gymStaff: 'gym_staff',
  AccountType.client: 'client',
};

String accountTypeToWire(AccountType type) => _accountTypeWire[type]!;

AccountType? accountTypeFromWire(Object? value) {
  for (final entry in _accountTypeWire.entries) {
    if (entry.value == value) return entry.key;
  }
  return null;
}

/// Which screen a signed-in user lands on.
enum HomeKind {
  onboarding,
  createWorkspace,
  awaitingInvite,
  gymAdmin,
  soloTrainer,
  gymTrainer,
  client,
}

const _homeWire = {
  'onboarding': HomeKind.onboarding,
  'create_workspace': HomeKind.createWorkspace,
  'awaiting_invite': HomeKind.awaitingInvite,
  'gym_admin': HomeKind.gymAdmin,
  'solo_trainer': HomeKind.soloTrainer,
  'gym_trainer': HomeKind.gymTrainer,
  'client': HomeKind.client,
};

String _str(Object? value) => value?.toString() ?? '';

DateTime _date(Object? value) =>
    DateTime.tryParse(_str(value))?.toLocal() ?? DateTime.now();

class PlatformUser {
  final String id;
  final String email;
  final String displayName;
  final AccountType? accountType;

  /// FitCoach staff who manage plans and subscriptions. The server decides;
  /// this only shows the menu entry.
  final bool isPlatformAdmin;

  const PlatformUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.accountType,
    this.isPlatformAdmin = false,
  });

  factory PlatformUser.fromJson(Map<String, dynamic> json) => PlatformUser(
        id: _str(json['id']),
        email: _str(json['email']),
        displayName: _str(json['display_name']),
        accountType: accountTypeFromWire(json['account_type']),
        isPlatformAdmin: json['is_platform_admin'] == true,
      );
}

class Membership {
  final String memberId;
  final String workspaceId;
  final String workspaceName;
  final String workspaceType; // solo | gym
  final String role; // owner | manager | trainer | client
  final String? trainerCode;

  const Membership({
    required this.memberId,
    required this.workspaceId,
    required this.workspaceName,
    required this.workspaceType,
    required this.role,
    this.trainerCode,
  });

  bool get isGym => workspaceType == 'gym';

  factory Membership.fromJson(Map<String, dynamic> json) => Membership(
        memberId: _str(json['member_id']),
        workspaceId: _str(json['workspace_id']),
        workspaceName: _str(json['workspace_name']),
        workspaceType: _str(json['workspace_type']),
        role: _str(json['role']),
        trainerCode: json['trainer_code']?.toString(),
      );
}

class MeData {
  final PlatformUser user;
  final List<Membership> memberships;
  final int pendingInvitations;
  final HomeKind home;
  final String? homeWorkspaceId;

  const MeData({
    required this.user,
    required this.memberships,
    required this.pendingInvitations,
    required this.home,
    required this.homeWorkspaceId,
  });

  factory MeData.fromJson(Map<String, dynamic> json) {
    final home = Map<String, dynamic>.from(json['home'] as Map? ?? const {});
    return MeData(
      user: PlatformUser.fromJson(
          Map<String, dynamic>.from(json['user'] as Map? ?? const {})),
      memberships: [
        for (final item in json['memberships'] as List? ?? const [])
          Membership.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
      pendingInvitations: (json['pending_invitations'] as num?)?.toInt() ?? 0,
      home: _homeWire[home['kind']] ?? HomeKind.onboarding,
      homeWorkspaceId: home['workspace_id']?.toString(),
    );
  }

  List<Membership> rolesIn(String workspaceId) =>
      memberships.where((m) => m.workspaceId == workspaceId).toList();

  /// Workspaces the user can switch between, one entry per workspace.
  List<Membership> get workspaces {
    final seen = <String>{};
    final result = <Membership>[];
    for (final m in memberships) {
      if (seen.add(m.workspaceId)) result.add(m);
    }
    return result;
  }

  /// Home for a chosen workspace, using the same priority as the server.
  HomeKind homeFor(String? workspaceId) {
    if (workspaceId == null) return home;
    final roles = rolesIn(workspaceId);
    if (roles.isEmpty) return home;
    final names = roles.map((m) => m.role).toSet();
    final isGym = roles.first.isGym;
    if (isGym && (names.contains('owner') || names.contains('manager'))) {
      return HomeKind.gymAdmin;
    }
    if (!isGym && (names.contains('owner') || names.contains('trainer'))) {
      return HomeKind.soloTrainer;
    }
    if (isGym && names.contains('trainer')) return HomeKind.gymTrainer;
    return HomeKind.client;
  }
}

class WorkspaceMemberInfo {
  final String memberId;
  final String userId;
  final String displayName;
  final String email;
  final String role;
  final String? trainerCode;
  final DateTime joinedAt;

  const WorkspaceMemberInfo({
    required this.memberId,
    required this.userId,
    required this.displayName,
    required this.email,
    required this.role,
    required this.trainerCode,
    required this.joinedAt,
  });

  factory WorkspaceMemberInfo.fromJson(Map<String, dynamic> json) =>
      WorkspaceMemberInfo(
        memberId: _str(json['member_id']),
        userId: _str(json['user_id']),
        displayName: _str(json['display_name']),
        email: _str(json['email']),
        role: _str(json['role']),
        trainerCode: json['trainer_code']?.toString(),
        joinedAt: _date(json['joined_at']),
      );
}

class InvitationInfo {
  final String id;
  final String workspaceId;
  final String workspaceName;
  final String workspaceType;
  final String email;
  final String role;
  final String? trainerName;
  final String invitedByName;
  final DateTime expiresAt;

  const InvitationInfo({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.workspaceType,
    required this.email,
    required this.role,
    required this.trainerName,
    required this.invitedByName,
    required this.expiresAt,
  });

  factory InvitationInfo.fromJson(Map<String, dynamic> json) => InvitationInfo(
        id: _str(json['id']),
        workspaceId: _str(json['workspace_id']),
        workspaceName: _str(json['workspace_name']),
        workspaceType: _str(json['workspace_type']),
        email: _str(json['email']),
        role: _str(json['role']),
        trainerName: json['trainer_name']?.toString(),
        invitedByName: _str(json['invited_by_name']),
        expiresAt: _date(json['expires_at']),
      );
}

/// Formats an 8-character trainer code as XXXX-XXXX for display.
String formatTrainerCode(String code) =>
    code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

String roleLabel(String role) => switch (role) {
      'owner' => 'Owner',
      'manager' => 'Manager',
      'trainer' => 'Trainer',
      'client' => 'Client',
      _ => role,
    };

class ConnectionRequestInfo {
  final String id;
  final String workspaceId;
  final String workspaceName;
  final String trainerMemberId;
  final String trainerName;
  final String clientName;
  final String clientEmail;
  final String message;
  final String status; // pending | approved | declined | cancelled
  final DateTime createdAt;

  const ConnectionRequestInfo({
    required this.id,
    required this.workspaceId,
    required this.workspaceName,
    required this.trainerMemberId,
    required this.trainerName,
    required this.clientName,
    required this.clientEmail,
    required this.message,
    required this.status,
    required this.createdAt,
  });

  factory ConnectionRequestInfo.fromJson(Map<String, dynamic> json) => ConnectionRequestInfo(
        id: _str(json['id']),
        workspaceId: _str(json['workspace_id']),
        workspaceName: _str(json['workspace_name']),
        trainerMemberId: _str(json['trainer_member_id']),
        trainerName: _str(json['trainer_name']),
        clientName: _str(json['client_name']),
        clientEmail: _str(json['client_email']),
        message: _str(json['message']),
        status: _str(json['status']),
        createdAt: _date(json['created_at']),
      );
}

class ClientInfo {
  final String memberId;
  final String displayName;
  final String email;
  final String? trainerMemberId;
  final String? trainerName;
  final DateTime joinedAt;

  const ClientInfo({
    required this.memberId,
    required this.displayName,
    required this.email,
    required this.trainerMemberId,
    required this.trainerName,
    required this.joinedAt,
  });

  factory ClientInfo.fromJson(Map<String, dynamic> json) => ClientInfo(
        memberId: _str(json['member_id']),
        displayName: _str(json['display_name']),
        email: _str(json['email']),
        trainerMemberId: json['trainer_member_id']?.toString(),
        trainerName: json['trainer_name']?.toString(),
        joinedAt: _date(json['joined_at']),
      );
}

class CoachingInfo {
  final String workspaceId;
  final String workspaceName;
  final String workspaceType;
  final String? trainerName;
  final String? trainerEmail;
  final DateTime since;

  const CoachingInfo({
    required this.workspaceId,
    required this.workspaceName,
    required this.workspaceType,
    required this.trainerName,
    required this.trainerEmail,
    required this.since,
  });

  factory CoachingInfo.fromJson(Map<String, dynamic> json) => CoachingInfo(
        workspaceId: _str(json['workspace_id']),
        workspaceName: _str(json['workspace_name']),
        workspaceType: _str(json['workspace_type']),
        trainerName: json['trainer_name']?.toString(),
        trainerEmail: json['trainer_email']?.toString(),
        since: _date(json['since']),
      );
}

String requestStatusLabel(String status) => switch (status) {
      'pending' => 'Waiting for approval',
      'approved' => 'Approved',
      'declined' => 'Declined',
      'cancelled' => 'Cancelled',
      _ => status,
    };

class TrainerLoad {
  final String memberId;
  final String name;
  final int clients;
  final int pendingRequests;

  const TrainerLoad(this.memberId, this.name, this.clients, this.pendingRequests);
}

class ActivityItem {
  final String text;
  final DateTime at;

  const ActivityItem(this.text, this.at);
}

class RecentClient {
  final String name;
  final DateTime since;

  const RecentClient(this.name, this.since);
}

/// Role-specific workspace overview. [isBusiness] is the gym owner/manager
/// view; otherwise it is a trainer's own book of clients.
class DashboardInfo {
  final bool isBusiness;
  final String workspaceName;
  final String workspaceType;
  final int clients;
  final int pendingRequests;
  final int pendingInvitations;
  final int newClients30d;
  final int trainers;
  final int managers;
  final int unassignedClients;
  final List<TrainerLoad> trainerLoad;
  final List<ActivityItem> activity;
  final String? trainerCode;
  final List<RecentClient> recentClients;
  final int upcomingSessions7d;
  final int pendingBookings;
  final int conflicts;
  final int sessionsCompleted30d;
  final int draftSessions;
  final int sessionsToRecord;

  const DashboardInfo({
    required this.isBusiness,
    required this.workspaceName,
    required this.workspaceType,
    required this.clients,
    required this.pendingRequests,
    required this.pendingInvitations,
    required this.newClients30d,
    this.trainers = 0,
    this.managers = 0,
    this.unassignedClients = 0,
    this.trainerLoad = const [],
    this.activity = const [],
    this.trainerCode,
    this.recentClients = const [],
    this.upcomingSessions7d = 0,
    this.pendingBookings = 0,
    this.conflicts = 0,
    this.sessionsCompleted30d = 0,
    this.draftSessions = 0,
    this.sessionsToRecord = 0,
  });

  factory DashboardInfo.fromJson(Map<String, dynamic> json) {
    int n(String key) => (json[key] as num?)?.toInt() ?? 0;
    List<Map<String, dynamic>> rows(String key) => [
          for (final item in json[key] as List? ?? const [])
            Map<String, dynamic>.from(item as Map),
        ];
    return DashboardInfo(
      isBusiness: json['view'] == 'business',
      workspaceName: _str(json['workspace_name']),
      workspaceType: _str(json['workspace_type']),
      clients: n('clients'),
      pendingRequests: n('pending_requests'),
      pendingInvitations: n('pending_invitations'),
      newClients30d: n('new_clients_30d'),
      trainers: n('trainers'),
      managers: n('managers'),
      unassignedClients: n('unassigned_clients'),
      trainerLoad: [
        for (final r in rows('trainer_load'))
          TrainerLoad(_str(r['member_id']), _str(r['name']),
              (r['clients'] as num?)?.toInt() ?? 0, (r['pending_requests'] as num?)?.toInt() ?? 0),
      ],
      activity: [for (final r in rows('activity')) ActivityItem(_str(r['text']), _date(r['at']))],
      trainerCode: json['trainer_code']?.toString(),
      recentClients: [
        for (final r in rows('recent_clients')) RecentClient(_str(r['name']), _date(r['since'])),
      ],
      upcomingSessions7d: n('upcoming_sessions_7d'),
      pendingBookings: n('pending_bookings'),
      conflicts: n('conflicts'),
      sessionsCompleted30d: n('sessions_completed_30d'),
      draftSessions: n('draft_sessions'),
      sessionsToRecord: n('sessions_to_record'),
    );
  }
}

/// "today", "yesterday", "3 days ago", or a short date.
String relativeDay(DateTime when, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final days = today.difference(DateUtils.dateOnly(when)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days days ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${when.day} ${months[when.month - 1]}';
}
