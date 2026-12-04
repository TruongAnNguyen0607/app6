import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

const maxDisplayNameLength = 80;

/// Cloud records use stable IDs rather than display names for ownership.
class SharedGroup {
  const SharedGroup({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.memberIds,
    this.activeInviteCode,
    this.memberNames = const {},
  });
  final String id;
  final String name;
  final String ownerId;
  final List<String> memberIds;
  final String? activeInviteCode;
  final Map<String, String> memberNames;

  factory SharedGroup.fromMap(String id, Map<String, dynamic> data) =>
      SharedGroup(
        id: id,
        name: data['name'] as String,
        ownerId: data['ownerId'] as String,
        activeInviteCode: data['activeInviteCode'] as String?,
        memberIds: List<String>.unmodifiable(
          (data['memberIds'] as List).cast<String>(),
        ),
        memberNames: Map<String, String>.unmodifiable({
          if (data['memberNames'] case final Map names)
            for (final entry in names.entries)
              if (entry.key is String &&
                  entry.value is String &&
                  (entry.value as String).trim().isNotEmpty)
                entry.key as String: (entry.value as String).trim(),
        }),
      );
}

class GroupFeed {
  const GroupFeed(
    this.groups, {
    required this.fromCache,
    required this.pendingWrites,
  });
  final List<SharedGroup> groups;
  final bool fromCache;
  final bool pendingWrites;
}

abstract class GroupRepository {
  Stream<GroupFeed> watchGroups(String userId);
  Future<void> createGroup(String userId, String name);
}

class FirestoreGroupRepository implements GroupRepository {
  FirestoreGroupRepository(this.firestore, {this.currentDisplayName});
  final FirebaseFirestore firestore;
  final String? Function()? currentDisplayName;
  final _savingNames = <(String, String, String)>{};
  final _nameWriteDenied = <(String, String, String)>{};

  @override
  Stream<GroupFeed> watchGroups(String userId) => firestore
      .collection('groups')
      .where('memberIds', arrayContains: userId)
      .snapshots(includeMetadataChanges: true)
      .map((snapshot) {
        final groups =
            snapshot.docs
                .map((doc) => SharedGroup.fromMap(doc.id, doc.data()))
                .toList()
              ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              );
        final displayName = currentDisplayName?.call()?.trim();
        if (displayName != null &&
            displayName.isNotEmpty &&
            displayName.length <= maxDisplayNameLength) {
          for (final group in groups) {
            if (group.memberNames[userId] != displayName) {
              unawaited(_publishDisplayName(group.id, userId, displayName));
            }
          }
        }
        return GroupFeed(
          groups,
          fromCache: snapshot.metadata.isFromCache,
          pendingWrites: snapshot.metadata.hasPendingWrites,
        );
      });

  Future<void> _publishDisplayName(
    String groupId,
    String userId,
    String displayName,
  ) async {
    final key = (groupId, userId, displayName);
    if (_nameWriteDenied.contains(key) || !_savingNames.add(key)) return;
    try {
      await firestore.collection('groups').doc(groupId).update({
        FieldPath(['memberNames', userId]): displayName,
      });
    } on FirebaseException catch (error) {
      // A rule rejection can roll back the local snapshot and re-enter the
      // listener. Avoid continuously resubmitting the same rejected write.
      if (error.code == 'permission-denied') _nameWriteDenied.add(key);
      debugPrint('Unable to sync a group display name: ${error.code}');
    } finally {
      _savingNames.remove(key);
    }
  }

  @override
  Future<void> createGroup(String userId, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw ArgumentError('Group names must contain 1–80 characters.');
    }
    // New groups start with only their owner; invitations add other accounts.
    return firestore.collection('groups').doc().set({
      'name': trimmed,
      'ownerId': userId,
      'memberIds': [userId],
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
