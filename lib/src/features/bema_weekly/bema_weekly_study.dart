import '../reflections/domain/post.dart';

/// The episode the weekly BEMA group is discussing.
///
/// Next week: add a `bemaEpisodeNNN` value below, point
/// [currentBemaWeeklyStudy] at it, and add that episode to
/// [kBemaWeeklyStudies] so historical lookups keep working. The feed, the
/// This Week card, and the discussion post all read the current value. The
/// gathering line is [BemaWeeklyStudy.gatheringLabel] on the same value.
/// Lookups also treat [currentBemaWeeklyStudy] as registered even if that
/// last list step is missed.
///
/// Links are the ones published on the episode page. Episode 183 does not
/// publish a separate show-notes URL or a presentation PDF (episode 182 does).
/// Show notes for 183 are the episode page itself. Its Apple Podcasts control
/// opens the show, not an episode id. The RSS item has no episode Apple URL.
class const BemaWeeklyStudy({
  required final int episodeNumber,
  required final String title,
  required final String subtitle,
  required final String publishedLabel,
  required final String durationLabel,
  required final String gatheringLabel,
  required final String listenUrl,
  required final String showNotesUrl,
  required final String transcriptUrl,
  required final String discussionVideoUrl,
  final String? presentationUrl,
  final String? applePodcastsUrl,
  required final int followsEpisodeNumber,
  required final String followsTitle,
  required final String followsUrl,
  required final String callRoom,
  required final String spaceKey,
  required final List<String> standardQuestions,
  required final List<String> episodeQuestions,
}) {
  /// Stable discussion-post id. A new episode number is a new post.
  String get discussionPostId => 'bema-week-$episodeNumber';

  List<String> get questions => [...standardQuestions, ...episodeQuestions];
}

/// Change this line for next week's episode, and add that episode to
/// [kBemaWeeklyStudies].
const BemaWeeklyStudy currentBemaWeeklyStudy = bemaEpisode184;

/// Every episode the weekly post can still link, including past weeks.
const List<BemaWeeklyStudy> kBemaWeeklyStudies = [bemaEpisode184, bemaEpisode183];

/// Registry plus the current episode if a weekly update forgot the list.
List<BemaWeeklyStudy> bemaWeeklyStudyRegistry() {
  final studies = [...kBemaWeeklyStudies];
  if (studies.every((study) => study.episodeNumber != currentBemaWeeklyStudy.episodeNumber)) {
    studies.insert(0, currentBemaWeeklyStudy);
  }
  return studies;
}

/// Upcoming Sunday gathering in America/Chicago, for example
/// `Sunday, Nov 29, 7:30 PM CT`.
///
/// [BemaWeeklyStudy.gatheringLabel] stays the recurring "Sundays, 7:30 PM CT"
/// line. This names the next calendar date, and moves to the following Sunday
/// after 7:30 PM Central.
/// Sunday 7:30 PM Chicago wall time as [DateTime.utc] calendar fields (not a UTC instant).
DateTime bemaNextGatheringChicagoWallClock(DateTime now) => _nextSundayEveningChicago(now.toUtc());

String bemaNextGatheringLabel(DateTime now) {
  final meeting = bemaNextGatheringChicagoWallClock(now);
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return 'Sunday, ${months[meeting.month - 1]} ${meeting.day}, 7:30 PM CT';
}

/// Next gathering start as a real UTC instant (Sunday 7:30 PM America/Chicago).
DateTime bemaNextGatheringStartUtc(DateTime now) {
  final meeting = _nextSundayEveningChicago(now.toUtc());
  return _chicagoWallFieldsToUtc(meeting);
}

/// Converts Chicago wall-clock fields (stored in a [DateTime.utc] shell) to UTC.
DateTime _chicagoWallFieldsToUtc(DateTime wallFields) {
  var utc = DateTime.utc(
    wallFields.year,
    wallFields.month,
    wallFields.day,
    wallFields.hour,
    wallFields.minute,
    wallFields.second,
  );
  for (var i = 0; i < 5; i++) {
    final wall = _chicagoWallClock(utc);
    final delta = Duration(
      microseconds: DateTime.utc(
        wallFields.year,
        wallFields.month,
        wallFields.day,
        wallFields.hour,
        wallFields.minute,
        wallFields.second,
      ).difference(wall).inMicroseconds,
    );
    if (delta.inSeconds == 0) break;
    utc = utc.add(delta);
  }
  return utc;
}

/// Wall-clock Sunday 7:30 PM in Chicago, stored as UTC calendar fields.
DateTime _nextSundayEveningChicago(DateTime utc) {
  final wall = _chicagoWallClock(utc);
  final daysSinceSunday = wall.weekday % 7;
  final thisSunday = DateTime.utc(
    wall.year,
    wall.month,
    wall.day,
  ).subtract(Duration(days: daysSinceSunday));
  var meeting = DateTime.utc(thisSunday.year, thisSunday.month, thisSunday.day, 19, 30);
  if (wall.isAfter(meeting)) {
    meeting = meeting.add(const Duration(days: 7));
  }
  return meeting;
}

DateTime _chicagoWallClock(DateTime utc) {
  final shifted = utc.add(_chicagoOffset(utc));
  return DateTime.utc(
    shifted.year,
    shifted.month,
    shifted.day,
    shifted.hour,
    shifted.minute,
    shifted.second,
    shifted.millisecond,
    shifted.microsecond,
  );
}

/// America/Chicago offset. Daylight time runs from 08:00 UTC on the second
/// Sunday in March until 07:00 UTC on the first Sunday in November.
Duration _chicagoOffset(DateTime utc) {
  final start = _nthWeekday(utc.year, 3, DateTime.sunday, 2).add(const Duration(hours: 8));
  final end = _nthWeekday(utc.year, 11, DateTime.sunday, 1).add(const Duration(hours: 7));
  final isDaylight = !utc.isBefore(start) && utc.isBefore(end);
  return Duration(hours: isDaylight ? -5 : -6);
}

DateTime _nthWeekday(int year, int month, int weekday, int n) {
  final first = DateTime.utc(year, month, 1);
  final delta = (weekday - first.weekday) % 7;
  return DateTime.utc(year, month, 1 + delta + 7 * (n - 1));
}

/// Study record for a seeded discussion post, matched by episode number.
BemaWeeklyStudy? weeklyStudyForPostId(String id) {
  if (!isWeeklyDiscussionPostId(id)) return null;
  final raw = id.substring('bema-week-'.length);
  final number = int.tryParse(raw);
  if (number == null) return null;
  for (final study in bemaWeeklyStudyRegistry()) {
    if (study.episodeNumber == number) return study;
  }
  return null;
}

/// Study for a feed row, including a Firestore copy whose document id is not
/// `bema-week-<n>`.
///
/// The live dev row was written by the earlier preview. Its id can be the
/// stable id or a generated one, and its stored text can still be the URL
/// dump. The home feed paints the structured post for either shape.
BemaWeeklyStudy? weeklyStudyForPost(Post post) {
  final byId = weeklyStudyForPostId(post.id);
  if (byId != null) return byId;
  for (final study in bemaWeeklyStudyRegistry()) {
    if (_cloudRowMatchesStudy(post, study)) return study;
  }
  return null;
}

/// Author id on auto-seeded weekly study rows. Legacy cloud copies may omit it.
const String kBemaWeeklyStudyAuthorId = 'bema-weekly-study-system';

bool _isAutomaticWeeklyStudyPost(Post post) {
  if (isWeeklyDiscussionPostId(post.id)) return true;
  final authorId = post.authorId?.trim();
  if (authorId != null && authorId.isNotEmpty && authorId == kBemaWeeklyStudyAuthorId) {
    return true;
  }
  if (post.authorName.trim().toLowerCase() != 'weekly study') return false;
  return _legacyCloudWeeklyStudyContent(post.content);
}

/// Body shapes from the old auto-post and Firestore seed, not member prose.
bool _legacyCloudWeeklyStudyContent(String content) {
  if (content.startsWith('This week is BEMA ')) return true;
  if (_legacyEpisodeHeaderLeadsContent(content)) return true;
  if (content.contains('Gathering:') &&
      (content.contains('Listen:') ||
          content.contains('Show notes:') ||
          content.contains('Transcript:'))) {
    return true;
  }
  return false;
}

/// True when the text opens with a seeded episode line, not a mid-sentence mention.
bool _legacyEpisodeHeaderLeadsContent(String content) {
  final trimmed = content.trimLeft();
  return RegExp(r'^BEMA\s*\d+\s*(?:—|-|,)\s*\S').hasMatch(trimmed);
}

bool _cloudRowMatchesStudy(Post post, BemaWeeklyStudy study) {
  if (post.spaceKey.trim().toLowerCase() != study.spaceKey) return false;
  // Member reflections can mention an earlier episode. Only automatic weekly
  // study rows, including those with generated document ids, use this
  // content fallback.
  if (!_isAutomaticWeeklyStudyPost(post)) return false;
  final content = post.content;
  if (content.contains('BEMA ${study.episodeNumber}') && content.contains(study.title)) {
    return true;
  }
  final namedEpisode = RegExp(r'BEMA (\d+)').firstMatch(content);
  if (namedEpisode != null && namedEpisode.group(1) != '${study.episodeNumber}') {
    return false;
  }
  return study.episodeNumber == currentBemaWeeklyStudy.episodeNumber &&
      _legacyCloudWeeklyStudyContent(content);
}

/// True when [post] is an earlier week's auto-post. Only the current episode
/// stays in the feed, so last week does not keep saying "This week".
bool isStaleWeeklyDiscussionPost(Post post) =>
    isWeeklyDiscussionPostId(post.id) && post.id != currentBemaWeeklyStudy.discussionPostId;

/// Client-side BEMA feed rule. Shared Belong feeds do not use this.
///
/// The first day of the BEMA demo. Older rows in the shared dev rooms are
/// Belong or test posts, so the BEMA feed and search skip them (#1020).
final DateTime bemaFeedStartsAt = DateTime.utc(2026, 11, 21);

/// Hides other spaces, earlier weekly posts, demo seeds, and rows whose text
/// still names Belong. A new post in Weekly Study, Prayer, or Videos stays.
bool bemaKeepsFeedPost(Post post) {
  const allowed = ['study', 'prayer', 'resources_videos'];
  if (!allowed.contains(post.spaceKey.trim().toLowerCase())) return false;
  if (post.timestamp.isBefore(bemaFeedStartsAt)) return false;
  if (isStaleWeeklyDiscussionPost(post)) return false;
  final matched = weeklyStudyForPost(post);
  if (matched != null && matched.episodeNumber != currentBemaWeeklyStudy.episodeNumber) {
    return false;
  }
  if (post.isDemo) return false;
  final blob = '${post.authorName}\n${post.content}\n${post.toneTag}'.toLowerCase();
  // Do not block generic words such as "belong", "refuge", or "autistic" —
  // a real prayer or identity post can say them (#1035, #1075 CodeRabbit).
  const blocked = ['belong on the spectrum', 'calm tech'];
  for (final word in blocked) {
    if (blob.contains(word)) return false;
  }
  return true;
}

/// Room count for the BEMA feed.
///
/// Applies [bemaKeepsFeedPost], the same rule as the visible list, so rows
/// from before the demo or from other brands are not counted. Null when
/// nothing in [posts] would appear in the room.
String? bemaVisibleRoomCountLine(Iterable<Post> posts) {
  final visible = posts.where(bemaKeepsFeedPost).toList(growable: false);
  if (visible.isEmpty) return null;
  var affirmations = 0;
  for (final post in visible) {
    for (final count in post.reactions.values) {
      affirmations += count;
    }
  }
  final noun = visible.length == 1 ? 'reflection' : 'reflections';
  return 'Gathered in peace • ${visible.length} $noun shared with $affirmations care affirmations.';
}

/// BEMA 184, verified 28 Nov 2026 from https://www.bemadiscipleship.com/184.
///
/// Show notes are the episode page. The page has no presentation PDF. The
/// Apple Podcasts control opens the show, not an episode id. Subtitle is the
/// page description "The Olympic Format".
const BemaWeeklyStudy bemaEpisode184 = BemaWeeklyStudy(
  episodeNumber: 184,
  title: 'Revelation — Let the Games Begin',
  subtitle: 'The Olympic Format',
  publishedLabel: '3 September 2020',
  durationLabel: '28 min',
  gatheringLabel: 'Sundays, 7:30 PM CT',
  listenUrl: 'https://www.bemadiscipleship.com/184',
  showNotesUrl: 'https://www.bemadiscipleship.com/184',
  transcriptUrl: 'https://docs.google.com/document/d/e/2PACX-1vSryhq5gxCQ9SpkgWMODu3h00arXASl18huJTnq7UQfkC6dHjr8DqWtZ4xQN_rvoUFxcYblzYTBA_XA/pub',
  discussionVideoUrl: 'https://www.youtube.com/watch?v=aVsWx6MfMjc',
  applePodcastsUrl: 'https://podcasts.apple.com/us/podcast/the-bema-podcast/id1148115183',
  followsEpisodeNumber: 183,
  followsTitle: 'Revelation — Seals from Scripture',
  followsUrl: 'https://www.bemadiscipleship.com/183',
  callRoom: 'bema-weekly',
  spaceKey: 'study',
  standardQuestions: [
    'What are the problems I see in this story? What sticks out to me?',
    'Is there anything that radically changes by viewing this with eastern eyes?',
    'What new truth did I learn in this podcast?',
  ],
  episodeQuestions: [
    'The episode uses the ancient Olympic Games as the cultural picture setting up John\'s Apocalypse. What stood out in that picture?',
    'The conversation wrestles with John\'s intent for the letter of Revelation. What do you think he wanted the readers to do with it?',
  ],
);

/// BEMA 183, verified 22 Nov 2026 from https://www.bemadiscipleship.com/183.
///
/// Standard questions are from the group-start guide:
/// https://bemadiscipleship.s3.us-east-2.amazonaws.com/How+to+Start+a+BEMA+Discussion+Group.pdf
const BemaWeeklyStudy bemaEpisode183 = BemaWeeklyStudy(
  episodeNumber: 183,
  title: 'Revelation — Seals from Scripture',
  subtitle: 'The Return of the Horses',
  publishedLabel: '27 August 2020',
  durationLabel: '21 min',
  gatheringLabel: 'Sundays, 7:30 PM CT',
  listenUrl: 'https://www.bemadiscipleship.com/183',
  showNotesUrl: 'https://www.bemadiscipleship.com/183',
  transcriptUrl: 'https://docs.google.com/document/d/e/2PACX-1vSGLBFW5q1hmjuBRFR2D4SkPi5tTyHoHMaHJR9AoTyFgm_FRIIxrtvfLuXTgNFnhH2c_l92fVSYXR4o/pub',
  discussionVideoUrl: 'https://www.youtube.com/watch?v=q4RSOhwDV4M',
  applePodcastsUrl: 'https://podcasts.apple.com/us/podcast/the-bema-podcast/id1148115183',
  followsEpisodeNumber: 182,
  followsTitle: 'Revelation — The Throne Room',
  followsUrl: 'https://www.bemadiscipleship.com/182',
  callRoom: 'bema-weekly',
  spaceKey: 'study',
  standardQuestions: [
    'What are the problems I see in this story? What sticks out to me?',
    'Is there anything that radically changes by viewing this with eastern eyes?',
    'What new truth did I learn in this podcast?',
  ],
  episodeQuestions: [
    'The episode looks at the context behind the seals of the scroll, and the apocalyptic chaos that follows when they are opened. What stood out as the horses returned?',
    'This conversation follows the throne room in episode 182. How does opening the seals continue what John is shown there?',
  ],
);

/// True for the seeded weekly discussion rows, including earlier episodes.
bool isWeeklyDiscussionPostId(String id) => id.startsWith('bema-week-');

/// Plain-text body of the auto-posted Weekly Study reflection.
///
/// Links stay on the labeled buttons beside the post. This string is the
/// intro and the numbered questions, with no raw URLs.
String weeklyDiscussionBody(BemaWeeklyStudy study) {
  final buffer = StringBuffer()
    ..writeln('This week is BEMA ${study.episodeNumber}, ${study.title}.')
    ..writeln('${study.subtitle}. We gather ${study.gatheringLabel}.')
    ..writeln()
    ..writeln('It follows episode ${study.followsEpisodeNumber}, ${study.followsTitle}.')
    ..writeln()
    ..writeln('Discussion questions');
  for (var i = 0; i < study.questions.length; i++) {
    buffer.writeln('${i + 1}. ${study.questions[i]}');
  }
  return buffer.toString().trimRight();
}

/// The current week's discussion post. Same id on every device, so replies
/// attach to one thread. [isDemo] stays false so a signed-in feed keeps it.
Post weeklyDiscussionPost(BemaWeeklyStudy study) => Post(
  id: study.discussionPostId,
  authorId: kBemaWeeklyStudyAuthorId,
  authorName: 'Weekly Study',
  spaceKey: study.spaceKey,
  toneTag: '[Question]',
  content: weeklyDiscussionBody(study),
  timestamp: DateTime.utc(2026, 11, 29, 15),
  reactions: const {},
  isDemo: false,
);
