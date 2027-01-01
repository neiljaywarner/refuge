// Platform folders are not committed. Before the first run:
//   flutter create --platforms=web,android,linux .
// Add --dart-define=FAIL=true to `flutter run` to see the error state.
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';

void main() =>
    runApp(const ExampleApp(source: SampleDirectorySource(fail: bool.fromEnvironment('FAIL'))));

const sampleMembers = [
  RefugeDirectoryMember(
    name: 'David M.',
    role: 'Community Organizer',
    bio: 'Keeps gatherings calm and predictable.',
    affiliation: 'North Circle',
    isAffiliated: true,
    comfortBadges: ['Clear expectations preferred'],
  ),
  RefugeDirectoryMember(
    name: 'Sarah K.',
    role: 'Member',
    bio: 'Enjoys quiet study and long walks.',
    affiliation: 'Visitor',
    isAffiliated: false,
    comfortBadges: ['Sensory Sensitive'],
  ),
];

/// The example's only I/O boundary.
class SampleDirectorySource {
  const SampleDirectorySource({this.fail = false});

  final bool fail;

  Future<List<RefugeDirectoryMember>> load() async =>
      fail ? throw StateError('directory unavailable') : sampleMembers;
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key, required this.source, this.showWelcome = true, this.textScale});

  final SampleDirectorySource source;
  final bool showWelcome;
  final double? textScale;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Refuge Directory',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF3F6C66)),
    builder: textScale == null
        ? null
        : (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: .linear(textScale!)),
            child: child!,
          ),
    home: _Home(source: source, showWelcome: showWelcome),
  );
}

const _affiliation = RefugeAffiliationConfig(
  enabled: true,
  prompt: 'Which circle do you attend?',
  options: ['North Circle', 'South Circle'],
  nonMemberOption: 'Visitor',
);

class _Home extends HookWidget {
  const _Home({required this.source, required this.showWelcome});

  final SampleDirectorySource source;
  final bool showWelcome;

  @override
  Widget build(BuildContext context) {
    final welcoming = useState(showWelcome);
    final attempt = useState(0);
    final members = useFuture(useMemoized(source.load, [attempt.value]), preserveState: false);
    final profile = useState(
      const RefugeProfileDraft(
        firstName: 'Community',
        lastName: 'Member',
        email: 'member@belongonthespectrum.com',
        affiliation: 'North Circle',
      ),
    );
    final current = profile.value;
    final displayName = '${current.firstName} ${current.lastName}'.trim();

    if (welcoming.value) {
      return RefugeWelcomeCard(
        affiliation: _affiliation,
        onSkip: () => welcoming.value = false,
        onSave: (name, affiliation) {
          profile.value = RefugeProfileDraft(
            firstName: name,
            email: current.email,
            affiliation: affiliation ?? '',
          );
          welcoming.value = false;
        },
      );
    }

    return RefugeDirectoryView<RefugeDirectoryMember>(
      members: members.data ?? const [],
      isLoading: members.connectionState == .waiting,
      hasError: members.hasError,
      onRetry: () => attempt.value++,
      onBack: () => welcoming.value = true,
      onMemberTap: (member) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Selected ${member.name}'))),
      selfProfile: RefugeSelfProfile(
        displayName: displayName,
        initials: displayName.isEmpty ? 'M' : displayName[0].toUpperCase(),
        tagline: current.bio,
      ),
      onEditProfile: () => showDialog<void>(
        context: context,
        builder: (_) => RefugeProfileEditForm(
          initial: current,
          isSignedIn: true,
          displayName: displayName,
          avatar: const CircleAvatar(child: Icon(Icons.person)),
          affiliation: _affiliation,
          onSave: (draft) => profile.value = draft,
        ),
      ),
    );
  }
}
