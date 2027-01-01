import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_sensory_ui/refuge_sensory_ui.dart';

void main() {
  testWidgets('renders Belong 1.0 title, curated cards, and playback controls', (tester) async {
    await _pumpSheet(tester);

    expect(find.text('Calm Sensory Soundscapes'), findsOneWidget);
    expect(find.text('Gentle auditory masking for focus and regulation.'), findsOneWidget);
    expect(find.text('Warm Brown Noise'), findsOneWidget);
    expect(find.text('Gentle Rain on Leaves'), findsOneWidget);
    expect(find.text('Quiet Forest Stream'), findsOneWidget);
    expect(find.text('Calm Ocean Shallows'), findsOneWidget);
    expect(find.byKey(const Key('soundscape_volume_slider')), findsOneWidget);
    expect(find.byKey(const Key('toggle_soundscape_playback_button')), findsOneWidget);
    expect(find.text('Play Warm Brown Noise'), findsOneWidget);
    expect(find.text('35%'), findsOneWidget);
    expect(find.text('Sleep / Calm Timer'), findsOneWidget);
    expect(find.byKey(const Key('timer_chip_off')), findsOneWidget);
    expect(find.byKey(const Key('close_soundscape_sheet_button')), findsOneWidget);
  });

  testWidgets('tapping a soundscape card fires onSelectSoundscape', (tester) async {
    SensorySoundscape? selected;
    await _pumpSheet(tester, onSelectSoundscape: (soundscape) => selected = soundscape);

    await tester.tap(find.byKey(const Key('soundscape_card_gentle_rain')));
    await tester.pump();

    expect(selected?.id, 'gentle_rain');
  });

  testWidgets('tapping a sleep timer chip fires onSleepTimerChanged', (tester) async {
    int? minutes = -1;
    await _pumpSheet(tester, onSleepTimerChanged: (value) => minutes = value);

    await tester.ensureVisible(find.byKey(const Key('timer_chip_15')));
    await tester.tap(find.byKey(const Key('timer_chip_15')));
    await tester.pump();

    expect(minutes, 15);
  });

  testWidgets('master play button fires onTogglePlay and shows pause copy while playing', (
    tester,
  ) async {
    var toggled = 0;
    await _pumpSheet(tester, isPlaying: true, onTogglePlay: () => toggled++);

    expect(find.text('Pause Soundscape'), findsOneWidget);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('toggle_soundscape_playback_button')));
    await tester.tap(find.byKey(const Key('toggle_soundscape_playback_button')));
    await tester.pump();

    expect(toggled, 1);
  });

  testWidgets('volume slider reports the dragged value', (tester) async {
    double? volume;
    await _pumpSheet(tester, onVolumeChanged: (value) => volume = value);

    await tester.drag(find.byKey(const Key('soundscape_volume_slider')), const Offset(40, 0));
    await tester.pump();

    expect(volume, isNotNull);
  });

  testWidgets('close button uses the provided callback', (tester) async {
    var closed = 0;
    await _pumpSheet(tester, onClose: () => closed++);

    await tester.tap(find.byKey(const Key('close_soundscape_sheet_button')));
    await tester.pump();

    expect(closed, 1);
  });

  testWidgets('tenant copy overrides keep the same keys and cards', (tester) async {
    await _pumpSheet(
      tester,
      title: 'Quiet Sounds',
      subtitle: 'Soft masking audio for focus.',
      pauseLabel: 'Pause Quiet Sounds',
    );

    expect(find.text('Quiet Sounds'), findsOneWidget);
    expect(find.text('Soft masking audio for focus.'), findsOneWidget);
    expect(find.byKey(const Key('soundscape_card_brown_noise')), findsOneWidget);
    expect(find.text('Calm Sensory Soundscapes'), findsNothing);
  });
}

Future<void> _pumpSheet(
  WidgetTester tester, {
  bool isPlaying = false,
  String title = 'Calm Sensory Soundscapes',
  String subtitle = 'Gentle auditory masking for focus and regulation.',
  String pauseLabel = 'Pause Soundscape',
  ValueChanged<SensorySoundscape>? onSelectSoundscape,
  ValueChanged<double>? onVolumeChanged,
  ValueChanged<int?>? onSleepTimerChanged,
  VoidCallback? onTogglePlay,
  VoidCallback? onClose,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 1400);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CalmSoundscapeSheet(
          activeSoundscape: SensorySoundscape.curatedSoundscapes.first,
          isPlaying: isPlaying,
          volume: 0.35,
          sleepTimerMinutes: null,
          title: title,
          subtitle: subtitle,
          pauseLabel: pauseLabel,
          onSelectSoundscape: onSelectSoundscape ?? (_) {},
          onVolumeChanged: onVolumeChanged ?? (_) {},
          onSleepTimerChanged: onSleepTimerChanged ?? (_) {},
          onTogglePlay: onTogglePlay ?? () {},
          onClose: onClose,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
