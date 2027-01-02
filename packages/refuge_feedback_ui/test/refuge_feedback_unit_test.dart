import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_feedback_ui/refuge_feedback_ui.dart';

void main() {
  group('RefugeFeedbackContactValidator', () {
    test('allows empty input and plain names without @', () {
      expect(RefugeFeedbackContactValidator.errorText(''), isNull);
      expect(RefugeFeedbackContactValidator.errorText('   '), isNull);
      expect(RefugeFeedbackContactValidator.errorText('Fellow Member'), isNull);
      expect(RefugeFeedbackContactValidator.looksLikeEmail('Fellow Member'), isFalse);
    });

    test('accepts valid email addresses', () {
      expect(RefugeFeedbackContactValidator.errorText('tester@example.com'), isNull);
      expect(RefugeFeedbackContactValidator.looksLikeEmail('tester@example.com'), isTrue);
    });

    test('rejects malformed addresses containing @', () {
      expect(
        RefugeFeedbackContactValidator.errorText('not@email'),
        RefugeFeedbackContactValidator.emailError,
      );
      expect(
        RefugeFeedbackContactValidator.errorText('@example.com'),
        RefugeFeedbackContactValidator.emailError,
      );
      expect(RefugeFeedbackContactValidator.looksLikeEmail('not@email'), isFalse);
    });
  });

  group('Star rating and sentiment helpers', () {
    test('maps 1-5 stars to literal descriptions and sentiments', () {
      expect(refugeFeedbackStarDescription(5), '5 ★ · Love it! Works great');
      expect(refugeFeedbackStarDescription(4), '4 ★ · Good experience');
      expect(refugeFeedbackStarDescription(3), "3 ★ · It's okay, could be better");
      expect(refugeFeedbackStarDescription(2), '2 ★ · Frustrating / Needs work');
      expect(refugeFeedbackStarDescription(1), '1 ★ · Broken / Very confusing');

      expect(refugeFeedbackSentimentForStars(5), RefugeFeedbackSentiment.happy);
      expect(refugeFeedbackSentimentForStars(4), RefugeFeedbackSentiment.happy);
      expect(refugeFeedbackSentimentForStars(3), RefugeFeedbackSentiment.neutral);
      expect(refugeFeedbackSentimentForStars(2), RefugeFeedbackSentiment.sad);
      expect(refugeFeedbackSentimentForStars(1), RefugeFeedbackSentiment.sad);
    });
  });

  group('refugeFeedbackSavedForOrganizers', () {
    test('includes reply email notice and drawing notice when appropriate', () {
      expect(
        refugeFeedbackSavedForOrganizers(hasReplyEmail: false, keptDrawing: false),
        'Thanks! Your note was saved for organizers. We can only reply if you add a valid email.',
      );
      expect(
        refugeFeedbackSavedForOrganizers(hasReplyEmail: true, keptDrawing: false),
        'Thanks! Your note was saved for organizers.',
      );
      expect(
        refugeFeedbackSavedForOrganizers(hasReplyEmail: true, keptDrawing: true),
        'Thanks! Your note was saved for organizers. Your drawing is saved with the note.',
      );
      expect(
        refugeFeedbackSavedForOrganizers(hasReplyEmail: false, keptDrawing: true),
        'Thanks! Your note was saved for organizers. '
        'We can only reply if you add a valid email. Your drawing is saved with the note.',
      );
    });
  });

  group('RefugeFeedbackCopy', () {
    test('uses neutralPromptTitle override only for neutral sentiment', () {
      const copy = RefugeFeedbackCopy(neutralPromptTitle: 'Custom neutral prompt');
      expect(copy.promptTitleFor(RefugeFeedbackSentiment.neutral), 'Custom neutral prompt');
      expect(
        copy.promptTitleFor(RefugeFeedbackSentiment.happy),
        RefugeFeedbackSentiment.happy.promptTitle,
      );
      expect(
        copy.promptTitleFor(RefugeFeedbackSentiment.sad),
        RefugeFeedbackSentiment.sad.promptTitle,
      );
    });
  });

  group('RefugeFeedbackSystemInsets', () {
    test('uses viewPadding when padding is 0, and keyboard replaces nav bar', () {
      const navOnly = MediaQueryData(
        padding: EdgeInsets.only(bottom: 0),
        viewPadding: EdgeInsets.only(bottom: 48),
      );
      expect(RefugeFeedbackSystemInsets.bottom(navOnly), 48);

      const paddedOnce = MediaQueryData(
        padding: EdgeInsets.only(bottom: 48),
        viewPadding: EdgeInsets.only(bottom: 48),
      );
      expect(RefugeFeedbackSystemInsets.bottom(paddedOnce), 48);

      const keyboardOpen = MediaQueryData(
        padding: EdgeInsets.only(bottom: 0),
        viewPadding: EdgeInsets.only(bottom: 48),
        viewInsets: EdgeInsets.only(bottom: 300),
      );
      expect(RefugeFeedbackSystemInsets.bottom(keyboardOpen), 300);
    });
  });

  group('InMemoryRefugeFeedbackReceiptStore', () {
    test('saves newest first and deduplicates by id', () async {
      final store = InMemoryRefugeFeedbackReceiptStore();
      final first = RefugeFeedbackReceipt(
        id: 'r1',
        message: 'First note',
        sentimentLabel: 'Works Great',
        sentimentEmoji: '💚',
        rating: 5,
        timestamp: DateTime(2027, 1, 1, 10, 0),
      );
      final second = RefugeFeedbackReceipt(
        id: 'r2',
        message: 'Second note',
        sentimentLabel: 'Idea / Tweak',
        sentimentEmoji: '💡',
        rating: 3,
        timestamp: DateTime(2027, 1, 1, 10, 5),
      );
      await store.saveReceipt(first);
      await store.saveReceipt(second);
      final loaded = await store.loadReceipts();
      expect(loaded.map((r) => r.id).toList(), ['r2', 'r1']);

      final updatedFirst = RefugeFeedbackReceipt(
        id: 'r1',
        message: 'Updated note',
        sentimentLabel: 'Works Great',
        sentimentEmoji: '💚',
        rating: 5,
        timestamp: DateTime(2027, 1, 1, 10, 10),
      );
      await store.saveReceipt(updatedFirst);
      final afterUpdate = await store.loadReceipts();
      expect(afterUpdate.map((r) => r.id).toList(), ['r1', 'r2']);
      expect(afterUpdate.first.message, 'Updated note');
    });
  });
}
