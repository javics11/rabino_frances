import 'dart:math';

import '../models/game.dart';
import '../models/game_state.dart';

class AiService {
  final Game game;

  AiService({required this.game});

  void playTurn() {
    if (game.phase != GamePhase.playing) return;
    game.drawCard();

    if (game.currentPlayer.hand.isEmpty) {
      game.endTurn();
      return;
    }

    final random = Random();
    final index = random.nextInt(game.currentPlayer.hand.length);

    game.discardCard(index);
  }
}
