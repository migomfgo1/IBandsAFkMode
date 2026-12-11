import 'dart:math' as math;

const modes = ['Casual', 'Ranked', 'Marathon'];
const intervals = [3600, 2700, 1800];
const names = [
  'Hydro quest',
  '20-20-20 rule',
  'Wrist check',
  'Posture check',
  'Stand up and stretch',
];
const rewards = [80, 60, 40, 30, 100];
const routines = ['Wrists', 'Neck & shoulders', 'Eyes', 'Back'];
const durations = [60, 90, 20, 120];
const steps = [
  [
    'Open your hands and relax your fingers.',
    'Slowly circle your wrists in both directions.',
    'Rest your palms and release any tension.',
  ],
  [
    'Lower your shoulders.',
    'Gently turn your head to each side.',
    'Bring your shoulder blades together, then relax.',
  ],
  [
    'Look away from the screen.',
    'Find an object about 20 feet away.',
    'Rest your gaze there and blink naturally.',
  ],
  [
    'Stand up and reach overhead.',
    'Gently lean to each side.',
    'Walk a few steps and relax your shoulders.',
  ],
];
String dayKey(DateTime t) => DateTime(
  t.year,
  t.month,
  t.day - (t.hour < 6 ? 1 : 0),
).toIso8601String().substring(0, 10);
String clock(int seconds, {bool hours = false}) {
  final t = math.max(0, seconds);
  String two(int v) => v.toString().padLeft(2, '0');
  return hours
      ? '${two(t ~/ 3600)}:${two(t ~/ 60 % 60)}:${two(t % 60)}'
      : '${two(t ~/ 60)}:${two(t % 60)}';
}

typedef Data = Map<String, dynamic>;

class Game {
  Game(this.data);
  String get calendarDay => DateTime.now().toIso8601String().substring(0, 10);
  Data get sleepNotes =>
      data.putIfAbsent('sleepNotes', () => <String, dynamic>{});
  void setNote(String date, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      sleepNotes.remove(date);
    } else {
      sleepNotes[date] = trimmed;
    }
  }

  bool migrateProfile() {
    if (data['journalVersion'] == 1) return false;
    data.remove('sleep');
    data.remove('health');
    // Keep earned XP and historical streaks. Today's replacement quest starts fresh.
    if (days[today] != null) counts(today)[4] = 0;
    data['journalVersion'] = 1;
    return true;
  }

  final Data data;
  bool get ready => data['ready'] == true;
  String get mate => data['mate'] ?? 'Nova';
  String get asset => mate.toLowerCase();
  int get mode => data['mode'] ?? 1;
  int get interval => intervals[mode];
  int get goal => data['goal'] ?? 8;
  int get xp => data['xp'] ?? 0;
  bool flag(String k, [bool initial = false]) => data[k] ?? initial;
  int get now => DateTime.now().millisecondsSinceEpoch ~/ 1000;
  List<Data> get customQuests =>
      (data.putIfAbsent('customQuests', () => []) as List).cast<Data>();
  int get questCount => names.length + customQuests.length;
  String questName(int i) =>
      i < names.length ? names[i] : customQuests[i - names.length]['name'];
  int reward(int i) => i < rewards.length ? rewards[i] : 50;
  int target(int i) => i < names.length
      ? [goal, 6, 1, 1, 1][i]
      : customQuests[i - names.length]['target'];
  bool addQuest(String name, int targetCount) {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 60 ||
        targetCount < 1 ||
        targetCount > 99) {
      return false;
    }
    customQuests.add({'name': trimmed, 'target': targetCount, 'since': today});
    return true;
  }

  int questCountOn(String day) =>
      names.length +
      customQuests
          .where((q) => (q['since'] as String).compareTo(day) <= 0)
          .length;
  Data get days => data.putIfAbsent('days', () => <String, dynamic>{});
  List<dynamic> counts(String day) {
    final list = days.putIfAbsent(day, () => <int>[]) as List;
    while (list.length < questCount) {
      list.add(0);
    }
    return list;
  }

  String get today => dayKey(DateTime.now());
  List<dynamic> get q => counts(today);
  int completed(String day) {
    final list = days[day] as List?;
    if (list == null) return 0;
    int total = 0;
    for (int i = 0; i < math.min(questCount, list.length); i++) {
      if (i >= names.length &&
          (customQuests[i - names.length]['since'] as String).compareTo(day) >
              0) {
        continue;
      }
      if (list[i] >= target(i)) total++;
    }
    return total;
  }

  int streak(bool Function(String) done) {
    var d = DateTime.parse(today);
    String key() => d.toIso8601String().substring(0, 10);
    void previous() {
      d = DateTime(d.year, d.month, d.day - 1);
    }

    if (!done(key())) previous();
    int n = 0;
    while (done(key())) {
      n++;
      previous();
    }
    return n;
  }

  bool logQuest(int i, {bool undo = true}) {
    if (q[i] >= target(i)) {
      if (undo) {
        q[i] = 0;
        data['xp'] = math.max(0, xp - reward(i));
      }
      return false;
    }
    q[i]++;
    if (q[i] == target(i)) {
      data['xp'] = xp + reward(i);
      return true;
    }
    return false;
  }

  List<Data> get gameLog =>
      (data.putIfAbsent('gameLog', () => []) as List).cast<Data>();
  void recordGame(String title, int minutes, DateTime played) {
    gameLog.insert(0, {
      'title': title.trim(),
      'minutes': minutes,
      'date': played.toIso8601String().substring(0, 10),
    });
  }

  String playDuration(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final rest = minutes % 60;
    return rest == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${rest}m';
  }

  List<dynamic> get sessions => data.putIfAbsent('sessions', () => []);
  bool get running => data['started'] != null;
  int get elapsed =>
      (data['elapsed'] as int? ?? 0) +
      (running ? math.max(0, now - (data['started'] as int)) : 0);
  int get left => (data['next'] as int? ?? interval) - elapsed;
  bool get deferred => mode == 1 && flag('quiet', true) && flag('match');
  void start() {
    data['ready'] = true;
    data['started'] = now;
    data['next'] = interval;
    data['elapsed'] = 0;
  }

  void pause() {
    if (!running) return;
    final start = data['started'];
    data['elapsed'] = elapsed;
    sessions.add([start, now]);
    data.remove('started');
  }

  void resume() {
    if (!running) data['started'] = now;
  }

  void setMode(int v) {
    data['next'] = elapsed + intervals[v];
    data['mode'] = v;
    data.remove('match');
  }

  List<dynamic> get breaks => data.putIfAbsent('breaks', () => []);
  bool get breaking => data['break'] != null;
  void beginBreak() {
    if (breaking) return;
    final resumeAfter = running;
    final onTime = left >= -60;
    pause();
    data['break'] = {
      'remaining': 60,
      'resume': resumeAfter,
      'onTime': onTime,
      'tasks': [false, false, false],
    };
  }

  Data get rest => data['break'];
  int get restLeft => rest['end'] == null
      ? rest['remaining']
      : math.max(0, (rest['end'] as int) - now);
  void toggleRest() {
    if (rest['end'] == null) {
      rest['end'] = now + restLeft;
    } else {
      rest['remaining'] = restLeft;
      rest.remove('end');
    }
  }

  void leaveBreak({bool finish = false, bool snooze = false}) {
    final b = rest;
    if (finish) {
      int bonus = 0;
      for (int i = 0; i < 3; i++) {
        if (b['tasks'][i]) bonus += [20, 20, 10][i];
      }
      data['xp'] = xp + 50 + bonus;
      breaks.add({'at': now, 'onTime': b['onTime']});
      if (b['tasks'][1]) logQuest(0, undo: false);
    }
    if (snooze) data['xp'] = math.max(0, xp - 10);
    if (finish || snooze) data['next'] = elapsed + (snooze ? 300 : interval);
    data.remove('break');
    if (b['resume']) resume();
  }

  int weeklyPlay(int from) {
    int total = 0;
    for (final span in [
      ...sessions,
      if (running) [data['started'], now],
    ]) {
      total += math.max(0, (span[1] as int) - math.max(from, span[0] as int));
    }
    return total;
  }

  int get routine => data['routine'] ?? 0;
  int get warmLeft => data['warmEnd'] == null
      ? durations[routine]
      : math.max(0, (data['warmEnd'] as int) - now);
  bool finishWarm() {
    if (data['warmEnd'] != null && warmLeft == 0) {
      data.remove('warmEnd');
      data['xp'] = xp + 30;
      return true;
    }
    return false;
  }
}
