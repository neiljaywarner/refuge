import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_sensory_ui/refuge_sensory_ui.dart';

void main() {
  group('SensoryMode', () {
    test('keeps Belong 1.0 visual modes', () {
      expect(SensoryMode.values.map((mode) => mode.name).toList(), [
        'clean',
        'sage',
        'charcoal',
        'contrast',
      ]);
    });
  });

  group('SensoryFontScale', () {
    test('defines 4 calm-tech presets with correct scale factors', () {
      expect(SensoryFontScale.standard.scaleFactor, 1.0);
      expect(SensoryFontScale.comfort.scaleFactor, 1.15);
      expect(SensoryFontScale.spacious.scaleFactor, 1.30);
      expect(SensoryFontScale.clarity.scaleFactor, 1.50);
      expect(SensoryFontScale.standard.label, 'Standard');
      expect(SensoryFontScale.comfort.percentage, '115%');
      expect(SensoryFontScale.clarity.label, 'Max Clarity');
      expect(SensoryFontScale.values.length, 4);
    });
  });

  group('composeSystemAndSensoryScaler', () {
    test('a standard sensory preset keeps the system scaler', () {
      const system = TextScaler.linear(2);
      final combined = composeSystemAndSensoryScaler(system: system, sensoryFactor: 1);
      expect(combined, system);
      expect(combined.scale(10), 20);
    });

    test('a sensory preset multiplies the system scaler and is not clamped', () {
      final combined = composeSystemAndSensoryScaler(
        system: const TextScaler.linear(2),
        sensoryFactor: 1.5,
      );
      expect(combined.scale(10), 30);
      expect(combined.scale(16), 48);
    });

    test('multiplying no scaling yields the sensory preset', () {
      final combined = composeSystemAndSensoryScaler(
        system: TextScaler.noScaling,
        sensoryFactor: 1.3,
      );
      expect(combined.scale(10), closeTo(13, 0.01));
    });

    test('clamp keeps a large factor inside the requested product bounds', () {
      final combined = composeSystemAndSensoryScaler(
        system: const TextScaler.linear(2),
        sensoryFactor: 4,
      );
      expect(combined.scale(10), 80);

      final clamped = combined.clamp(minScaleFactor: 1, maxScaleFactor: 3);
      expect(clamped.scale(10), closeTo(30, 0.001));
      expect(clamped.scale(16), closeTo(48, 0.001));
    });
  });

  group('SensorySoundscape', () {
    test('curated soundscapes list contains essential calm textures', () {
      final soundscapes = SensorySoundscape.curatedSoundscapes;
      expect(soundscapes.length, greaterThanOrEqualTo(4));

      final ids = soundscapes.map((s) => s.id).toList();
      expect(ids, contains('brown_noise'));
      expect(ids, contains('gentle_rain'));
      expect(ids, contains('forest_stream'));
      expect(ids, contains('ocean_shallows'));
      expect(soundscapes.first.title, 'Warm Brown Noise');
      expect(soundscapes.first.defaultVolume, 0.35);
    });

    test('props supports value equality', () {
      const a = SensorySoundscape(
        id: 'test_sound',
        title: 'Test Sound',
        description: 'Test description',
        iconEmoji: '🎵',
        category: SoundscapeCategory.ambient,
      );
      const b = SensorySoundscape(
        id: 'test_sound',
        title: 'Test Sound',
        description: 'Test description',
        iconEmoji: '🎵',
        category: SoundscapeCategory.ambient,
      );

      expect(a, equals(b));
    });
  });
}
