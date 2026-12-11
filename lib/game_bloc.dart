import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'game.dart';

sealed class GameEvent {}

final class _Update extends GameEvent {
  _Update(this.apply);
  final void Function(Game) apply;
}

final class _Tick extends GameEvent {}

class GameBloc extends Bloc<GameEvent, Game> {
  GameBloc(
    super.initial, {
    required this.persist,
    required this.speak,
    required this.feedback,
  }) : _day = initial.today {
    on<GameEvent>((event, emit) {
      final current = state;
      if (event is _Tick) {
        final due =
            current.ready &&
            current.running &&
            current.left <= 0 &&
            !current.deferred &&
            !_dismissed &&
            !current.breaking;
        final warmDone =
            current.data['warmEnd'] != null && current.warmLeft == 0;
        if (!due && !warmDone && _day == current.today) {
          emit(Game(current.data));
          return;
        }
        final next = _copy();
        _day = next.today;
        next.finishWarm();
        if (due) {
          next.beginBreak();
          if (next.flag('voice', true)) speak(next);
        }
        emit(next);
        persist(next);
      } else if (event is _Update) {
        final next = _copy();
        event.apply(next);
        emit(next);
        persist(next);
      }
    });
  }

  final void Function(Game) persist;
  final void Function(Game) speak;
  final void Function() feedback;
  bool _dismissed = false;
  String _day;

  Game _copy() => Game(jsonDecode(jsonEncode(state.data)));
  void _update(void Function(Game) apply) => add(_Update(apply));
  void tick() => add(_Tick());
  void start() => _update((g) => g.start());
  void toggleSession() => _update((g) => g.running ? g.pause() : g.resume());
  void endSession() => _update((g) {
    g.pause();
    g.data['elapsed'] = 0;
    g.data['next'] = g.interval;
    g.data.remove('match');
    _dismissed = false;
  });
  void mode(int value) => _update((g) {
    _dismissed = false;
    g.setMode(value);
  });
  void platform(String name, bool enabled) => _update((g) {
    final values = Set<String>.from(g.data['platforms'] ?? ['PC']);
    enabled ? values.add(name) : values.remove(name);
    g.data['platforms'] = values.toList();
  });
  void adjustGoal(int delta) =>
      _update((g) => g.data['goal'] = (g.goal + delta).clamp(4, 14));
  void mate(String name) => _update((g) => g.data['mate'] = name);
  void preference(String key, bool value) =>
      _update((g) => g.data[key] = value);
  void beginBreak() => _update((g) => g.beginBreak());
  void closeBreak({bool snooze = false}) => _update((g) {
    if (!g.breaking) return;
    _dismissed = !snooze;
    g.leaveBreak(snooze: snooze);
  });
  void breakTask(int index, bool value) => _update((g) {
    if (g.breaking) g.rest['tasks'][index] = value;
  });
  void advanceBreak() => _update((g) {
    if (!g.breaking) return;
    if (g.restLeft == 0) {
      _dismissed = false;
      g.leaveBreak(finish: true);
      feedback();
    } else {
      g.toggleRest();
    }
  });
  void selectRoutine(int index) => _update((g) {
    g.data.remove('warmEnd');
    g.data['routine'] = index;
  });
  void toggleRoutine() => _update((g) {
    if (g.data['warmEnd'] != null) {
      g.data.remove('warmEnd');
    } else {
      g.data['warmEnd'] = g.now + durations[g.routine];
    }
  });
  void tapQuest(int index) => _update((g) {
    if (g.logQuest(index)) feedback();
  });
  void addQuest(String name, int goal) =>
      _update((g) => g.addQuest(name, goal));
  void recordGame(String name, int minutes, DateTime date) =>
      _update((g) => g.recordGame(name, minutes, date));
  void addQuestPhoto(int index, String file) => _update((g) {
    final byQuest = g.data.putIfAbsent(
      'questPhotos',
      () => <String, dynamic>{},
    );
    (byQuest.putIfAbsent(index.toString(), () => []) as List).add(file);
  });

  // New sessions are prepended, so the position from the oldest end stays stable.
  void addSessionPhoto(int ordinal, String file) => _update((g) {
    final entries = g.gameLog;
    final entry = entries[entries.length - 1 - ordinal];
    (entry.putIfAbsent('photos', () => []) as List).add(file);
  });

  void setNote(String date, String note) =>
      _update((g) => g.setNote(date, note));
  void consume(List<dynamic> actions) {
    if (actions.isEmpty) return;
    _update((g) {
      if (!g.ready) return;
      for (final action in actions) {
        if (action == 'break') g.beginBreak();
        if (action == 'water' && g.q[0] < g.goal) g.logQuest(0, undo: false);
      }
    });
  }
}
