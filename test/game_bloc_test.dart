import 'package:flutter_test/flutter_test.dart';
import 'package:ibsafkmode/game.dart';
import 'package:ibsafkmode/game_bloc.dart';

void main() {
  test(
    'Queued updates preserve earlier snapshots and persist in order',
    () async {
      final saved = <Game>[];
      final bloc = GameBloc(
        Game({}),
        persist: saved.add,
        speak: (_) {},
        feedback: () {},
      );
      bloc.start();
      bloc.addQuest('Take a walk', 2);
      bloc.tapQuest(5);
      bloc.setNote('2026-12-11', 'Rested');
      bloc.recordGame('Celeste', 20, DateTime(2026, 12, 11));
      bloc.tick();
      await bloc.close();
      expect(saved.length, 5);
      expect(saved.first.customQuests, isEmpty);
      expect(saved[1].q[5], 0);
      expect(bloc.state.q[5], 1);
      expect(bloc.state.sleepNotes['2026-12-11'], 'Rested');
    },
  );

  test('Repeated ticks finish warm-up and trigger a due break once', () async {
    final game = Game({})..start();
    game.data.addAll({'next': 0, 'warmEnd': game.now - 1});
    final saved = <Game>[];
    final spoken = <Game>[];
    final bloc = GameBloc(
      game,
      persist: saved.add,
      speak: spoken.add,
      feedback: () {},
    );
    bloc.tick();
    bloc.tick();
    await bloc.close();
    expect(saved.length, 1);
    expect(spoken.length, 1);
    expect(bloc.state.xp, 30);
    expect(bloc.state.breaking, isTrue);
  });
}
