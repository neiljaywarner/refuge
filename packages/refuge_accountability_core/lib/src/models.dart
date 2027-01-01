import 'dart:math';

import 'rhythm_tier.dart';
import 'uuid_v7.dart';

/// A personal accountability goal with a calm rhythm and explicit visibility.
class AccountabilityGoal {
  const AccountabilityGoal({
    required this.id,
    required this.title,
    this.rhythm = RhythmTier.gentle,
    this.visibility = GoalVisibility.solo,
    required this.createdAt,
    required this.updatedAt,
    this.archived = false,
  });

  factory AccountabilityGoal.create({
    required String title,
    RhythmTier rhythm = RhythmTier.gentle,
    GoalVisibility visibility = GoalVisibility.solo,
    DateTime? now,
    String? id,
    Random? random,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Goal title must not be blank.');
    }
    final utcNow = (now ?? DateTime.now().toUtc()).toUtc();
    final resolvedId = id ?? UuidV7.generate(now: utcNow, random: random);
    if (!UuidV7.isValid(resolvedId)) {
      throw ArgumentError.value(resolvedId, 'id', 'Goal id must be a valid UUIDv7.');
    }
    return AccountabilityGoal(
      id: resolvedId,
      title: trimmed,
      rhythm: rhythm,
      visibility: visibility,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
  }

  final String id;
  final String title;
  final RhythmTier rhythm;
  final GoalVisibility visibility;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool archived;

  AccountabilityGoal copyWith({
    String? title,
    RhythmTier? rhythm,
    GoalVisibility? visibility,
    DateTime? updatedAt,
    bool? archived,
  }) {
    final nextTitle = title == null ? this.title : title.trim();
    if (nextTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Goal title must not be blank.');
    }
    return AccountabilityGoal(
      id: id,
      title: nextTitle,
      rhythm: rhythm ?? this.rhythm,
      visibility: visibility ?? this.visibility,
      createdAt: createdAt,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
      archived: archived ?? this.archived,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccountabilityGoal &&
          id == other.id &&
          title == other.title &&
          rhythm == other.rhythm &&
          visibility == other.visibility &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          archived == other.archived;

  @override
  int get hashCode => Object.hash(id, title, rhythm, visibility, createdAt, updatedAt, archived);
}

/// A single shame-free check-in for a goal, with an optional local-only private note.
class CheckIn {
  const CheckIn({
    required this.id,
    required this.goalId,
    required this.status,
    required this.createdAt,
    this.privateNote,
  });

  factory CheckIn.create({
    required String goalId,
    required CheckInStatus status,
    String? privateNote,
    DateTime? now,
    String? id,
    Random? random,
  }) {
    if (goalId.trim().isEmpty) {
      throw ArgumentError.value(goalId, 'goalId', 'goalId must not be blank.');
    }
    final utcNow = (now ?? DateTime.now().toUtc()).toUtc();
    final resolvedId = id ?? UuidV7.generate(now: utcNow, random: random);
    if (!UuidV7.isValid(resolvedId)) {
      throw ArgumentError.value(resolvedId, 'id', 'CheckIn id must be a valid UUIDv7.');
    }
    final normalizedNote = privateNote?.trim();
    return CheckIn(
      id: resolvedId,
      goalId: goalId,
      status: status,
      createdAt: utcNow,
      privateNote: (normalizedNote == null || normalizedNote.isEmpty) ? null : normalizedNote,
    );
  }

  final String id;
  final String goalId;
  final CheckInStatus status;
  final DateTime createdAt;
  final String? privateNote;

  CheckIn copyWith({
    CheckInStatus? status,
    DateTime? createdAt,
    String? privateNote,
    bool clearPrivateNote = false,
  }) => CheckIn(
    id: id,
    goalId: goalId,
    status: status ?? this.status,
    createdAt: (createdAt ?? this.createdAt).toUtc(),
    privateNote: clearPrivateNote ? null : (privateNote ?? this.privateNote),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CheckIn &&
          id == other.id &&
          goalId == other.goalId &&
          status == other.status &&
          createdAt == other.createdAt &&
          privateNote == other.privateNote;

  @override
  int get hashCode => Object.hash(id, goalId, status, createdAt, privateNote);
}

/// A local-only raw calibration signal event recorded when the user taps More / Just Right / Less.
class CalibrationEvent {
  const CalibrationEvent({
    required this.id,
    required this.goalId,
    required this.signal,
    required this.previousTier,
    required this.resultingTier,
    required this.occurredAt,
  });

  factory CalibrationEvent.create({
    required String goalId,
    required CalibrationSignal signal,
    required RhythmTier previousTier,
    required RhythmTier resultingTier,
    DateTime? occurredAt,
    String? id,
    Random? random,
  }) {
    if (goalId.trim().isEmpty) {
      throw ArgumentError.value(goalId, 'goalId', 'goalId must not be blank.');
    }
    final utcAt = (occurredAt ?? DateTime.now().toUtc()).toUtc();
    final resolvedId = id ?? UuidV7.generate(now: utcAt, random: random);
    if (!UuidV7.isValid(resolvedId)) {
      throw ArgumentError.value(resolvedId, 'id', 'CalibrationEvent id must be a valid UUIDv7.');
    }
    return CalibrationEvent(
      id: resolvedId,
      goalId: goalId,
      signal: signal,
      previousTier: previousTier,
      resultingTier: resultingTier,
      occurredAt: utcAt,
    );
  }

  final String id;
  final String goalId;
  final CalibrationSignal signal;
  final RhythmTier previousTier;
  final RhythmTier resultingTier;
  final DateTime occurredAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CalibrationEvent &&
          id == other.id &&
          goalId == other.goalId &&
          signal == other.signal &&
          previousTier == other.previousTier &&
          resultingTier == other.resultingTier &&
          occurredAt == other.occurredAt;

  @override
  int get hashCode => Object.hash(id, goalId, signal, previousTier, resultingTier, occurredAt);
}

/// Result of evaluating whether pending rhythm adjustments have passed the quiet window.
class RhythmSettlement {
  const RhythmSettlement({
    required this.settledTier,
    required this.pendingTier,
    required this.isSettled,
    required this.remainingQuietWindow,
  });

  final RhythmTier settledTier;
  final RhythmTier pendingTier;
  final bool isSettled;
  final Duration remainingQuietWindow;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RhythmSettlement &&
          settledTier == other.settledTier &&
          pendingTier == other.pendingTier &&
          isSettled == other.isSettled &&
          remainingQuietWindow == other.remainingQuietWindow;

  @override
  int get hashCode => Object.hash(settledTier, pendingTier, isSettled, remainingQuietWindow);
}
