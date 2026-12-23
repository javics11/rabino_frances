import 'package:flutter/material.dart';

import '../models/game.dart';
import '../models/game_state.dart';
import '../presentation/player_seat.dart';

class ScoreboardPanel extends StatelessWidget {
  final Game game;
  final bool showTitle;

  const ScoreboardPanel({super.key, required this.game, this.showTitle = true});

  List<int> _displayOrder() {
    final result = <int>[];
    for (final seat in const [PlayerSeat.right, PlayerSeat.top, PlayerSeat.left, PlayerSeat.bottom]) {
      for (var index = 0; index < game.players.length; index++) {
        if (seatForPlayer(playerCount: game.players.length, playerIndex: index) == seat) result.add(index);
      }
    }
    return result;
  }

  Widget _numberCell(String value, double width, {required bool last}) => SizedBox(
        width: width,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(border: Border(right: last ? BorderSide.none : const BorderSide(color: Colors.black26))),
          child: Text(value, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
        ),
      );

  Widget _table(List<int> order, BoxConstraints constraints) {
    final columnWidth = ((constraints.maxWidth - 2) / (order.length * 2))
        .clamp(28.0, 78.0).toDouble();
    final contentWidth = order.length * 2 * columnWidth;
    final rows = <Widget>[
      Container(
        width: contentWidth,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.black54))),
        child: Row(children: [
          for (var position = 0; position < order.length; position++)
            Container(
              width: columnWidth * 2,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(border: Border(right: position == order.length - 1 ? BorderSide.none : const BorderSide(color: Colors.black26))),
              child: Text(
                game.players[order[position]].name,
                textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
        ]),
      ),
    ];
    for (final result in game.matchHistory) {
      rows.add(Container(
        key: ValueKey('scoreboard-round-${result.matchNumber}'), width: contentWidth,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.black26))),
        child: Row(children: [
          for (var position = 0; position < order.length; position++) ...[
            _numberCell(result.penaltyPoints[order[position]]?.toString() ?? '—', columnWidth, last: false),
            _numberCell(result.accumulatedPoints[order[position]]?.toString() ?? '—', columnWidth, last: position == order.length - 1),
          ],
        ]),
      ));
    }
    return Container(
      key: const ValueKey('scoreboard-table'),
      width: contentWidth + 2,
      decoration: BoxDecoration(border: Border.all(color: Colors.black54)),
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = _displayOrder();
    return LayoutBuilder(builder: (context, constraints) {
      final content = Column(mainAxisSize: MainAxisSize.min, children: [
        if (showTitle) const Text('Puntuaciones', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        if (showTitle) const SizedBox(height: 8),
        if (game.matchHistory.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: Text('Aún no hay rondas terminadas.', key: ValueKey('scoreboard-empty'), textAlign: TextAlign.center))
        else
          _table(order, constraints),
        if (game.players.length > 2) ...[
          const SizedBox(height: 8),
          const Text('Reenganches', style: TextStyle(fontWeight: FontWeight.bold)),
          if (game.rejoiningHistory.isEmpty)
            const Text('No ha habido reenganches.', key: ValueKey('scoreboard-no-rejoinings'))
          else
            for (final event in game.rejoiningHistory)
              Text('Ronda ${event.matchNumber}: ${game.players[event.playerIndex].name} se reengancha con ${event.adjustedScore} puntos.', key: ValueKey('scoreboard-rejoining-section-${event.eventId}'), textAlign: TextAlign.center),
        ],
        if (game.phase == GamePhase.gameFinished) ...[
          const SizedBox(height: 8),
          Text(game.winnerIndex != null && game.winnerIndex! < game.players.length ? 'Ganador: ${game.players[game.winnerIndex!].name}' : 'Partida terminada sin ganador.', key: const ValueKey('scoreboard-winner'), style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ]);
      return content;
    });
  }
}

class ScoreboardScreen extends StatelessWidget {
  final Game game;
  const ScoreboardScreen({super.key, required this.game});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Tabla de puntuaciones')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(child: ScoreboardPanel(game: game)),
          ),
        ),
      );
}
