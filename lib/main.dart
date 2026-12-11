import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoIcons, CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'game.dart';
import 'game_bloc.dart';

const bg = Color(0xff0b0c24),
    card = Color(0xff15173a),
    raised = Color(0xff1b1d45),
    track = Color(0xff25285a),
    cyan = Color(0xff3ee6f2),
    violet = Color(0xffc9a6ff),
    amber = Color(0xffffb357),
    muted = Color(0xffb6bcdf),
    ink = Color(0xfff2f4ff);
const preview = String.fromEnvironment('AFK_PREVIEW');
const bridge = MethodChannel('afk/lobby');
void main() => runApp(const AfkApp());

class AfkApp extends StatelessWidget {
  const AfkApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'IB and S Afk Mode',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: cyan,
        secondary: violet,
        surface: card,
        onSurface: ink,
      ),
      fontFamily: '.SF Pro Text',
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xee151730),
        indicatorColor: track,
      ),
      visualDensity: VisualDensity.standard,
    ),
    home: const Lobby(),
  );
}

class Lobby extends StatefulWidget {
  const Lobby({super.key});
  @override
  State<Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<Lobby> with WidgetsBindingObserver {
  late final GameBloc bloc;
  Game get g => bloc.state;
  int tab = 0;
  String? photoFolder;
  bool loaded = false, setup = false, solid = false;
  Timer? ticker;
  final labels = ['Session', 'Quests', 'Game log', 'Warm-up', 'Analytics'];
  final icons = [
    CupertinoIcons.timer,
    CupertinoIcons.checkmark_seal,
    Icons.sports_esports_outlined,
    CupertinoIcons.waveform_path_ecg,
    CupertinoIcons.chart_bar,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<dynamic> native(String name, [dynamic args]) async {
    if (preview.isNotEmpty) return null;
    try {
      return await bridge.invokeMethod(name, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.message ?? 'This feature is unavailable.')),
        );
      }
      return null;
    }
  }

  Future<void> load() async {
    Game g = Game({});
    if (preview.isNotEmpty) {
      setup = preview == 'setup';
      if (!setup && preview != 'welcome') {
        g.start();
        g.data.addAll({'elapsed': 4980, 'next': 5700, 'xp': 6640});
        g.days[g.today] = [5, 3, 1, 0, 0];
        tab = math.max(
          0,
          [
            'session',
            'quests',
            'game-log',
            'warm-up',
            'stats',
          ].indexOf(preview),
        );
        if (preview == 'break') g.beginBreak();
      }
    }
    final raw = await native('load');
    if (!mounted) return;
    if (raw is String && raw.isNotEmpty) g = Game(jsonDecode(raw));
    final migrated = raw is String && raw.isNotEmpty && g.migrateProfile();
    g.data['journalVersion'] = 1;
    photoFolder = await native('photoFolder') as String?;
    solid = await native('solid') == true;
    if (!mounted) return;
    loaded = true;
    bloc = GameBloc(
      g,
      persist: save,
      speak: (game) => native('speak', message(game)),
      feedback: HapticFeedback.mediumImpact,
    );
    if (migrated) save(g);
    setState(() {});
    bridge.setMethodCallHandler((c) async {
      if (c.method == 'action') await pending();
    });
    await pending();
    if (!mounted) return;
    tick();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  Future<void> pending() async {
    final actions = await native('consume');
    if (!mounted || actions is! List || !g.ready) return;
    bloc.consume(actions);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!loaded) return;
    if (state == AppLifecycleState.resumed) {
      pending();
      tick();
      native('solid').then((v) {
        if (mounted) setState(() => solid = v == true);
      });
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    if (loaded) bloc.close();
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    super.dispose();
  }

  void tick() => bloc.tick();

  String message(Game g) => g.mate == 'Kai'
      ? (g.left <= 0
            ? 'Match over. Stand up and reset.'
            : 'Shoulders down. Take the next break with me.')
      : (g.left <= 0
            ? 'Take a breath. I’ll keep your place in the lobby.'
            : 'Between rounds, grab some water. You’ve got this.');
  void save(Game g) {
    final data = {
      'state': jsonEncode(g.data),
      'name': g.mate,
      'mode': modes[g.mode],
      'deadline': g.now + g.left,
      'started': g.now - g.elapsed,
      'running': g.running,
      'live': g.flag('live', true) && g.ready,
      'remind':
          g.ready && g.running && !g.deferred && !g.breaking && g.left > 0,
      'message': message(g),
      'water': g.q[0],
      'goal': g.goal,
      'done': g.completed(g.today),
      'total': g.questCount,
      'remaining': List.generate(g.questCount, (i) => i)
          .where((i) => g.q[i] < g.target(i))
          .map((i) => g.questName(i))
          .join(', '),
      'day': g.today,
    };
    native('save', data);
  }

  Widget text(
    String s, {
    double size = 16,
    Color color = ink,
    FontWeight weight = FontWeight.w500,
  }) => Text(
    s,
    style: TextStyle(
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: 1.28,
    ),
  );
  Widget heading(String s) => Text(
    s,
    style: const TextStyle(
      fontSize: 32,
      height: 1.08,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.3,
    ),
  );
  Widget stack(List<Widget> items, {double gap = 14}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) SizedBox(height: gap),
        items[i],
      ],
    ],
  );
  Widget box(Widget child, {Color? border, DecorationImage? art}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: card,
      borderRadius: BorderRadius.circular(22),
      image: art,
      border: Border.all(color: border ?? track),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
  Widget image(String key, {double? height, BoxFit fit = BoxFit.cover}) =>
      Image.asset(
        'assets/$key.jpg',
        fit: fit,
        height: height,
        width: double.infinity,
        alignment: Alignment.topCenter,
        excludeFromSemantics: true,
      );
  Widget avatar([String? who]) => CircleAvatar(
    radius: 23,
    backgroundImage: AssetImage(
      'assets/${(who ?? g.mate).toLowerCase()}Face.jpg',
    ),
  );
  Widget primary(String s, VoidCallback f) => Press(
    child: FilledButton(
      onPressed: f,
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 52),
        backgroundColor: cyan,
        foregroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: text(s, color: bg, weight: FontWeight.bold),
    ),
  );
  Widget bubble(String message) => box(
    Row(
      children: [
        avatar(),
        const SizedBox(width: 12),
        Expanded(child: text('${g.mate} · $message', size: 15)),
      ],
    ),
  );
  Widget bar(double value, [Color color = cyan]) => LinearProgressIndicator(
    value: value.clamp(0, 1),
    minHeight: 7,
    borderRadius: BorderRadius.circular(8),
    backgroundColor: track,
    color: color,
  );
  Widget choices(List<String> values, int selected, ValueChanged<int> pick) =>
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (int i = 0; i < values.length; i++)
            ChoiceChip(
              label: Text(values[i]),
              selected: selected == i,
              onSelected: (_) => pick(i),
            ),
        ],
      );
  Widget artCard(String key, double h) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: image(key, height: h),
  );
  Widget glass(Widget w) => ClipRect(
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: solid ? 0 : 18, sigmaY: solid ? 0 : 18),
      child: ColoredBox(
        color: solid ? card : card.withValues(alpha: .9),
        child: w,
      ),
    ),
  );
  Widget scroll(Widget w) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 870),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
        children: [w],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return BlocBuilder<GameBloc, Game>(
      bloc: bloc,
      builder: (context, _) => buildLobby(context),
    );
  }

  Widget buildLobby(BuildContext context) {
    final wide =
        MediaQuery.sizeOf(context).width >= 700 &&
        MediaQuery.sizeOf(context).height >= 550;
    Widget body;
    if (!g.ready) {
      body = setup
          ? Column(
              children: [
                Expanded(child: scroll(loadout())),
                glass(
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: primary('Start playing', () {
                        bloc.start();
                        native('notifications');
                      }),
                    ),
                  ),
                ),
              ],
            )
          : welcome(wide);
    } else if (g.breaking) {
      body = scroll(breakPage());
    } else {
      final page = scroll([session, quests, gameLog, warmup, stats][tab]());
      final view = AnimatedSwitcher(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200,
        ),
        child: KeyedSubtree(key: ValueKey(tab), child: page),
      );
      body = wide
          ? Row(
              children: [
                NavigationRail(
                  extended: MediaQuery.sizeOf(context).width >= 900,
                  backgroundColor: card,
                  selectedIndex: tab,
                  onDestinationSelected: selectTab,
                  destinations: [
                    for (int i = 0; i < labels.length; i++)
                      NavigationRailDestination(
                        icon: Icon(icons[i]),
                        label: Text(labels[i]),
                      ),
                  ],
                ),
                Expanded(child: view),
              ],
            )
          : Column(
              children: [
                Expanded(child: view),
                glass(
                  NavigationBar(
                    selectedIndex: tab,
                    onDestinationSelected: selectTab,
                    destinations: [
                      for (int i = 0; i < labels.length; i++)
                        NavigationDestination(
                          icon: Icon(icons[i]),
                          label: labels[i],
                        ),
                    ],
                  ),
                ),
              ],
            );
    }
    return Scaffold(
      body: SafeArea(
        child: CustomPaint(painter: GridBackdrop(), child: body),
      ),
    );
  }

  void selectTab(int value) => setState(() => tab = value);
  Widget welcome(bool wide) {
    final content = stack([
      text(
        'HEALTH CO-OP FOR GAMERS',
        size: 12,
        color: cyan,
        weight: FontWeight.bold,
      ),
      const Text(
        'IB and S Afk Mode',
        style: TextStyle(
          fontSize: 58,
          height: 1,
          fontWeight: FontWeight.w900,
          letterSpacing: -4,
        ),
      ),
      text(
        'Meet the teammates who look out for you between matches.',
        size: 19,
        color: muted,
      ),
      for (final (icon, label) in [
        (icons[0], 'Breaks that fit your session'),
        (icons[1], 'Daily health quests and XP'),
        (icons[3], 'Quick resets for wrists, eyes and back'),
      ])
        Row(
          children: [
            Icon(icon, color: violet),
            const SizedBox(width: 12),
            Expanded(child: text(label)),
          ],
        ),
      primary('Get started', () => setState(() => setup = true)),
      TextButton(
        onPressed: () {
          bloc.start();
          native('notifications');
        },
        child: const Text('Start with default loadout'),
      ),
    ]);
    if (wide && MediaQuery.orientationOf(context) == Orientation.landscape) {
      return Row(
        children: [
          Expanded(child: image('duo', fit: BoxFit.fitWidth)),
          Expanded(child: scroll(content)),
        ],
      );
    }
    return ListView(
      children: [
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Colors.white, Colors.transparent],
            stops: [0, .8, 1],
          ).createShader(r),
          blendMode: BlendMode.dstIn,
          child: image(
            'duo',
            height: math.min(440, MediaQuery.sizeOf(context).width * .65),
          ),
        ),
        Padding(padding: const EdgeInsets.all(24), child: content),
      ],
    );
  }

  Widget loadout() {
    final platforms = List<String>.from(g.data['platforms'] ?? ['PC']);
    return stack([
      bar(2 / 3),
      heading('Set up your loadout'),
      text('Where do you play?', color: muted),
      Wrap(
        spacing: 8,
        children: [
          for (final p in ['PC', 'Console', 'Mobile', 'Handheld'])
            FilterChip(
              label: Text(p),
              selected: platforms.contains(p),
              onSelected: (on) => bloc.platform(p, on),
            ),
        ],
      ),
      text('How long is a typical session?'),
      choices(['Under 1h', '1–3h', '3h+'], g.mode, (v) => bloc.mode(v)),
      text('Pick your teammate'),
      mates(),
      box(
        Row(
          children: [
            Expanded(child: text('Daily water goal')),
            IconButton(
              tooltip: 'Fewer glasses',
              onPressed: g.goal > 4 ? () => bloc.adjustGoal(-1) : null,
              icon: const Icon(Icons.remove),
            ),
            Text('${g.goal}'),
            IconButton(
              tooltip: 'More glasses',
              onPressed: g.goal < 14 ? () => bloc.adjustGoal(1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
      bubble(
        g.mate == 'Nova'
            ? 'I’ll nudge you every ${g.interval ~/ 60} minutes.'
            : 'Every ${g.interval ~/ 60} minutes, take a break.',
      ),
    ]);
  }

  Widget mates() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final n in ['Nova', 'Kai'])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Semantics(
              selected: n == g.mate,
              button: true,
              child: InkWell(
                onTap: () => bloc.mate(n),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: n == g.mate ? cyan : track,
                      width: 2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      image(n.toLowerCase(), height: 160),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: stack([
                          text(n, weight: FontWeight.bold, size: 22),
                          text(
                            n == 'Nova' ? 'Support · chill' : 'Tank · strict',
                            size: 14,
                            color: violet,
                          ),
                          text(
                            n == 'Nova'
                                ? 'Gentle nudges between matches.'
                                : 'Clear calls when it’s time to reset.',
                            size: 14,
                            color: muted,
                          ),
                        ], gap: 5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
  Widget toggle(
    String label,
    String sub,
    String key, {
    bool initial = false,
    VoidCallback? after,
  }) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: text(label),
    subtitle: text(sub, size: 14, color: muted),
    value: g.flag(key, initial),
    onChanged: (v) {
      bloc.preference(key, v);
      after?.call();
    },
  );
  Widget time(String t, double size) => Text(
    t,
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
  Widget session() => stack([
    Row(
      children: [
        avatar(),
        const SizedBox(width: 12),
        Expanded(
          child: stack([
            text('Teammate · ${g.mate}', size: 14, color: muted),
            heading('Session'),
          ], gap: 2),
        ),
        text(
          '${g.streak((d) => g.completed(d) == g.questCountOn(d))}d streak',
          color: amber,
          size: 14,
        ),
      ],
    ),
    box(
      stack([
        text(
          '${g.running ? "In game" : "Paused"}   ·   ${modes[g.mode]}',
          color: cyan,
        ),
        time(clock(g.elapsed, hours: true), 44),
        text(
          'Next break in   ${g.left <= 0 ? "Now!" : clock(g.left)}',
          color: g.left <= 0 ? amber : ink,
        ),
        bar(1 - g.left / g.interval, g.left <= 0 ? amber : cyan),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              onPressed: bloc.toggleSession,
              child: Text(g.running ? 'Pause' : 'Resume'),
            ),
            primary('Break +50 XP', bloc.beginBreak),
          ],
        ),
      ]),
      art: const DecorationImage(
        image: AssetImage('assets/garden.jpg'),
        fit: BoxFit.cover,
        colorFilter: ColorFilter.mode(Color(0xdd0b0c24), BlendMode.srcOver),
      ),
    ),
    text('Session mode'),
    choices(modes, g.mode, bloc.mode),
    if (g.mode == 1)
      toggle(
        'Match in progress',
        'Hold break reminders until the round ends.',
        'match',
      ),
    bubble(message(g)),
    toggle(
      'Live Activity',
      'Break timer in the Dynamic Island',
      'live',
      initial: true,
    ),
    ExpansionTile(
      title: const Text('Session settings'),
      children: [
        mates(),
        toggle(
          'Voice tips',
          'Speak break reminders between matches.',
          'voice',
          initial: true,
        ),
        toggle(
          'Quiet during ranked',
          'Wait until your marked match ends.',
          'quiet',
          initial: true,
        ),
        TextButton(
          onPressed: () => native('invite'),
          child: const Text('Invite a friend'),
        ),
      ],
    ),
    OutlinedButton(
      onPressed: bloc.endSession,
      child: const Text('End session'),
    ),
  ]);
  Future<void> createQuest() async {
    final form = GlobalKey<FormState>();
    String name = '';
    int goal = 1;
    final created = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Create a daily quest'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  autofocus: true,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Quest name',
                    hintText: 'Walk around the room',
                  ),
                  validator: (s) => s == null || s.trim().isEmpty
                      ? 'Enter a quest name'
                      : null,
                  onSaved: (s) => name = s!.trim(),
                ),
                TextFormField(
                  initialValue: '1',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Daily target',
                    helperText: '1–99 steps · 50 XP on completion',
                  ),
                  validator: (s) {
                    final n = int.tryParse(s?.trim() ?? '');
                    return n == null || n < 1 || n > 99
                        ? 'Enter a number from 1 to 99'
                        : null;
                  },
                  onSaved: (s) => goal = int.parse(s!.trim()),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                form.currentState!.save();
                Navigator.pop(dialog, true);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created == true && mounted) bloc.addQuest(name, goal);
  }

  Widget quests() => stack([
    heading('Daily quests'),
    OutlinedButton.icon(
      onPressed: createQuest,
      icon: const Icon(Icons.add),
      label: const Text('Create quest'),
    ),
    text(
      '${g.completed(g.today)} of ${g.questCount} done · Resets at 6:00 AM',
      color: muted,
    ),
    box(
      stack([
        text('Level ${1 + g.xp ~/ 1000}', size: 25, color: violet),
        bar(g.xp % 1000 / 1000, violet),
        text('${g.xp % 1000} / 1,000 XP', size: 14, color: muted),
      ]),
    ),
    for (final i in [
      ...List.generate(g.customQuests.length, (n) => g.questCount - 1 - n),
      ...List.generate(names.length, (n) => n),
    ])
      InkWell(
        onTap: () => bloc.tapQuest(i),
        child: box(
          stack([
            Row(
              children: [
                Expanded(child: text(g.questName(i), weight: FontWeight.bold)),
                text(
                  g.q[i] >= g.target(i) ? '✓' : '${g.q[i]}/${g.target(i)}',
                  color: cyan,
                ),
              ],
            ),
            text(
              i >= names.length
                  ? 'Personal daily quest'
                  : [
                      'Drink ${g.goal} glasses of water',
                      'Look 20 feet away for 20 seconds',
                      'Warm up your hands',
                      'Relax your shoulders',
                      'Stand up and take a stretch break',
                    ][i],
              color: muted,
              size: 14,
            ),
            attachments(
              g.data['questPhotos']?[i.toString()],
              (file) => bloc.addQuestPhoto(i, file),
            ),
            bar(g.q[i] / g.target(i)),
            text('+${g.reward(i)} XP', color: violet, size: 13),
          ], gap: 7),
        ),
      ),
  ]);
  Future<void> logGame() async {
    final form = GlobalKey<FormState>();
    String name = '';
    int minutes = 0;
    var date = DateTime.now();
    bool pickingDate = false;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, refresh) {
          final wide = MediaQuery.sizeOf(ctx).width >= 700;
          return Padding(
            padding: EdgeInsets.only(
              left: wide ? 16 : 0,
              right: wide ? 16 : 0,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom + (wide ? 16 : 0),
            ),
            child: Material(
              color: card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(30),
                  bottom: Radius.circular(wide ? 30 : 0),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  child: Form(
                    key: form,
                    child: stack([
                      Center(
                        child: Container(
                          width: 36,
                          height: 5,
                          decoration: BoxDecoration(
                            color: muted.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(sheet, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () {
                              if (form.currentState!.validate()) {
                                form.currentState!.save();
                                Navigator.pop(sheet, true);
                              }
                            },
                            child: const Text('Save session'),
                          ),
                        ],
                      ),
                      heading('New session'),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: raised,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Column(
                            children: [
                              TextFormField(
                                maxLength: 80,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(
                                    Icons.sports_esports_outlined,
                                    color: violet,
                                  ),
                                  labelText: 'Game name',
                                  hintText: 'What did you play?',
                                  counterText: '',
                                  border: InputBorder.none,
                                ),
                                validator: (s) => s == null || s.trim().isEmpty
                                    ? 'Enter a game name'
                                    : null,
                                onSaved: (s) => name = s!.trim(),
                              ),
                              const Divider(height: 1, color: track),
                              TextFormField(
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(
                                    CupertinoIcons.timer,
                                    color: violet,
                                  ),
                                  labelText: 'Minutes played',
                                  hintText: '45',
                                  border: InputBorder.none,
                                ),
                                validator: (s) {
                                  final n = int.tryParse(s?.trim() ?? '');
                                  return n == null || n < 1 || n > 1440
                                      ? 'Enter 1 to 1440 minutes'
                                      : null;
                                },
                                onSaved: (s) => minutes = int.parse(s!.trim()),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Material(
                        color: raised,
                        borderRadius: BorderRadius.circular(18),
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(
                                CupertinoIcons.calendar,
                                color: violet,
                              ),
                              title: const Text('Date played'),
                              trailing: Text(
                                MaterialLocalizations.of(ctx)
                                    .formatMediumDate(date),
                                style: const TextStyle(color: cyan),
                              ),
                              onTap: () {
                                FocusScope.of(ctx).unfocus();
                                refresh(() => pickingDate = !pickingDate);
                              },
                            ),
                            if (pickingDate)
                              SizedBox(
                                height: 175,
                                child: CupertinoDatePicker(
                                  mode: CupertinoDatePickerMode.date,
                                  initialDateTime: date,
                                  minimumDate: DateTime(1970),
                                  maximumDate: DateTime.now(),
                                  onDateTimeChanged: (value) =>
                                      refresh(() => date = value),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (saved == true && mounted) bloc.recordGame(name, minutes, date);
  }

  Future<void> addPhoto(void Function(String) attach) async {
    final source = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from library'),
            onTap: () => Navigator.pop(sheet, 'pickPhoto'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take photo'),
            onTap: () => Navigator.pop(sheet, 'takePhoto'),
          ),
          ListTile(
            title: const Text('Cancel'),
            onTap: () => Navigator.pop(sheet),
          ),
        ],
      ),
    );
    if (!mounted || source == null) return;
    final file = await native(source);
    if (mounted && file is String) attach(file);
  }

  Widget attachments(List<dynamic>? files, void Function(String) attach) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (photoFolder != null)
            for (final name in files?.whereType<String>() ?? const <String>[])
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File('$photoFolder/$name'),
                  width: 68,
                  height: 68,
                  cacheWidth: 204,
                  fit: BoxFit.cover,
                  semanticLabel: 'Attached photo',
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
              ),
          TextButton.icon(
            onPressed: () => addPhoto(attach),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Add photo'),
          ),
        ],
      );

  Widget gameLog() {
    final entries = g.gameLog;
    final count = entries.length;
    final dates = entries.map((e) => e['date'] as String).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    final total = entries.fold<int>(0, (sum, e) => sum + (e['minutes'] as int));
    return stack([
      heading('Game log'),
      box(
        stack([
          text('Logged playtime', color: muted),
          time(g.playDuration(total), 36),
          text(
            '${entries.length} ${entries.length == 1 ? 'session' : 'sessions'}',
            color: violet,
          ),
        ]),
      ),
      primary('Log a game', logGame),
      if (entries.isEmpty)
        text(
          'Record a game and how long you played. Your log stays on this device.',
          color: muted,
        ),
      for (final day in dates) ...[
        text(
          MaterialLocalizations.of(context).formatFullDate(DateTime.parse(day)),
          color: muted,
          size: 14,
        ),
        for (final (index, e) in entries.indexed.where(
          (item) => item.$2['date'] == day,
        ))
          box(
            stack([
              Row(
                children: [
                  const Icon(Icons.sports_esports_outlined, color: violet),
                  const SizedBox(width: 12),
                  Expanded(child: text(e['title'], weight: FontWeight.bold)),
                  const SizedBox(width: 8),
                  text(g.playDuration(e['minutes']), color: cyan),
                ],
              ),
              attachments(
                e['photos'],
                (file) => bloc.addSessionPhoto(count - 1 - index, file),
              ),
            ]),
          ),
      ],
    ]);
  }

  Widget warmup() {
    final active = g.data['warmEnd'] != null;
    final i = g.routine;
    return stack([
      heading('Warm-up'),
      artCard('garden', 140),
      LayoutBuilder(
        builder: (_, c) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int n = 0; n < 4; n++)
              SizedBox(
                width: (c.maxWidth - 8) / 2,
                child: OutlinedButton(
                  onPressed: () => bloc.selectRoutine(n),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: n == i ? raised : card,
                    side: BorderSide(color: n == i ? cyan : track),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: stack([
                      text(routines[n]),
                      text('${durations[n]} sec', size: 14, color: muted),
                    ], gap: 4),
                  ),
                ),
              ),
          ],
        ),
      ),
      box(
        stack([
          heading(routines[i]),
          time(clock(g.warmLeft), 36),
          for (int n = 0; n < 3; n++)
            text(
              '${n + 1}.  ${steps[i][n]}',
              color:
                  active &&
                      ((durations[i] - g.warmLeft) * 3 ~/ durations[i]) == n
                  ? cyan
                  : muted,
            ),
          primary(active ? 'Stop' : 'Start · +30 XP', bloc.toggleRoutine),
        ]),
      ),
    ]);
  }

  Widget breakPage() {
    final b = g.rest;
    return stack([
      Row(
        children: [
          Expanded(child: heading('Break time')),
          IconButton(
            tooltip: 'Close break',
            onPressed: () => bloc.closeBreak(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      artCard(g.asset, 210),
      bubble(
        g.mate == 'Kai'
            ? 'Match over. One minute AFK.'
            : 'One quiet minute. I’ll wait here.',
      ),
      Center(
        child: SizedBox.square(
          dimension: 112,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CircularProgressIndicator(
                  value: g.restLeft / 60,
                  strokeWidth: 7,
                  backgroundColor: track,
                ),
              ),
              time(clock(g.restLeft), 26),
            ],
          ),
        ),
      ),
      for (int i = 0; i < 3; i++)
        CheckboxListTile(
          value: b['tasks'][i],
          title: text(
            [
              'Stand up and stretch',
              'Drink a glass of water',
              'Look 20 ft away for 20 s',
            ][i],
          ),
          subtitle: text('+${[20, 20, 10][i]} XP', size: 13, color: violet),
          onChanged: (v) => bloc.breakTask(i, v ?? false),
        ),
      primary(
        g.restLeft == 0
            ? "I’m back · +50 XP"
            : b['end'] != null
            ? 'Pause timer'
            : g.restLeft == 60
            ? 'Start 60 s break'
            : 'Resume break',
        bloc.advanceBreak,
      ),
      TextButton(
        onPressed: () => bloc.closeBreak(snooze: true),
        child: const Text('Snooze 5 min · −10 XP'),
      ),
    ]);
  }

  Future<void> editNote(String date) async {
    String draft = g.sleepNotes[date] ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('How did you sleep?'),
        content: SingleChildScrollView(
          child: TextFormField(
            initialValue: draft,
            autofocus: true,
            minLines: 3,
            maxLines: 7,
            decoration: InputDecoration(
              labelText: MaterialLocalizations.of(dialog)
                  .formatMediumDate(DateTime.parse(date)),
              hintText: 'Write whatever you remember…',
            ),
            onChanged: (value) => draft = value,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, draft),
            child: const Text('Save note'),
          ),
        ],
      ),
    );
    if (result != null && mounted) bloc.setNote(date, result);
  }

  Future<void> viewNotes() async {
    final dates = g.sleepNotes.keys.toList()..sort((a, b) => b.compareTo(a));
    final date = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: heading('Sleep journal'),
          ),
          for (final key in dates)
            ListTile(
              title: Text(
                MaterialLocalizations.of(sheet)
                    .formatMediumDate(DateTime.parse(key)),
              ),
              subtitle: Text(
                g.sleepNotes[key],
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(sheet, key),
            ),
        ],
      ),
    );
    if (date != null && mounted) await editNote(date);
  }

  Widget stats() {
    final date = DateTime.parse(g.today);
    final mon = DateTime(date.year, date.month, date.day - date.weekday + 1);
    final weekly = List.generate(
      7,
      (i) => DateTime(mon.year, mon.month, mon.day + i),
    );
    String key(DateTime t) => t.toIso8601String().substring(0, 10);
    final water = weekly.fold<int>(
      0,
      (n, d) => n + (g.days[key(d)]?[0] as int? ?? 0),
    );
    List<dynamic> logs(String k) => g.breaks
        .where(
          (b) =>
              dayKey(DateTime.fromMillisecondsSinceEpoch(b['at'] * 1000)) == k,
        )
        .toList();
    final all = weekly.expand((d) => logs(key(d))).toList();

    final values = [
      ('$water glasses', 'HP · Water'),
      ('${g.xp}', 'XP · Total'),
      (
        '${all.where((b) => b['onTime'] == true).length}/${all.length}',
        'BREAKS · On time',
      ),
      (
        clock(
          g.weeklyPlay(
            DateTime(mon.year, mon.month, mon.day, 6).millisecondsSinceEpoch ~/
                1000,
          ),
          hours: true,
        ),
        'PLAYTIME',
      ),
    ];
    return stack([
      heading('Analytics'),
      text(
        'Week of ${MaterialLocalizations.of(context).formatMediumDate(mon)}',
        color: muted,
      ),
      box(
        stack([
          text('Sleep journal', size: 22, weight: FontWeight.bold),
          text(
            g.sleepNotes[g.calendarDay] ?? 'How did you sleep last night?',
            color: muted,
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => editNote(g.calendarDay),
                child: Text(
                  g.sleepNotes.containsKey(g.calendarDay)
                      ? 'Edit today’s note'
                      : 'Write a note',
                ),
              ),
              if (g.sleepNotes.isNotEmpty)
                TextButton(
                  onPressed: viewNotes,
                  child: const Text('Past notes'),
                ),
            ],
          ),
        ]),
      ),
      LayoutBuilder(
        builder: (_, c) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in values)
              SizedBox(
                width: (c.maxWidth - 8) / 2,
                child: box(
                  stack([
                    text(v.$2, size: 13, color: violet),
                    text(v.$1, size: 20, weight: FontWeight.bold),
                  ]),
                ),
              ),
          ],
        ),
      ),
      box(
        stack([
          text('Breaks on time'),
          for (final d in weekly)
            Row(
              children: [
                SizedBox(
                  width: 38,
                  child: text(
                    [
                      'Mon',
                      'Tue',
                      'Wed',
                      'Thu',
                      'Fri',
                      'Sat',
                      'Sun',
                    ][d.weekday - 1],
                    size: 13,
                  ),
                ),
                Expanded(
                  child: bar(
                    logs(key(d)).isEmpty
                        ? 0
                        : logs(key(d))
                                  .where((b) => b['onTime'] == true)
                                  .length /
                              logs(key(d)).length,
                    key(d) == g.today ? cyan : violet,
                  ),
                ),
                const SizedBox(width: 8),
                text(
                  '${logs(key(d)).where((b) => b['onTime'] == true).length}/${logs(key(d)).length}',
                  size: 13,
                ),
              ],
            ),
        ]),
      ),
      text('Achievements', size: 22),
      for (final a in [
        (
          'No tilt',
          g.streak(
            (k) =>
                logs(k).isNotEmpty && logs(k).every((b) => b['onTime'] == true),
          ),
          7,
        ),
        ('Hydro raid', g.streak((k) => (g.days[k]?[0] ?? 0) >= g.goal), 5),
      ])
        box(text('${a.$1}   ·   ${math.min(a.$2, a.$3)}/${a.$3} days')),
    ]);
  }
}

class Press extends StatefulWidget {
  const Press({super.key, required this.child});
  final Widget child;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => setState(() => down = true),
    onPointerUp: (_) => setState(() => down = false),
    onPointerCancel: (_) => setState(() => down = false),
    child: AnimatedScale(
      scale: down && !MediaQuery.disableAnimationsOf(context) ? .97 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: widget.child,
    ),
  );
}

class GridBackdrop extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..strokeWidth = .5
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x447e76dd), Colors.transparent],
      ).createShader(Rect.fromLTWH(0, 0, size.width, 280));
    for (double x = 0; x < size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, 280), p);
    }
    for (double y = 0; y < 280; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(GridBackdrop oldDelegate) => false;
}
