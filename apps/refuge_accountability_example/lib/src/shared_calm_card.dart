import 'dart:convert';

import 'package:refuge_accountability_core/refuge_accountability_core.dart';

/// Strictly allowlisted read-only snapshot shared with a friend via a static
/// URL fragment. Contains zero private notes, raw signals, or user identifiers.
class SharedCalmCard {
  const SharedCalmCard({
    required this.goalTitle,
    required this.statusLabel,
    required this.rhythmLabel,
  });

  factory SharedCalmCard.fromGoalState({
    required AccountabilityGoal goal,
    required CheckIn? latestCheckIn,
    required RhythmTier settledRhythm,
  }) => SharedCalmCard(
    goalTitle: goal.title.trim(),
    statusLabel: latestCheckIn?.status.partnerSafeLabel ?? 'Not yet checked in',
    rhythmLabel: settledRhythm.label,
  );

  final String goalTitle;
  final String statusLabel;
  final String rhythmLabel;

  String toReadableText({Uri? shareUri}) {
    final lines = [
      goalTitle,
      'Status: $statusLabel',
      'Rhythm: $rhythmLabel',
      if (shareUri != null) 'Calm card: $shareUri',
    ];
    return lines.join('\n');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedCalmCard &&
          goalTitle == other.goalTitle &&
          statusLabel == other.statusLabel &&
          rhythmLabel == other.rhythmLabel;

  @override
  int get hashCode => Object.hash(goalTitle, statusLabel, rhythmLabel);
}

sealed class SharedCalmCardParseResult {
  const SharedCalmCardParseResult();
}

final class SharedCalmCardOk extends SharedCalmCardParseResult {
  const SharedCalmCardOk(this.card);

  final SharedCalmCard card;
}

final class SharedCalmCardError extends SharedCalmCardParseResult {
  const SharedCalmCardError(this.message);

  final String message;
}

/// Versioned, zero-backend URL fragment codec for [SharedCalmCard].
abstract final class SharedCalmCardCodec {
  static const int currentVersion = 1;
  static const int maxInputLength = 1024;
  static const int maxTitleLength = 140;
  static const String routePrefix = '/card';

  static const Set<String> _allowedStatuses = {'Checked In', 'Need Grace', 'Not yet checked in'};

  static final Set<String> _allowedRhythms = {for (final tier in RhythmTier.values) tier.label};

  static String encodeFragment(SharedCalmCard card) {
    final trimmedTitle = card.goalTitle.trim();
    if (trimmedTitle.isEmpty || trimmedTitle.length > maxTitleLength) {
      throw ArgumentError('Goal title must be 1..$maxTitleLength characters.');
    }
    if (!_allowedStatuses.contains(card.statusLabel)) {
      throw ArgumentError('Status label is not in the partner-safe allowlist.');
    }
    if (!_allowedRhythms.contains(card.rhythmLabel)) {
      throw ArgumentError('Rhythm label is not in the partner-safe allowlist.');
    }

    // Strict allowlist map: only v, t, s, r are ever encoded.
    final payload = <String, Object>{
      'v': currentVersion,
      't': trimmedTitle,
      's': card.statusLabel,
      'r': card.rhythmLabel,
    };
    final bytes = utf8.encode(jsonEncode(payload));
    final encoded = base64Url.encode(bytes).replaceAll('=', '');
    return '$routePrefix?v=$currentVersion&d=$encoded';
  }

  static Uri buildShareUri({required Uri baseUri, required SharedCalmCard card}) =>
      baseUri.replace(fragment: encodeFragment(card));

  /// Detects whether [uri] carries a shared calm card fragment route.
  static bool hasCardFragment(Uri uri) {
    final frag = uri.fragment.trim();
    return frag.startsWith(routePrefix) || frag.startsWith('/#$routePrefix');
  }

  /// Decodes a shared calm card from a full URL, hash fragment, or pasted
  /// message containing the link.
  static SharedCalmCardParseResult decode(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return const SharedCalmCardError('Paste a shared calm card link to view it.');
    }
    if (trimmed.length > maxInputLength) {
      return const SharedCalmCardError(
        'This calm card link is too long to open safely. Ask your friend for a fresh link.',
      );
    }

    final fragment = _extractCardFragment(trimmed);
    if (fragment == null) {
      return const SharedCalmCardError(
        'This link does not look like a calm card snapshot. Ask your friend to send it again.',
      );
    }

    final parsedFragment = Uri.tryParse(fragment);
    if (parsedFragment == null || parsedFragment.path != routePrefix) {
      return const SharedCalmCardError(
        'This calm card link could not be read. Ask your friend to send a fresh link.',
      );
    }

    final queryVersion = int.tryParse(parsedFragment.queryParameters['v'] ?? '');
    if (queryVersion != currentVersion) {
      return const SharedCalmCardError(
        'This calm card uses an unsupported version. Ask your friend to share a new link.',
      );
    }

    final dataParam = parsedFragment.queryParameters['d'];
    if (dataParam == null || dataParam.isEmpty) {
      return const SharedCalmCardError(
        'This calm card link is missing snapshot data. Ask your friend to share it again.',
      );
    }

    try {
      final normalized = base64Url.normalize(dataParam);
      final jsonText = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonText);
      if (decoded is! Map<String, Object?>) {
        return const SharedCalmCardError('This calm card snapshot is malformed.');
      }

      // Reject unexpected extra keys so private data cannot ride along.
      const allowedKeys = {'v', 't', 's', 'r'};
      if (!decoded.keys.every(allowedKeys.contains)) {
        return const SharedCalmCardError('This calm card snapshot contains unsupported fields.');
      }

      final payloadVersion = decoded['v'];
      final title = decoded['t'];
      final status = decoded['s'];
      final rhythm = decoded['r'];

      if (payloadVersion != currentVersion ||
          title is! String ||
          status is! String ||
          rhythm is! String) {
        return const SharedCalmCardError('This calm card snapshot is incomplete.');
      }

      final cleanTitle = title.trim();
      if (cleanTitle.isEmpty || cleanTitle.length > maxTitleLength) {
        return const SharedCalmCardError('This calm card has an invalid goal title.');
      }
      if (!_allowedStatuses.contains(status) || !_allowedRhythms.contains(rhythm)) {
        return const SharedCalmCardError('This calm card contains unrecognized status values.');
      }

      return SharedCalmCardOk(
        SharedCalmCard(goalTitle: cleanTitle, statusLabel: status, rhythmLabel: rhythm),
      );
    } on FormatException {
      return const SharedCalmCardError(
        'This calm card link appears damaged. Ask your friend to send a fresh link.',
      );
    }
  }

  static String? _extractCardFragment(String input) {
    final hashIndex = input.indexOf('#/card?');
    if (hashIndex != -1) {
      final rest = input.substring(hashIndex + 1);
      return rest.split(RegExp(r'\s+')).first;
    }
    if (input.startsWith('/card?')) {
      return input.split(RegExp(r'\s+')).first;
    }
    return null;
  }
}
