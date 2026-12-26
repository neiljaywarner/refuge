import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:belong_lints/src/hook_widgets.dart';
import 'package:belong_lints/src/hooks_called_unconditionally.dart';
import 'package:belong_lints/src/prefer_hook_widget.dart';
import 'package:belong_lints/src/prefer_use_text_editing_controller.dart';
import 'package:test/test.dart';

void main() {
  group('hooks_called_unconditionally', () {
    test('flags hooks in branches, loops, switch, try, closures, and after return', () {
      final unit = _parse('''
class HookConsumerWidget {}
class Widget {}
class BuildContext {}

class BadHooks extends HookConsumerWidget {
  Widget build(BuildContext context, bool ready, int n) {
    if (ready) {
      useState(0);
    } else {
      useState(1);
    }
    for (var i = 0; i < n; i++) {
      useEffect(() {}, [i]);
    }
    while (ready) {
      useMemoized(() => 1);
      break;
    }
    do {
      useRef(0);
    } while (false);
    switch (n) {
      case 1:
        useListenable(null);
    }
    try {
      useFocusNode();
    } catch (_) {}
    final ternary = ready ? useState(2) : useState(3);
    final short = ready && useState(4);
    void nested() {
      useState(5);
    }
    nested();
    if (!ready) return Widget();
    useScrollController();
    return Widget();
  }
}
''');
      final hits = unconditionalHookViolations(unit);
      expect(hits.map((node) => node.methodName.name).toSet(), {
        'useState',
        'useEffect',
        'useMemoized',
        'useRef',
        'useListenable',
        'useFocusNode',
        'useScrollController',
      });
      expect(hits.length, greaterThanOrEqualTo(12));
    });

    test('allows hooks at the top of build and ignores non-hook helpers', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}

bool useLargeFontHomeLayout(double textScale) => textScale > 1.3;

class GoodHooks extends HookWidget {
  Widget build(BuildContext context, bool ready) {
    final count = useState(0);
    final controller = useTextEditingController();
    useEffect(() {
      count.value;
      return null;
    }, [controller]);
    if (!ready) return Widget();
    final largeFont = useLargeFontHomeLayout(1.4);
    return Widget();
  }
}

class PlainWidget {
  Widget build(BuildContext context, bool ready) {
    if (ready) useState(0);
    return Widget();
  }
}
''');
      expect(unconditionalHookViolations(unit), isEmpty);
    });

    test('flags custom hooks, ??= , null-aware args, and loop conditions', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}
class ScrollController {
  void jumpTo(double value) {}
}

int useCounter() => useState(0).value;

class EdgeHooks extends HookWidget {
  Widget build(BuildContext context, bool ready, int n, Object? supplied) {
    var state = supplied;
    state ??= useState(0);
    ScrollController? controller;
    controller?.jumpTo(useState(0.0).value);
    var i = 0;
    while (useState(true).value && i++ < n) {}
    do {} while (useMemoized(() => false));
    if (ready) useCounter();
    return Widget();
  }
}
''');
      final names = unconditionalHookViolations(unit).map((node) => node.methodName.name).toSet();
      expect(names, containsAll(['useState', 'useMemoized', 'useCounter']));
    });

    test('allows a hook after a caught throw and ignores non-hook helpers', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}

bool useLargeFontHomeLayout(double textScale) => textScale > 1.3;

class CaughtThrow extends HookWidget {
  Widget build(BuildContext context) {
    try {
      throw FormatException();
    } on FormatException {}
    useState(0);
    final largeFont = useLargeFontHomeLayout(1.4);
    return Widget();
  }
}
''');
      expect(unconditionalHookViolations(unit), isEmpty);
    });

    test('allows unconditional hooks in HookBuilder and HookConsumer builders', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}
class HookBuilder {
  HookBuilder({required Widget Function(BuildContext) builder});
}
class HookConsumer {
  HookConsumer({required Widget Function(BuildContext) builder});
}

class ParentHooks extends HookWidget {
  Widget build(BuildContext context) {
    final count = useState(0);
    return HookBuilder(
      builder: (context) {
        final inner = useState(count.value);
        return Widget();
      },
    );
  }
}

class ConsumerParent extends HookWidget {
  Widget build(BuildContext context) {
    return HookConsumer(
      builder: (context) {
        useEffect(() {}, const []);
        return Widget();
      },
    );
  }
}
''');
      expect(unconditionalHookViolations(unit), isEmpty);
    });

    test('flags conditional hooks inside a HookBuilder builder', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}
class HookBuilder {
  HookBuilder({required Widget Function(BuildContext) builder});
}

class ParentHooks extends HookWidget {
  Widget build(BuildContext context, bool ready) {
    return HookBuilder(
      builder: (context) {
        if (ready) useState(0);
        return Widget();
      },
    );
  }
}

class StillNested extends HookWidget {
  Widget build(BuildContext context) {
    void nested() {
      useState(1);
    }
    nested();
    return Widget();
  }
}
''');
      final hits = unconditionalHookViolations(unit);
      expect(hits.map((node) => node.methodName.name), ['useState', 'useState']);
    });

    test('flags hooks in collection if/for elements and if-case guards', () {
      final unit = _parse('''
class HookWidget {}
class Widget {}
class BuildContext {}

class CollectionHooks extends HookWidget {
  Widget build(BuildContext context, bool ready, List<int> items, Object value) {
    final children = [
      if (ready) useState(0),
      for (final item in items) useState(item),
    ];
    if (value case int n when useState(true).value) {
      children;
    }
    return Widget();
  }
}
''');
      expect(unconditionalHookViolations(unit), hasLength(3));
    });

    test('flags conditional hooks in StatefulHookWidget State.build', () {
      final unit = _parse('''
class StatefulHookWidget {}
class State<T> {}
class Widget {}
class BuildContext {}

class Example extends StatefulHookWidget {}
class _ExampleState extends State<Example> {
  Widget build(BuildContext context, bool ready) {
    if (ready) useState(0);
    return Widget();
  }
}
''');
      expect(unconditionalHookViolations(unit), hasLength(1));
    });
  });

  group('prefer_hook_widget', () {
    test('flags State classes that only hold simple fields or controllers', () {
      final unit = _parse('''
class StatefulWidget {}
class ConsumerStatefulWidget {}
class State<T> {}
class ConsumerState<T> {}
class Widget {}
class BuildContext {}
class TextEditingController {
  void dispose() {}
}

class SearchBox extends StatefulWidget {}
class _SearchBoxState extends State<SearchBox> {
  final TextEditingController query = TextEditingController();
  String term = '';
  void dispose() {
    query.dispose();
    super.dispose();
  }
  Widget build(BuildContext context) => Widget();
}

class Toggle extends ConsumerStatefulWidget {}
class _ToggleState extends ConsumerState<Toggle> {
  bool open = false;
  Widget build(BuildContext context) => Widget();
}
''');
      final names = preferHookWidgetClasses(unit)
          .map((node) => node.namePart.typeName.lexeme)
          .toSet();
      expect(names, {'_SearchBoxState', '_ToggleState'});
    });

    test('exempts tickers, keep-alive, observers, and lifecycle overrides', () {
      final unit = _parse('''
class StatefulWidget {}
class State<T> {}
class Widget {}
class BuildContext {}
class TickerProviderStateMixin {}
class SingleTickerProviderStateMixin {}
class AutomaticKeepAliveClientMixin {}
class WidgetsBindingObserver {}
class AnimationController {}
class StreamSubscription<T> {}

class Pulse extends StatefulWidget {}
class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  bool on = false;
  Widget build(BuildContext context) => Widget();
}

class Fade extends StatefulWidget {}
class _FadeState extends State<Fade> with TickerProviderStateMixin {
  bool on = false;
  Widget build(BuildContext context) => Widget();
}

class Keep extends StatefulWidget {}
class _KeepState extends State<Keep> with AutomaticKeepAliveClientMixin {
  bool on = false;
  Widget build(BuildContext context) => Widget();
}

class Life extends StatefulWidget {}
class _LifeState extends State<Life> with WidgetsBindingObserver {
  bool on = false;
  Widget build(BuildContext context) => Widget();
}

class Update extends StatefulWidget {}
class _UpdateState extends State<Update> {
  bool on = false;
  void didUpdateWidget(Update oldWidget) {}
  Widget build(BuildContext context) => Widget();
}

class Deps extends StatefulWidget {}
class _DepsState extends State<Deps> {
  bool on = false;
  void didChangeDependencies() {}
  Widget build(BuildContext context) => Widget();
}

class Streamy extends StatefulWidget {}
class _StreamyState extends State<Streamy> {
  StreamSubscription<int>? sub;
  Widget build(BuildContext context) => Widget();
}

class Anim extends StatefulWidget {}
class _AnimState extends State<Anim> {
  late AnimationController controller;
  Widget build(BuildContext context) => Widget();
}

class Frame extends StatefulWidget {}
class _FrameState extends State<Frame> {
  bool ready = false;
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {});
  }
  Widget build(BuildContext context) => Widget();
}

class WidgetsBinding {
  static final instance = WidgetsBinding();
  void addPostFrameCallback(void Function(Object?) callback) {}
}
''');
      expect(preferHookWidgetClasses(unit), isEmpty);
    });

    test('exempts State that registers this or assigns a service result', () {
      final unit = _parse('''
class StatefulWidget {}
class State<T> {}
class Widget {}
class BuildContext {}
class Registry {
  void addListener(Object listener) {}
  void removeListener(Object listener) {}
}
class Service {
  bool register(Object state) => true;
}

class Bound extends StatefulWidget {}
class _BoundState extends State<Bound> {
  bool ready = false;
  void initState() {
    super.initState();
    ready = Service().register(this);
    Registry().addListener(this);
  }
  void dispose() {
    Registry().removeListener(this);
    super.dispose();
  }
  Widget build(BuildContext context) => Widget();
}
''');
      expect(preferHookWidgetClasses(unit), isEmpty);
    });
  });

  group('controller hook rules', () {
    test('keeps prefer_use_text_editing_controller on hook widgets only', () {
      final unit = _parse('''
class HookWidget {}
class StatefulWidget {}
class State<T> {}
class TextEditingController {}
class FocusNode {}

class Compose extends HookWidget {
  final controller = TextEditingController();
}

class Form extends StatefulWidget {}
class _FormState extends State<Form> {
  final controller = TextEditingController();
  final focus = FocusNode();
}
''');
      final creations = _creations(unit);
      expect(
        creations.where((node) => createsController(node, 'TextEditingController')),
        hasLength(2),
      );
      expect(
        creations.where(
          (node) => createsController(node, 'TextEditingController') && insideHookClass(node),
        ),
        hasLength(1),
      );
    });

    test('flags FocusNode, ScrollController, and PageController in hooks and State', () {
      final unit = _parse('''
class HookConsumerWidget {}
class StatefulWidget {}
class State<T> {}
class FocusNode {}
class ScrollController {}
class PageController {}
class TextEditingController {}

class Hooks extends HookConsumerWidget {
  final focus = FocusNode();
  final scroll = ScrollController();
  final page = PageController();
}

class Page extends StatefulWidget {}
class _PageState extends State<Page> {
  final focus = FocusNode();
  final scroll = ScrollController();
  final page = PageController();
  final text = TextEditingController();
}

class Outside {
  final focus = FocusNode();
}
''');
      final creations = _creations(unit);
      expect(creations.where((node) => createsController(node, 'FocusNode')), hasLength(3));
      expect(
        creations.where(
          (node) => createsController(node, 'FocusNode') && insideHookOrStatefulClass(node),
        ),
        hasLength(2),
      );
      expect(
        creations.where(
          (node) => createsController(node, 'ScrollController') && insideHookOrStatefulClass(node),
        ),
        hasLength(2),
      );
      expect(
        creations.where(
          (node) => createsController(node, 'PageController') && insideHookOrStatefulClass(node),
        ),
        hasLength(2),
      );
    });
  });
}

CompilationUnit _parse(String body) => parseString(content: body).unit;

List<AstNode> _creations(CompilationUnit unit) {
  final found = <AstNode>[];
  unit.accept(_CreationCollector(found));
  return found;
}

class _CreationCollector(this.found) extends RecursiveAstVisitor<void> {
  final List<AstNode> found;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    found.add(node);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    found.add(node);
    super.visitMethodInvocation(node);
  }
}
