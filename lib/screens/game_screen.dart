import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../models/game.dart';
import '../models/game_state.dart';
import '../models/player.dart';
import '../models/meld.dart';
import '../models/card.dart';
import '../services/game_factory.dart';
import '../widgets/player_hand_widget.dart';
import '../widgets/meld_area_widget.dart';
import '../services/drag_drop_service.dart';
import '../services/game_service.dart';
import '../services/game_persistence.dart';
import '../services/ai_service.dart';
import '../rules/rabino_rules.dart';
import '../widgets/meld_orientation.dart';
import '../widgets/card_widget.dart';
import '../widgets/card_back_widget.dart';
import '../widgets/compact_ai_status.dart';
import '../widgets/card_geometry.dart';
import '../widgets/side_meld_stack_layout.dart';
import '../widgets/horizontal_meld_layout.dart';
import '../widgets/meld_display_projection.dart';
import '../widgets/hand_layout.dart';
import '../widgets/board_presentation_geometry.dart';
import '../presentation/multiplayer_board_geometry.dart';
import '../presentation/player_seat.dart';
import '../presentation/four_player_table_geometry.dart';
import '../services/player_name_settings.dart';
import 'dealer_selection_screen.dart';
import 'scoreboard_screen.dart';

const bool _logSaveStackTraces = bool.fromEnvironment(
  'LOG_SAVE_STACK_TRACES',
  defaultValue: false,
);
Color tableSurfaceColor() => Colors.green.shade200;

double _humanControlReserve({
  required double boardWidth,
  required int handLength,
  required CardGeometry geometry,
}) {
  final naturalHandWidth = HandLayout.fittedWidth(
    handLength,
    geometry,
    double.infinity,
  );

  bool fits(double controlWidth) {
    const gap = 8.0;
    final handRight = boardWidth / 2 + naturalHandWidth / 2;
    return handRight + gap <= boardWidth - controlWidth;
  }

  if (fits(96.0)) return 96.0;
  if (fits(60.0)) return 60.0;
  return 40.0;
}

class GameScreen extends StatefulWidget {
  final Game game;
  final MeldOrientation initialMeldOrientation;
  final GamePersistence persistence;
  final PlayerNameSettingsPersistence playerNameSettings;
  final void Function(String message)? onPersistenceError;
  final Duration aiActionDuration;

  const GameScreen({
    super.key,
    required this.game,
    this.initialMeldOrientation = MeldOrientation.vertical,
    this.persistence = const SharedPreferencesGamePersistence(),
    this.playerNameSettings = const SharedPreferencesPlayerNameSettings(),
    this.onPersistenceError,
    this.aiActionDuration = aiActionAnimationDuration,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with TickerProviderStateMixin {
  final Set<int> selectedCardIndexes = {};

  late GameService gameService;
  late AiService aiService;
  final GlobalKey discardPileKey = GlobalKey();
  final GlobalKey drawPileKey = GlobalKey();
  Future<void> _pendingSave = Future<void>.value();
  bool _isReplacingRoute = false;
  bool _isReplacingGame = false;
  bool _isConfirmingNewGame = false;
  bool _isLeaving = false;
  bool _allowPop = false;
  bool _showOpponentCards = false;
  bool _isAiSequenceRunning = false;
  final Set<int> _animatingCardIds = <int>{};
  CardModel? _preservedDiscardDuringAiDiscard;
  bool _hideDiscardDuringAiPickup = false;
  final Map<int, GlobalKey> _opponentHandAreaKeys = <int, GlobalKey>{};
  final Map<int, Map<int, GlobalKey>> _handCardKeysByOwner =
      <int, Map<int, GlobalKey>>{};
  AnimationController? _aiActionController;
  OverlayEntry? _aiMovementEntry;
  List<_AiCardMovement> _activeAiMovements = const [];

  final GlobalKey aiMeldAreaKey = GlobalKey();
  final GlobalKey playerMeldAreaKey = GlobalKey();
  final List<GlobalKey> playerMeldKeys = [];
  final List<List<GlobalKey>> playerMeldCardKeys = [];
  final Map<int, GlobalKey> _meldAreaKeysByOwner = {};
  final Map<int, List<GlobalKey>> _meldKeysByOwner = {};
  final Map<int, List<List<GlobalKey>>> _meldCardKeysByOwner = {};
  int? hoveredMeldIndex;
  int? hoveredMeldOwnerIndex;
  bool? hoveredMeldBefore;
  int? newMeldInsertionIndex;
  int? newMeldInsertionRow;
  List<int>? _activeDragHandIndexes;
  late MeldOrientation meldOrientation;
  int _aiGeneration = 0;
  Timer? _aiTimer;
  int? _scoreboardPresentedMatch;
  bool _scoreboardOverlayVisible = false;
  bool _rejoiningDecisionBusy = false;

  @override
  void dispose() {
    _aiGeneration++;
    _aiTimer?.cancel();
    _cancelAiAnimation();
    super.dispose();
  }

  GlobalKey _opponentHandAreaKeyFor(int ownerIndex) =>
      _opponentHandAreaKeys.putIfAbsent(ownerIndex, GlobalKey.new);

  GlobalKey _handCardKeyFor(int ownerIndex, int cardId) =>
      _handCardKeysByOwner
          .putIfAbsent(ownerIndex, () => <int, GlobalKey>{})
          .putIfAbsent(cardId, GlobalKey.new);

  Map<int, GlobalKey> _handCardKeysFor(int ownerIndex) =>
      _handCardKeysByOwner.putIfAbsent(ownerIndex, () => <int, GlobalKey>{});

  @override
  void initState() {
    super.initState();

    meldOrientation = widget.initialMeldOrientation;

    gameService = GameService(
      game: widget.game,
      onChanged: _persistGame,
    );

    aiService = AiService(game: widget.game);
    if (widget.game.phase == GamePhase.matchFinished) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _isLeaving ||
            _isReplacingGame ||
            widget.game.phase != GamePhase.matchFinished) {
          return;
        }
        var resolved = false;
        setState(() {
          resolved = gameService.resolveCompletedMatch();
        });
        if (resolved &&
            (widget.game.phase == GamePhase.readyForNextMatch ||
                widget.game.phase == GamePhase.gameFinished)) {
          _showScoreboard(automatic: true);
        }
      });
    } else if (widget.game.phase == GamePhase.readyForNextMatch ||
        widget.game.phase == GamePhase.gameFinished) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showScoreboard());
    }
    if (widget.game.phase == GamePhase.playing &&
        widget.game.currentPlayerIndex != 0) {
      _playAiTurn();
    }
  }

  void _showScoreboard({bool automatic = false}) {
    if (!mounted || _isLeaving || _isReplacingGame) return;
    if (automatic && _scoreboardPresentedMatch == widget.game.matchNumber) return;
    if (automatic || widget.game.phase == GamePhase.matchFinished) {
      _scoreboardPresentedMatch = widget.game.matchNumber;
    }
    setState(() => _scoreboardOverlayVisible = true);
  }

  void _closeScoreboard() {
    if (mounted && !_isLeaving && !_isReplacingGame) {
      setState(() => _scoreboardOverlayVisible = false);
    }
  }

  void _toggleMeldOrientation() {
    if (_isLeaving || _isReplacingGame) return;
    setState(() {
      meldOrientation = meldOrientation == MeldOrientation.vertical
          ? MeldOrientation.horizontal
          : MeldOrientation.vertical;
      hoveredMeldIndex = null;
      hoveredMeldOwnerIndex = null;
      hoveredMeldBefore = null;
      newMeldInsertionIndex = null;
      newMeldInsertionRow = null;
      _activeDragHandIndexes = null;
    });
  }

  Future<bool> _persistGame({bool allowWhileLeaving = false}) {
    if (_isReplacingGame || (_isLeaving && !allowWhileLeaving)) {
      return Future<bool>.value(false);
    }
    final snapshot = widget.game.deepCopy();
    final save = _pendingSave.then((_) async {
      try {
        await widget.persistence.saveGame(snapshot);
        return true;
      } catch (error, stackTrace) {
        final message = _logSaveStackTraces
            ? 'Failed to save game: $error\n$stackTrace'
            : 'Failed to save game: $error';
        if (widget.onPersistenceError case final onError?) {
          onError(message);
        } else {
          debugPrint(message);
        }
        return false;
      }
    });
    _pendingSave = save.then((_) {});
    return save;
  }

  void _sortByRank() {
    _sortHandPreservingSelection(gameService.sortCurrentPlayerByRank);
  }

  void _sortBySuit() {
    _sortHandPreservingSelection(gameService.sortCurrentPlayerBySuit);
  }

  void _sortHandPreservingSelection(void Function() sortHand) {
    if (_isLeaving || _isReplacingGame) return;
    final selectedCardIds = selectedCardIndexes
        .where(
          (index) =>
              index >= 0 && index < widget.game.currentPlayer.hand.length,
        )
        .map((index) => widget.game.currentPlayer.hand[index].id)
        .toSet();

    setState(() {
      sortHand();
      selectedCardIndexes
        ..clear()
        ..addAll(
          widget.game.currentPlayer.hand.asMap().entries
              .where((entry) => selectedCardIds.contains(entry.value.id))
              .map((entry) => entry.key),
        );
    });
  }

  Future<void> _returnToMenuAfterMatch() async {
    await _leaveToMenu();
  }

  Future<void> _leaveToMenu() async {
    if (_isLeaving || _isReplacingGame) return;
    _isLeaving = true;
    _aiGeneration++;
    _aiTimer?.cancel();
    _aiTimer = null;
    _cancelAiAnimation();
    final navigator = Navigator.of(context);
    if (mounted) setState(() {});
    final saved = await _persistGame(allowWhileLeaving: true);
    if (!saved) {
      _isLeaving = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la partida.')),
        );
        setState(() {});
        if (widget.game.phase == GamePhase.playing &&
            widget.game.currentPlayerIndex != 0) {
          _playAiTurn();
        }
      }
      return;
    }
    if (!mounted) return;
    _allowPop = true;
    navigator.pop();
  }

  void _continueFromScoreboard() {
    if (_isLeaving || _isReplacingGame || _rejoiningDecisionBusy) return;
    _aiGeneration++;
    _aiTimer?.cancel();
    setState(() {
      if (widget.game.phase == GamePhase.matchFinished) {
        gameService.resolveCompletedMatch();
      }
      if (widget.game.phase == GamePhase.readyForNextMatch) {
        gameService.startNextMatch();
      }
      _scoreboardOverlayVisible = widget.game.phase == GamePhase.gameFinished;
    });
    if (widget.game.phase == GamePhase.playing &&
        widget.game.currentPlayerIndex != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _playAiTurn());
    }
  }

  Widget _buildScoreboardOverlay() => Positioned.fill(
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Card(
              margin: const EdgeInsets.all(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.game.phase == GamePhase.gameFinished
                            ? '¡Partida terminada!'
                            : (widget.game.phase == GamePhase.matchFinished ||
                                widget.game.phase == GamePhase.readyForNextMatch)
                                ? '¡Ronda terminada!'
                                : 'Puntuaciones',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      if ((widget.game.phase == GamePhase.matchFinished ||
                              widget.game.phase == GamePhase.readyForNextMatch) &&
                          widget.game.matchHistory.isNotEmpty)
                        Text(
                          widget.game.matchHistory.last.closingPlayerIndex == 0
                              ? '¡Has cerrado la ronda!'
                              : '${widget.game.players[widget.game.matchHistory.last.closingPlayerIndex].name} ha cerrado la ronda.',
                          textAlign: TextAlign.center,
                        ),
                      if ((widget.game.phase == GamePhase.matchFinished ||
                              widget.game.phase == GamePhase.readyForNextMatch) &&
                          widget.game.matchHistory.isNotEmpty)
                        const SizedBox(height: 8),
                      Flexible(child: ScoreboardPanel(game: widget.game, showTitle: false)),
                      const SizedBox(height: 8),
                      if (widget.game.phase == GamePhase.matchFinished ||
                          widget.game.phase == GamePhase.readyForNextMatch)
                        ElevatedButton(
                          key: const ValueKey('scoreboard-next-match-button'),
                          onPressed: _continueFromScoreboard,
                          child: const Text('Siguiente ronda'),
                        )
                      else if (widget.game.phase == GamePhase.gameFinished)
                        TextButton(
                          key: const ValueKey('scoreboard-finished-menu-button'),
                          onPressed: _returnToMenuAfterMatch,
                          child: const Text('Volver al menú'),
                        )
                      else
                        TextButton(
                          key: const ValueKey('scoreboard-close-button'),
                          onPressed: _closeScoreboard,
                          child: const Text('Cerrar'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  /* Widget _removedReadyForNextMatchOverlay() => Positioned.fill(
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('¡Ronda terminada!',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    const Text('Todo listo para comenzar la siguiente ronda.',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      key: const ValueKey('next-match-button'),
                      onPressed: _startNextMatch,
                      child: const Text('Siguiente ronda'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ); */

  /* Widget _removedGameFinishedOverlay() => Positioned.fill(
        child: ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('¡Partida terminada!',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Text(widget.game.winnerIndex != null &&
                            widget.game.winnerIndex! < widget.game.players.length
                        ? 'Ganador: ${widget.game.players[widget.game.winnerIndex!].name}'
                        : 'Partida terminada sin ganador.'),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      key: const ValueKey('finished-scoreboard-button'),
                    onPressed: () => _showScoreboard(),
                      child: const Text('Ver puntuaciones'),
                    ),
                    TextButton(
                      key: const ValueKey('finished-menu-button'),
                      onPressed: _returnToMenuAfterMatch,
                      child: const Text('Volver al menú'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ); */

  /* Widget _buildMatchFinishedOverlay() {
    final result = widget.game.matchHistory.isEmpty
        ? null
        : widget.game.matchHistory.last;
    final closingPlayer = result == null
        ? widget.game.currentPlayer
        : widget.game.players[result.closingPlayerIndex];
    final humanClosed = result?.closingPlayerIndex == 0;

    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '¡Ronda terminada!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    humanClosed
                        ? '¡Has cerrado la ronda!'
                        : '${closingPlayer.name} ha cerrado la ronda.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    key: const ValueKey('match-finished-continue-button'),
                    onPressed: _resolveCompletedMatch,
                    child: const Text('Continuar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  } */

  void _resolveHumanRejoining(bool accept) {
    if (_isLeaving ||
        _isReplacingGame ||
        _rejoiningDecisionBusy ||
        widget.game.phase != GamePhase.awaitingRejoinDecision) {
      return;
    }
    setState(() {
      _rejoiningDecisionBusy = true;
      final resolved = gameService.resolveHumanRejoining(accept);
      if (resolved && widget.game.phase == GamePhase.readyForNextMatch) {
        gameService.startNextMatch();
      }
      _scoreboardOverlayVisible = widget.game.phase == GamePhase.gameFinished;
      // The model transition is synchronous. Keep the guard active while it
      // runs, then make a later rejoining phase interactive again.
      _rejoiningDecisionBusy = false;
    });
    if (widget.game.phase == GamePhase.playing &&
        widget.game.currentPlayerIndex != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _playAiTurn());
    }
  }

  Widget _buildHumanRejoiningOverlay() {
    final player = widget.game.players.first;
    final adjustedScore = widget.game.humanRejoiningScore;
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black54,
        child: Center(
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '\u00bfQuieres reengancharte?',
                          key: ValueKey('human-rejoining-title'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Has superado los 150 puntos. Puedes reengancharte '
                          'con la puntuaci\u00f3n del jugador que tenga m\u00e1s puntos '
                          'entre los que siguen dentro del l\u00edmite.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Tu puntuaci\u00f3n actual: '
                          '${player.accumulatedPoints} puntos',
                          textAlign: TextAlign.center,
                        ),
                        Text(
                          'Puntuaci\u00f3n al reengancharte: '
                          '${adjustedScore ?? '\u2014'} puntos',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        OverflowBar(
                          alignment: MainAxisAlignment.center,
                          spacing: 12,
                          overflowAlignment: OverflowBarAlignment.center,
                          overflowSpacing: 8,
                          children: [
                            ElevatedButton(
                              key: const ValueKey('accept-human-rejoining'),
                              onPressed: _rejoiningDecisionBusy
                                  ? null
                                  : () => _resolveHumanRejoining(true),
                              child: const Text('S\u00ed'),
                            ),
                            OutlinedButton(
                              key: const ValueKey('decline-human-rejoining'),
                              onPressed: _rejoiningDecisionBusy
                                  ? null
                                  : () => _resolveHumanRejoining(false),
                              child: const Text('No'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _newGame() async {
    if (_isLeaving || _isReplacingGame) return;
    setState(() => _isReplacingGame = true);
    _aiGeneration++;
    _aiTimer?.cancel();
    _aiTimer = null;
    _cancelAiAnimation();
    try {
      await _pendingSave;
      if (!mounted) return;
      final names = await widget.playerNameSettings.load();
      if (!mounted) return;
      final newGame = GameFactory.createDealerSelectionGame(
        playerCount: widget.game.players.length,
        names: names,
      );
      await widget.persistence.saveGame(newGame);
      if (!mounted) return;

      _isReplacingRoute = true;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => DealerSelectionScreen(
            game: newGame,
            persistence: widget.persistence,
            initialMeldOrientation: meldOrientation,
            playerNameSettings: widget.playerNameSettings,
          ),
        ),
      );
    } catch (error, stackTrace) {
      _isReplacingGame = false;
      _isReplacingRoute = false;
      final message = _logSaveStackTraces
          ? 'Failed to replace game: $error\n$stackTrace'
          : 'Failed to replace game: $error';
      if (widget.onPersistenceError case final onError?) {
        onError(message);
      } else {
        debugPrint(message);
      }
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo iniciar una nueva partida.')),
        );
        if (widget.game.phase == GamePhase.playing &&
            widget.game.currentPlayerIndex != 0) {
          _playAiTurn();
        }
      }
    }
  }

  Future<void> _confirmNewGame() async {
    if (_isLeaving || _isConfirmingNewGame || _isReplacingGame) return;
    _isConfirmingNewGame = true;
    final pausePendingAiTurn = widget.game.phase == GamePhase.playing &&
        widget.game.currentPlayerIndex != 0;
    var resumePendingAiTurn = pausePendingAiTurn;
    if (pausePendingAiTurn) {
      _aiGeneration++;
      _aiTimer?.cancel();
      _aiTimer = null;
      _cancelAiAnimation();
      if (mounted) setState(() {});
    }
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (context) => AlertDialog(
          key: const ValueKey('confirm-new-game-dialog'),
          title: const Text('¿Empezar una nueva partida?'),
          content: const Text(
            'Si empiezas una nueva partida, perderás el progreso de la '
            'partida actual.',
          ),
          actions: [
            TextButton(
              key: const ValueKey('cancel-new-game-button'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const ValueKey('confirm-new-game-button'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Nueva partida'),
            ),
          ],
        ),
      );
      if (!mounted || _isLeaving) return;
      if (confirmed != true) return;
      resumePendingAiTurn = false;
      await _newGame();
    } finally {
      _isConfirmingNewGame = false;
      if (resumePendingAiTurn &&
          mounted &&
          !_isLeaving &&
          !_isReplacingGame &&
          widget.game.phase == GamePhase.playing &&
          widget.game.currentPlayerIndex != 0) {
        _playAiTurn();
      }
    }
  }

  Widget _buildOptionsMenu() {
    return PopupMenuButton<String>(
      key: const ValueKey('options-menu'),
      padding: EdgeInsets.zero,
      onSelected: (value) {
        if (value == 'scoreboard') _showScoreboard();
        if (value == 'new_game') _confirmNewGame();
        if (value == 'toggle_orientation') _toggleMeldOrientation();
        if (value == 'toggle_opponent_cards' && kDebugMode) {
          setState(() => _showOpponentCards = !_showOpponentCards);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'scoreboard',
          key: ValueKey('scoreboard-menu-item'),
          child: Text('Puntuaciones'),
        ),
        const PopupMenuItem(
          value: 'new_game',
          key: ValueKey('new-game-menu-item'),
          child: Text('Nueva partida'),
        ),
        PopupMenuItem(
          value: 'toggle_orientation',
          child: Text(
            meldOrientation == MeldOrientation.vertical
                ? 'Horizontal'
                : 'Vertical',
          ),
        ),
        if (kDebugMode)
          PopupMenuItem(
            value: 'toggle_opponent_cards',
            key: const ValueKey('toggle-opponent-cards-menu-item'),
            child: Text(
              _showOpponentCards
                  ? 'Ocultar cartas de los contrincantes'
                  : 'Mostrar cartas de los contrincantes',
            ),
          ),
      ],
    );
  }

  Widget _buildDebugOpponentHand(
    Player player,
    Rect region,
    String seat,
    int ownerIndex,
  ) {
    if (!kDebugMode || !_showOpponentCards || player.hand.isEmpty) {
      return Positioned.fromRect(
        rect: region,
        child: KeyedSubtree(
          key: _opponentHandAreaKeyFor(ownerIndex),
          child: const SizedBox.shrink(),
        ),
      );
    }
    final displayCards = _debugOpponentDisplayOrder(player.hand);
    final geometry = CardGeometry.fromWidth(
      (region.height / CardGeometry.cardAspectRatio)
          .clamp(1.0, 28.0)
          .toDouble(),
      allowBelowMinimum: true,
    );
    final handWidth = HandLayout.fittedWidth(
      player.hand.length,
      geometry,
      region.width,
    );
    final step = HandLayout.fittedSpacing(
      player.hand.length,
      geometry,
      region.width,
    );
    final left = ((region.width - handWidth) / 2)
        .clamp(0.0, double.infinity)
        .toDouble();
    return Positioned.fromRect(
      rect: region,
      child: KeyedSubtree(
        key: _opponentHandAreaKeyFor(ownerIndex),
        child: IgnorePointer(
          child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (var index = 0; index < displayCards.length; index++)
              Positioned(
                left: left + index * step,
                top: 0,
                child: Opacity(
                  opacity: _animatingCardIds.contains(displayCards[index].id)
                      ? 0
                      : 1,
                  child: KeyedSubtree(
                    key: _handCardKeyFor(ownerIndex, displayCards[index].id),
                    child: CardWidget(
                      key: ValueKey(
                        'debug-opponent-card-$seat-${displayCards[index].id}',
                      ),
                      card: displayCards[index],
                      selected: false,
                      geometry: geometry,
                    ),
                  ),
                ),
              ),
          ],
          ),
        ),
      ),
    );
  }

  List<CardModel> _debugOpponentDisplayOrder(List<CardModel> hand) {
    final displayCards = List<CardModel>.of(hand);
    int rankOrder(CardModel card) {
      if (card.isJoker) return 14;
      if (card.rank == 1) return 0;
      return card.rank ?? 0;
    }

    displayCards.sort((first, second) {
      var result = rankOrder(second).compareTo(rankOrder(first));
      if (result != 0) return result;
      result = (first.suit?.index ?? -1).compareTo(second.suit?.index ?? -1);
      if (result != 0) return result;
      result = first.deck.index.compareTo(second.deck.index);
      if (result != 0) return result;
      return first.id.compareTo(second.id);
    });
    return displayCards;
  }

  void _undo() {
    if (_isLeaving || _isReplacingGame) return;
    if (!gameService.undo()) return;
    _aiGeneration++;
    setState(() {
      selectedCardIndexes.clear();
      hoveredMeldIndex = null;
      hoveredMeldOwnerIndex = null;
      hoveredMeldBefore = null;
      newMeldInsertionIndex = null;
      newMeldInsertionRow = null;
    });
  }

  void _cancelOpening() {
    if (_isLeaving || _isReplacingGame) return;
    if (!gameService.cancelOpening()) return;
    setState(() {
      selectedCardIndexes.clear();
      hoveredMeldIndex = null;
      hoveredMeldOwnerIndex = null;
      hoveredMeldBefore = null;
      newMeldInsertionIndex = null;
      newMeldInsertionRow = null;
      _activeDragHandIndexes = null;
    });
  }

  void _updateHoveredMeld(Offset position) {
    if (_isLeaving || _isReplacingGame) return;
    final dropResult = _findTableDropTarget(position);

    int? newHoveredMeldIndex;
    int? newHoveredMeldOwnerIndex;
    bool? newHoveredMeldBefore;
    int? newMeldIndex;
    int? newMeldRow;

    if (dropResult.type == DropTargetType.existingMeld) {
      newHoveredMeldIndex = dropResult.meldIndex;
      newHoveredMeldOwnerIndex = dropResult.ownerPlayerIndex;
      final meldRect = DragDropService.getGlobalRect(
        _meldKeysForOwner(dropResult.ownerPlayerIndex ?? 0)
            [dropResult.meldIndex!],
      );
      final handIndexes = _activeDragHandIndexes ?? selectedCardIndexes.toList();
      final additionResult = handIndexes.isEmpty
          ? null
          : gameService.resolveTableMeldAddition(
              MeldTarget(
                ownerPlayerIndex: dropResult.ownerPlayerIndex ?? 0,
                meldIndex: dropResult.meldIndex!,
              ),
              handIndexes,
            );
      if (meldRect != null &&
          additionResult != null &&
          additionResult.isValid &&
          !additionResult.isUnique) {
        final ownerSeat = seatForPlayer(
          playerCount: widget.game.players.length,
          playerIndex: dropResult.ownerPlayerIndex ?? 0,
        );
        newHoveredMeldBefore = meldOrientation.isBefore(
          position,
          meldRect,
          rotationQuarterTurns: ownerSeat.meldQuarterTurns,
          reverseOrder: meldOrientation.reversesForSeat(ownerSeat),
        );
      }


    } else if (dropResult.type == DropTargetType.meldArea) {
      final target = _horizontalMeldInsertionTarget(position);
      newMeldIndex = target?.insertionIndex ?? _newMeldIndexForPosition(position);
      newMeldRow = target?.rowIndex;
    }

    if (hoveredMeldIndex != newHoveredMeldIndex ||
        hoveredMeldOwnerIndex != newHoveredMeldOwnerIndex ||
        hoveredMeldBefore != newHoveredMeldBefore ||
        newMeldInsertionIndex != newMeldIndex ||
        newMeldInsertionRow != newMeldRow) {
      setState(() {
        hoveredMeldIndex = newHoveredMeldIndex;
        hoveredMeldOwnerIndex = newHoveredMeldOwnerIndex;
        hoveredMeldBefore = newHoveredMeldBefore;
        newMeldInsertionIndex = newMeldIndex;
        newMeldInsertionRow = newMeldRow;
      });
    }
  }

  void _clearHoveredMeld() {
    if (_isLeaving || _isReplacingGame) return;
    if (hoveredMeldIndex != null ||
        hoveredMeldBefore != null ||
        newMeldInsertionIndex != null ||
        newMeldInsertionRow != null) {
      setState(() {
        hoveredMeldIndex = null;
        hoveredMeldOwnerIndex = null;
        hoveredMeldBefore = null;
        newMeldInsertionIndex = null;
        newMeldInsertionRow = null;
      });
    }
    _activeDragHandIndexes = null;
  }

  GlobalKey _areaKeyForOwner(int ownerIndex) =>
      _meldAreaKeysByOwner.putIfAbsent(
        ownerIndex,
        () => ownerIndex == 0
            ? playerMeldAreaKey
            : ownerIndex == 1
                ? aiMeldAreaKey
                : GlobalKey(),
      );

  List<GlobalKey> _meldKeysForOwner(int ownerIndex) =>
      _meldKeysByOwner.putIfAbsent(
        ownerIndex,
        () => ownerIndex == 0 ? playerMeldKeys : <GlobalKey>[],
      );

  List<List<GlobalKey>> _meldCardKeysForOwner(int ownerIndex) =>
      _meldCardKeysByOwner.putIfAbsent(
        ownerIndex,
        () => ownerIndex == 0 ? playerMeldCardKeys : <List<GlobalKey>>[],
      );

  void _syncMeldTargetKeys(int ownerIndex) {
    final melds = widget.game.players[ownerIndex].melds;
    final meldKeys = _meldKeysForOwner(ownerIndex);
    final cardKeys = _meldCardKeysForOwner(ownerIndex);
    while (meldKeys.length < melds.length) {
      meldKeys.add(GlobalKey());
    }
    while (meldKeys.length > melds.length) {
      meldKeys.removeLast();
    }
    while (cardKeys.length < melds.length) {
      cardKeys.add(<GlobalKey>[]);
    }
    while (cardKeys.length > melds.length) {
      cardKeys.removeLast();
    }
    for (var index = 0; index < melds.length; index++) {
      final keys = cardKeys[index];
      while (keys.length < melds[index].cards.length) {
        keys.add(GlobalKey());
      }
      while (keys.length > melds[index].cards.length) {
        keys.removeLast();
      }
    }
  }

  DropResult _findTableDropTarget(Offset position) {
    for (var ownerIndex = 0; ownerIndex < widget.game.players.length; ownerIndex++) {
      final ownerSeat = seatForPlayer(
        playerCount: widget.game.players.length,
        playerIndex: ownerIndex,
      );
      final result = DragDropService.findDropTarget(
        position: position,
        discardPileKey: discardPileKey,
        meldAreaKey: _areaKeyForOwner(ownerIndex),
        meldKeys: _meldKeysForOwner(ownerIndex),
        meldCardKeys: _meldCardKeysForOwner(ownerIndex),
        ownerPlayerIndex: ownerIndex,
        rotationQuarterTurns: ownerSeat.meldQuarterTurns,
        orientation: meldOrientation,
        reverseOrder: meldOrientation.reversesForSeat(ownerSeat),
      );
      if (result.type == DropTargetType.discardPile ||
          result.type == DropTargetType.existingMeld) {
        return result;
      }
      if (result.type == DropTargetType.meldArea && ownerIndex == 0) {
        return result;
      }
    }
    return const DropResult.none();
  }

  void _showMeldRejection({MeldArrangementStatus? status}) {
    if (!widget.game.hasDrawnThisTurn) {
      _showDrawFirstWarning();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status == MeldArrangementStatus.ambiguous
              ? 'La combinación tiene varias opciones válidas. Ordena las cartas para indicar cómo quieres jugarla.'
              : 'La combinación no es válida.',
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _showDrawFirstWarning() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Primero debes robar una carta.')),
    );
  }

  void _showDiscardOpeningRequiredWarning() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No puedes recoger el descarte porque no alcanzas los 51 puntos para abrir.',
        ),
      ),
    );
  }

  void _showOpeningWarning({required bool incompleteOpening}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          incompleteOpening
              ? '¡Completa primero tu apertura de 51 puntos!'
              : 'Debes abrir con al menos 51 puntos antes de añadir cartas a otras jugadas.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  bool get _openingIsIncomplete =>
      !widget.game.currentPlayer.hasOpened &&
      widget.game.currentPlayer.openingState == OpeningState.inProgress;

  @override
  Widget build(BuildContext context) {
    if (!_isAiSequenceRunning &&
        (widget.game.phase == GamePhase.readyForNextMatch ||
            widget.game.phase == GamePhase.gameFinished) &&
        _scoreboardPresentedMatch != widget.game.matchNumber) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => _showScoreboard(automatic: true));
    }
    final player = widget.game.players.first;
    final aiPlayer = widget.game.players[1];

    for (var ownerIndex = 0; ownerIndex < widget.game.players.length; ownerIndex++) {
      _syncMeldTargetKeys(ownerIndex);
    }

    return PopScope(
      canPop: _allowPop || _isReplacingRoute,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _isReplacingRoute) return;
        if (_isReplacingGame) return;
        _leaveToMenu();
      },
      child: AbsorbPointer(
        absorbing: _isLeaving || _isReplacingGame || _isAiSequenceRunning,
        child: Scaffold(
        body: Stack(
          children: [
          SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
          if (widget.game.players.length == 4) {
            return _buildFourPlayerBoard(constraints);
          }
          if (widget.game.players.length == 3) {
            return _buildThreePlayerBoard(constraints);
          }
          final presentationGeometry =
              BoardPresentationGeometry.fromConstraints(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
          );
          final geometry = presentationGeometry.humanHand;
          final opponentGeometry = presentationGeometry.opponentHand;
          final tableGeometry = presentationGeometry.table;
          final initialMeldGeometry =
              MeldAreaWidget.fitSingleStandardMeldGeometry(
            orientation: meldOrientation,
            availableWidth: constraints.maxWidth,
            availableHeight: presentationGeometry.humanMeldHeight,
            maxCardWidth: tableGeometry.cardWidth,
          );
          final centreGeometry = presentationGeometry.centre;
          final boardWidth = constraints.maxWidth;
          final naturalHandWidth = HandLayout.fittedWidth(
            player.hand.length,
            geometry,
            double.infinity,
          );
          final controlReserve = _humanControlReserve(
            boardWidth: boardWidth,
            handLength: player.hand.length,
            geometry: geometry,
          );

          double collisionAvailableWidth(
            double naturalWidth,
            double forbiddenLeft,
          ) {
            const gap = 8.0;
            final naturalRight = boardWidth / 2 + naturalWidth / 2;
            if (naturalRight + gap <= forbiddenLeft) return naturalWidth;
            final maxCentered =
                2 * (forbiddenLeft - gap - boardWidth / 2);
            return naturalWidth < maxCentered
                ? naturalWidth
                : maxCentered.clamp(0, double.infinity).toDouble();
          }
          return Column(
            children: [
          Expanded(
            child: Container(
              key: const ValueKey('table-surface'),
              color: tableSurfaceColor(),
              child: Column(
                children: [
                  LayoutBuilder(
                    builder: (context, handConstraints) {
                      final opponentMenuLeft = handConstraints.maxWidth - 52;
                      final opponentNaturalWidth = HandLayout.fittedWidth(
                        aiPlayer.hand.length,
                        opponentGeometry,
                        double.infinity,
                      );
                      final opponentSafeWidth = collisionAvailableWidth(
                        opponentNaturalWidth,
                        opponentMenuLeft,
                      );
                      final fittedHandWidth = HandLayout.fittedWidth(
                        aiPlayer.hand.length,
                        opponentGeometry,
                        opponentSafeWidth,
                      );
                      final showTitle = fittedHandWidth / 2 + 158 <=
                          handConstraints.maxWidth / 2;
                      final opponentHand = KeyedSubtree(
                        key: _opponentHandAreaKeyFor(1),
                        child: IgnorePointer(
                          child: PlayerHandWidget(
                            key: const ValueKey('opponent-hand-group'),
                            hand: kDebugMode && _showOpponentCards
                                ? _debugOpponentDisplayOrder(aiPlayer.hand)
                                : aiPlayer.hand,
                            selectedIndexes: const {},
                            showFront: kDebugMode && _showOpponentCards,
                            hiddenCardIds: _animatingCardIds,
                            geometry: opponentGeometry,
                            compactVertical: true,
                            availableWidth: opponentSafeWidth,
                            cardKeys: _handCardKeysFor(1),
                          ),
                        ),
                      );
                      return SizedBox(
                        key: const ValueKey('opponent-hand-band'),
                        height: opponentGeometry.handHeight,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            opponentHand,
                            Positioned(
                              top: 0,
                              left: 8,
                              child: _buildCompactPlayerName(
                                aiPlayer.name,
                                handConstraints.maxWidth - 16,
                              ),
                            ),
                            if (showTitle)
                              const Positioned(
                                left: 8,
                                top: 0,
                                child: Text(
                                  'Rabino Francés',
                                  key: ValueKey('game-title'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 4,
                              top: 0,
                              child: _buildOptionsMenu(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  SizedBox(
                    height: presentationGeometry.opponentMeldHeight,
                    child: ClipRect(
                      child: LayoutBuilder(
                        builder: (context, regionConstraints) =>
                            MeldAreaWidget(
                              key: const ValueKey('opponent-meld-area'),
                              areaKey: aiMeldAreaKey,
                              meldKeys: _meldKeysForOwner(1),
                              meldCardKeys: _meldCardKeysForOwner(1),
                              hiddenCardIds: _animatingCardIds,
                              melds: aiPlayer.melds,
                              hoveredMeldIndex: hoveredMeldOwnerIndex == 1
                                  ? hoveredMeldIndex
                                  : null,
                              hoveredMeldBefore: hoveredMeldOwnerIndex == 1
                                  ? hoveredMeldBefore
                                  : null,
                              emptyText: 'Combinaciones de ${aiPlayer.name}',
                              orientation: meldOrientation,
                              rotationQuarterTurns:
                                  PlayerSeat.top.meldQuarterTurns,
                              geometry: initialMeldGeometry,
                              availableHeight: regionConstraints.maxHeight,
                              availableWidth: regionConstraints.maxWidth,
                              maxCardWidth: initialMeldGeometry.cardWidth,
                              onMeldTapped: (meldIndex, position) =>
                                  _handleHumanMeldTapForOwner(1, meldIndex, position),
                            ),
                      ),
                    ),
                  ),

                  SizedBox(
                    key: const ValueKey('centre-band'),
                    height: centreGeometry.cardHeight,
                    child: Stack(
                      children: [
                        Center(
                          child: Row(
                            key: const ValueKey('draw-discard-group'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildDrawPile(centreGeometry),
                              const SizedBox(width: 40),
                              _buildDiscardPile(centreGeometry),
                            ],
                          ),
                        ),
                        Positioned(
                          right: (boardWidth / 2) +
                              (geometry.cardFootprintWidth * 2 + 40) / 2 +
                              16,
                          top: 0,
                          bottom: 0,
                          child: Align(
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                key: const ValueKey('turn-indicator'),
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const Text(
                                    'Turno de',
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    widget.game.currentPlayer.name,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(
                    height: presentationGeometry.humanMeldHeight,
                    child: ClipRect(
                      child: LayoutBuilder(
                        builder: (context, regionConstraints) =>
                            MeldAreaWidget(
                    key: const ValueKey('human-meld-area'),
                    areaKey: playerMeldAreaKey,
                    meldKeys: playerMeldKeys,
                    meldCardKeys: playerMeldCardKeys,
                    hiddenCardIds: _animatingCardIds,
                    melds: player.melds,
                    hoveredMeldIndex: hoveredMeldOwnerIndex == 0
                        ? hoveredMeldIndex
                        : null,
                    hoveredMeldBefore: hoveredMeldOwnerIndex == 0
                        ? hoveredMeldBefore
                        : null,
                    newMeldInsertionIndex: newMeldInsertionIndex,
                    newMeldInsertionRow: newMeldInsertionRow,
                    emptyText: 'Combinaciones de ${player.name}',
                    orientation: meldOrientation,
                    geometry: initialMeldGeometry,
                    availableHeight: regionConstraints.maxHeight,
                    availableWidth: regionConstraints.maxWidth,
                    maxCardWidth: initialMeldGeometry.cardWidth,

                    onMeldTapped: (meldIndex, position) =>
                        _handleHumanMeldTapForOwner(0, meldIndex, position),
                    onAreaTapped: (position) {
                      if (widget.game.currentPlayerIndex != 0 ||
                          selectedCardIndexes.isEmpty) {
                        return;
                      }

                      final insertionIndex =
                          _horizontalMeldInsertionTarget(position)?.insertionIndex ??
                          _newMeldIndexForPosition(position);
                      var success = false;
                      MeldArrangementStatus? failureStatus;
                      setState(() {
                        final result = gameService.createMeldResult(
                          selectedCardIndexes.toList(),
                          insertionIndex: insertionIndex,
                        );
                        success = result.success;
                        failureStatus = result.status;

                        if (success) selectedCardIndexes.clear();
                      });
                      if (!success) {
                        _showMeldRejection(status: failureStatus);
                      }
                    },
                            ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          Container(
            color: Colors.green.shade200,
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
            child: SizedBox(
              key: const ValueKey('human-hand-band'),
              height: geometry.cardHeight,
              child: Stack(
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final handWidth = collisionAvailableWidth(
                        naturalHandWidth,
                        boardWidth - controlReserve - 8,
                      );
                      return Center(
                        child: PlayerHandWidget(
                                key: const ValueKey('human-hand-group'),
                                hand: player.hand,
                                selectedIndexes: selectedCardIndexes,
                                geometry: geometry,
                                availableWidth: handWidth,
                                cardKeys: _handCardKeysFor(0),

                                onCardTapped: (index) {
                if (_isLeaving || _isReplacingGame ||
                    widget.game.currentPlayerIndex != 0) {
                  return;
                }

                setState(() {
                  if (selectedCardIndexes.contains(index)) {
                    selectedCardIndexes.remove(index);
                  } else {
                    selectedCardIndexes.add(index);
                  }
                });
                                },

                                onSelectionChanged: (selection) {
                if (_isLeaving || _isReplacingGame) return;
                setState(() {
                  selectedCardIndexes
                    ..clear()
                    ..addAll(selection);
                });
                                },

                                onCardDragUpdated: (position) {
                _updateHoveredMeld(position);
                                },
                                onCardDragStarted: (indexes) {
                if (_isLeaving || _isReplacingGame) return;
                _activeDragHandIndexes = indexes;
                                },
                                onCardDragEnded: _clearHoveredMeld,

                                onCardDropped: (draggedCards, position) {
                if (_isLeaving || _isReplacingGame ||
                    widget.game.currentPlayerIndex != 0) {
                  return;
                }
                final handIndexes = <int>[];

                for (final draggedCard in draggedCards) {
                  final index = player.hand.indexWhere(
                    (card) => card.id == draggedCard.id,
                  );

                  if (index == -1) {
                    return;
                  }

                  handIndexes.add(index);
                }

                final dropResult = _findTableDropTarget(position);

                if (dropResult.type == DropTargetType.discardPile) {
                  if (draggedCards.length == 1 &&
                      !widget.game.canDiscard() &&
                      _openingIsIncomplete) {
                    _showOpeningWarning(incompleteOpening: true);
                    return;
                  }
                  if (draggedCards.length == 1 &&
                      !widget.game.canDiscard()) {
                    _showDrawFirstWarning();
                    return;
                  }
                  setState(() {
                    if (widget.game.canDiscard() &&
                        widget.game.currentPlayerIndex == 0) {
                      if (draggedCards.length == 1 &&
                          gameService.discardCard(draggedCards.first)) {
                        selectedCardIndexes.clear();
                        _playAiTurn();
                      }
                    }
                  });

                  return;
                }

                if (dropResult.type == DropTargetType.existingMeld) {
                  final ownerIndex = dropResult.ownerPlayerIndex ?? 0;
                  final meldIndex = dropResult.meldIndex!;
                  _handleDraggedMeldAddition(
                    ownerIndex, meldIndex, handIndexes, position,
                  );
                  return;
                }
                if (dropResult.type == DropTargetType.meldArea) {
                  if (dropResult.ownerPlayerIndex != 0) return;
                  // The preview is only visual state. Use the final callback
                  // position as the source of truth for the committed index.
                  final insertionIndex =
                      _horizontalMeldInsertionTarget(position)?.insertionIndex ??
                      _newMeldIndexForPosition(position);
                  var success = false;
                  MeldArrangementStatus? failureStatus;
                  setState(() {
                    final result = gameService.createMeldResult(
                      handIndexes,
                      insertionIndex: insertionIndex,
                    );
                    success = result.success;
                    failureStatus = result.status;

                    if (success) selectedCardIndexes.clear();
                  });
                  if (!success) {
                    _showMeldRejection(status: failureStatus);
                  }

                  return;
                }
                                },
                        ),
                      );
                    },
                  ),
                ),
                Positioned(
                  key: const ValueKey('human-hand-controls'),
                  right: 0,
                  top: 0,
              child: SizedBox(
                width: controlReserve,
                child: _buildHumanControls(
                  geometry,
                  controlReserve,
                  availableHeight: geometry.cardHeight,
                  playerName: player.name,
                ),
                ),
              ),
              ],
              ),
            ),
          ),

            ],
          );
          },
        ),
        ),
          if (widget.game.phase == GamePhase.awaitingRejoinDecision &&
              !_isAiSequenceRunning)
            _buildHumanRejoiningOverlay(),
          if (_scoreboardOverlayVisible)
            _buildScoreboardOverlay(),
          ],
      ),
      ),
      ),
    );
  }

  Rect _sideStatusRect({
    required Rect areaRect,
    required Rect preferredRect,
    required List<Meld> melds,
    required int playerCount,
    required int playerIndex,
    required CardGeometry geometry,
  }) {
    final seat = seatForPlayer(
      playerCount: playerCount,
      playerIndex: playerIndex,
    );
    final innerWidth = (areaRect.width - 2 * MeldAreaWidget.borderWidth)
        .clamp(0, double.infinity)
        .toDouble();
    final innerHeight = (areaRect.height - 2 * MeldAreaWidget.topInset)
        .clamp(0, double.infinity)
        .toDouble();
    final layout = calculateSideMeldStackLayout(
      melds: melds,
      orientation: meldOrientation,
      availableWidth: innerWidth,
      availableHeight: innerHeight,
      maxCardWidth: geometry.cardWidth,
      reverseRun: meldOrientation.reversesForSeat(seat),
    );
    final areaLocalRect = Offset.zero & areaRect.size;
    final preferredLocalRect = preferredRect.shift(
      Offset(-areaRect.left, -areaRect.top),
    );
    final placedStatus = placeSideStatusLabel(
      layout: layout,
      areaRect: areaLocalRect,
      preferredRect: preferredLocalRect,
      innerWidth: innerWidth,
      innerLeftInset: MeldAreaWidget.borderWidth,
      innerTopInset: MeldAreaWidget.topInset,
    );
    return (placedStatus ?? preferredLocalRect).shift(
      Offset(areaRect.left, areaRect.top),
    );
  }

  double _topMeldStatusReserve({
    required Rect areaRect,
    required Rect statusRect,
    required List<Meld> melds,
    required int playerCount,
    required CardGeometry geometry,
  }) {
    final preferredReserve = statusRect.bottom - areaRect.top + 6;
    if (melds.isEmpty) return preferredReserve;

    final innerWidth =
        (areaRect.width - 2 * MeldAreaWidget.borderWidth).clamp(0, double.infinity).toDouble();
    final innerHeight = (areaRect.height -
            2 * MeldAreaWidget.topInset -
            MeldAreaWidget.borderWidth)
        .clamp(0, double.infinity)
        .toDouble();
    final reverseRun = meldOrientation.reversesForSeat(PlayerSeat.top);
    final renderedMeldBounds = <Rect>[];

    if (meldOrientation == MeldOrientation.vertical) {
      final fittedGeometry = fitVerticalMeldAreaGeometry(
        melds: melds,
        availableWidth: innerWidth,
        availableHeight: innerHeight,
        maxCardWidth: geometry.cardWidth,
        meldSpacing: meldSpacingForCount(melds.length),
        reverseRun: reverseRun,
      );
      final spacing = meldSpacingForCount(melds.length);
      final rowWidth = melds.length *
          (fittedGeometry.verticalMeldWidth + spacing);
      for (var index = 0; index < melds.length; index++) {
        final projection = projectMeldForDisplay(
          meld: melds[index],
          compressionEnabled: true,
          availableExtent: innerHeight,
          cardExtent: fittedGeometry.cardHeight,
          exposedExtent: fittedGeometry.verticalExposedHeight,
          reverseRun: reverseRun,
        );
        renderedMeldBounds.add(Rect.fromLTWH(
          areaRect.left + MeldAreaWidget.borderWidth +
              (innerWidth - rowWidth) / 2 +
              index * (fittedGeometry.verticalMeldWidth + spacing) +
              spacing / 2,
          areaRect.top + MeldAreaWidget.topInset,
          fittedGeometry.verticalMeldWidth,
          projection.height,
        ));
      }
    } else {
      final layout = calculateHorizontalMeldLayout(
        melds: melds,
        availableWidth: innerWidth,
        availableHeight: innerHeight,
        maxCardWidth: geometry.cardWidth,
        reverseRun: reverseRun,
        rotationQuarterTurns: seatForPlayer(
          playerCount: playerCount,
          playerIndex: 2,
        ).meldQuarterTurns,
      );
      for (final item in layout.items) {
        renderedMeldBounds.add(Rect.fromLTWH(
          areaRect.left + MeldAreaWidget.borderWidth +
              (innerWidth - layout.rowWidths[item.rowIndex]) / 2 +
              item.x,
          areaRect.top + MeldAreaWidget.topInset +
              layout.rowTop(item.rowIndex),
          item.width,
          item.height,
        ));
      }
    }

    return renderedMeldBounds.any((meldRect) => meldRect.overlaps(statusRect))
        ? preferredReserve
        : 0;
  }

  Widget _buildThreePlayerBoard(BoxConstraints constraints) {
    final presentation = BoardPresentationGeometry.fromConstraints(
      width: constraints.maxWidth,
      height: constraints.maxHeight,
    );
    final controlReserve = _humanControlReserve(
      boardWidth: constraints.maxWidth,
      handLength: widget.game.players.first.hand.length,
      geometry: presentation.humanHand,
    );
    final board = MultiplayerBoardGeometry.fromSize(
      size: Size(constraints.maxWidth, constraints.maxHeight),
      playerCount: 3,
      humanControlsWidth: controlReserve,
      humanHandHeight: presentation.humanHand.cardHeight,
    );
    final initialMeldGeometry =
        MeldAreaWidget.fitSingleStandardMeldGeometry(
      orientation: meldOrientation,
      availableWidth: board.humanMeldRegion.width,
      availableHeight: board.humanMeldRegion.height,
      maxCardWidth: presentation.table.cardWidth,
    );
    final human = widget.game.players[0];
    final right = widget.game.players[1];
    final top = widget.game.players[2];
    final topStatusRegion = board.statusRegionFor(PlayerSeat.top)!;
    final topStatusSize = CompactAiStatus.preferredSize(
      context,
      playerName: top.name,
      cardCount: top.hand.length,
    );
    final topStatusRect = Rect.fromLTWH(
      topStatusRegion.left,
      topStatusRegion.top,
      topStatusSize.width,
      topStatusSize.height,
    );

    Widget meldArea({
      required String keyName,
      required int ownerIndex,
      required List<Meld> melds,
      required String ownerName,
      required Rect region,
      bool interactive = false,
    }) {
      return Positioned.fromRect(
        rect: region,
        child: LayoutBuilder(
          builder: (context, regionConstraints) => MeldAreaWidget(
            key: ValueKey(keyName),
            areaKey: _areaKeyForOwner(ownerIndex),
            meldKeys: _meldKeysForOwner(ownerIndex),
            meldCardKeys: _meldCardKeysForOwner(ownerIndex),
            hiddenCardIds: _animatingCardIds,
            melds: melds,
            emptyText: 'Combinaciones de $ownerName',
            orientation: meldOrientation,
            rotationQuarterTurns: seatForPlayer(
              playerCount: 3,
              playerIndex: ownerIndex,
            ).meldQuarterTurns,
            stackMeldsVertically: ownerIndex == 1,
            reservedTopSpace: ownerIndex == 2
                ? _topMeldStatusReserve(
                    areaRect: board.topMeldRegion,
                    statusRect: topStatusRect,
                    melds: melds,
                    playerCount: 3,
                    geometry: initialMeldGeometry,
                  )
                : 0,
            geometry: initialMeldGeometry,
            availableHeight: regionConstraints.maxHeight,
            availableWidth: regionConstraints.maxWidth,
            maxCardWidth: initialMeldGeometry.cardWidth,
            hoveredMeldIndex: hoveredMeldOwnerIndex == ownerIndex
                ? hoveredMeldIndex
                : null,
            hoveredMeldBefore: hoveredMeldOwnerIndex == ownerIndex
                ? hoveredMeldBefore
                : null,
            newMeldInsertionIndex: interactive ? newMeldInsertionIndex : null,
            newMeldInsertionRow: interactive ? newMeldInsertionRow : null,
            onMeldTapped: (index, position) =>
                _handleHumanMeldTapForOwner(ownerIndex, index, position),
            onAreaTapped: interactive ? _handleHumanAreaTap : null,
          ),
        ),
      );
    }

    final rightStatusRect = _sideStatusRect(
      areaRect: board.rightMeldRegion,
      preferredRect: board.statusRegionFor(PlayerSeat.right)!,
      melds: right.melds,
      playerCount: 3,
      playerIndex: 1,
      geometry: initialMeldGeometry,
    );

    return Container(
      key: const ValueKey('table-surface'),
      color: tableSurfaceColor(),
      child: Stack(
        key: const ValueKey('three-player-board'),
        clipBehavior: Clip.none,
        children: [
        meldArea(
          keyName: 'top-meld-area',
          ownerIndex: 2,
          melds: top.melds,
          ownerName: top.name,
          region: board.topMeldRegion,
        ),
        meldArea(
          keyName: 'right-meld-area',
          ownerIndex: 1,
          melds: right.melds,
          ownerName: right.name,
          region: board.rightMeldRegion,
        ),
        meldArea(
          keyName: 'human-meld-area',
          ownerIndex: 0,
          melds: human.melds,
          ownerName: human.name,
          region: board.humanMeldRegion,
          interactive: true,
        ),
        Positioned(
          left: board.statusRegionFor(PlayerSeat.top)!.left,
          top: board.statusRegionFor(PlayerSeat.top)!.top,
          child: CompactAiStatus(
            key: const ValueKey('ai-2-status'),
            playerName: top.name,
            cardCount: top.hand.length,
          ),
        ),
        _buildDebugOpponentHand(
          top,
          board.statusRegionFor(PlayerSeat.top)!,
          'top',
          2,
        ),
        _buildDebugOpponentHand(
          right,
          rightStatusRect,
          'right',
          1,
        ),
        Positioned.fromRect(
          rect: rightStatusRect,
          child: CompactAiStatus(
            key: const ValueKey('ai-1-status'),
            playerName: right.name,
            cardCount: right.hand.length,
          ),
        ),
        Positioned(
          right: 4,
          top: 4,
          child: _buildOptionsMenu(),
        ),
        Positioned.fromRect(
          rect: board.humanHandRegion,
          child: Align(
            alignment: Alignment.topCenter,
            child: _buildThreePlayerHumanHand(
              player: human,
              geometry: presentation.humanHand,
              availableWidth: board.humanHandRegion.width,
            ),
          ),
        ),
        Positioned.fromRect(
          rect: board.humanControlsRegion,
          child: _buildHumanControls(
            presentation.humanHand,
            board.humanControlsRegion.width,
            availableHeight: board.humanControlsRegion.height,
            playerName: human.name,
          ),
        ),
        Positioned.fromRect(
          rect: board.pilesRegion,
          child: LayoutBuilder(
            builder: (context, pileConstraints) {
              const indicatorHeight = 18.0;
              const drawDiscardGap = 6.0;
              const indicatorGap = 4.0;
              final widthLimit = (pileConstraints.maxWidth - 8)
                  .clamp(1.0, CardGeometry.maxCardWidth)
                  .toDouble();
              final heightLimit = ((pileConstraints.maxHeight -
                          indicatorHeight -
                          indicatorGap -
                          drawDiscardGap) /
                      2 /
                      CardGeometry.cardAspectRatio)
                  .clamp(1.0, CardGeometry.maxCardWidth)
                  .toDouble();
              final compactPileGeometry = CardGeometry.fromWidth(
                widthLimit < heightLimit ? widthLimit : heightLimit,
                allowBelowMinimum: true,
              );
              final pileHeight =
                  indicatorHeight +
                  indicatorGap +
                  compactPileGeometry.cardHeight * 2 +
                  drawDiscardGap;
              final pileTop = ((pileConstraints.maxHeight - pileHeight) / 2)
                  .clamp(0.0, double.infinity)
                  .toDouble();
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: pileTop,
                    child: Column(
                      key: const ValueKey('three-player-piles'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: indicatorHeight),
                        const SizedBox(height: indicatorGap),
                        _buildDrawPile(compactPileGeometry),
                        const SizedBox(height: drawDiscardGap),
                        _buildDiscardPile(compactPileGeometry),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: pileConstraints.maxHeight -
                        pileTop -
                        indicatorHeight -
                        indicatorGap,
                    child: Column(
                      key: const ValueKey('turn-indicator'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text(
                          'Turno de',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.game.currentPlayer.name,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        ],
      ),
    );
  }

  Widget _buildFourPlayerBoard(BoxConstraints constraints) {
    final presentation = BoardPresentationGeometry.fromConstraints(
      width: constraints.maxWidth,
      height: constraints.maxHeight,
    );
    final controlReserve = _humanControlReserve(
      boardWidth: constraints.maxWidth,
      handLength: widget.game.players.first.hand.length,
      geometry: presentation.humanHand,
    );
    final board = MultiplayerBoardGeometry.fromSize(
      size: Size(constraints.maxWidth, constraints.maxHeight),
      playerCount: 4,
      humanControlsWidth: controlReserve,
      humanHandHeight: presentation.humanHand.cardHeight,
    );
    final initialMeldGeometry =
        MeldAreaWidget.fitSingleStandardMeldGeometry(
      orientation: meldOrientation,
      availableWidth: board.humanMeldRegion.width,
      availableHeight: board.humanMeldRegion.height,
      maxCardWidth: presentation.table.cardWidth,
    );
    final human = widget.game.players[0];
    final right = widget.game.players[1];
    final top = widget.game.players[2];
    final left = widget.game.players[3];
    final centreGeometry = fourPlayerSharedTableGeometry(
      tableGeometry: presentation.table,
      pilesRegion: board.pilesRegion,
    );
    const pileIndicatorHeight = 18.0;
    const pileGap = 6.0;
    const pileIndicatorGap = 4.0;

    // Each meld area fits its own content; the center piles retain a shared scale.
    Widget meldArea({
      required String keyName,
      required int ownerIndex,
      required List<Meld> melds,
      required String ownerName,
      required Rect region,
      bool interactive = false,
    }) {
      return Positioned.fromRect(
        rect: region,
        child: LayoutBuilder(
          builder: (context, regionConstraints) => MeldAreaWidget(
            key: ValueKey(keyName),
            areaKey: _areaKeyForOwner(ownerIndex),
            meldKeys: _meldKeysForOwner(ownerIndex),
            meldCardKeys: _meldCardKeysForOwner(ownerIndex),
            hiddenCardIds: _animatingCardIds,
            melds: melds,
            emptyText: 'Combinaciones de $ownerName',
            orientation: meldOrientation,
            rotationQuarterTurns: seatForPlayer(
              playerCount: 4,
              playerIndex: ownerIndex,
            ).meldQuarterTurns,
            stackMeldsVertically: ownerIndex == 1 || ownerIndex == 3,
            geometry: initialMeldGeometry,
            availableHeight: regionConstraints.maxHeight,
            availableWidth: regionConstraints.maxWidth,
            maxCardWidth: initialMeldGeometry.cardWidth,
            clipContent: true,
            reservedTopSpace: ownerIndex == 2
                ? _topMeldStatusReserve(
                    areaRect: board.topMeldRegion,
                    statusRect: board.statusRegionFor(PlayerSeat.top)!,
                    melds: melds,
                    playerCount: 4,
                    geometry: initialMeldGeometry,
                  )
                : 0,
            hoveredMeldIndex: hoveredMeldOwnerIndex == ownerIndex
                ? hoveredMeldIndex
                : null,
            hoveredMeldBefore: hoveredMeldOwnerIndex == ownerIndex
                ? hoveredMeldBefore
                : null,
            newMeldInsertionIndex: interactive ? newMeldInsertionIndex : null,
            newMeldInsertionRow: interactive ? newMeldInsertionRow : null,
            onMeldTapped: (index, position) =>
                _handleHumanMeldTapForOwner(ownerIndex, index, position),
            onAreaTapped: interactive ? _handleHumanAreaTap : null,
          ),
        ),
      );
    }

    final rightStatusRect = _sideStatusRect(
      areaRect: board.rightMeldRegion,
      preferredRect: board.statusRegionFor(PlayerSeat.right)!,
      melds: right.melds,
      playerCount: 4,
      playerIndex: 1,
      geometry: initialMeldGeometry,
    );
    final leftStatusRect = _sideStatusRect(
      areaRect: board.leftMeldRegion!,
      preferredRect: board.statusRegionFor(PlayerSeat.left)!,
      melds: left.melds,
      playerCount: 4,
      playerIndex: 3,
      geometry: initialMeldGeometry,
    );

    return Container(
      key: const ValueKey('table-surface'),
      color: tableSurfaceColor(),
      child: Stack(
        key: const ValueKey('four-player-board'),
        clipBehavior: Clip.none,
        children: [
          meldArea(
            keyName: 'top-meld-area',
            ownerIndex: 2,
            melds: top.melds,
            ownerName: top.name,
            region: board.topMeldRegion,
          ),
          meldArea(
            keyName: 'right-meld-area',
            ownerIndex: 1,
            melds: right.melds,
            ownerName: right.name,
            region: board.rightMeldRegion,
          ),
          meldArea(
            keyName: 'left-meld-area',
            ownerIndex: 3,
            melds: left.melds,
            ownerName: left.name,
            region: board.leftMeldRegion!,
          ),
          meldArea(
            keyName: 'human-meld-area',
            ownerIndex: 0,
            melds: human.melds,
            ownerName: human.name,
            region: board.humanMeldRegion,
            interactive: true,
          ),
          Positioned.fromRect(
            rect: board.statusRegionFor(PlayerSeat.top)!,
            child: CompactAiStatus(
              key: const ValueKey('ai-2-status'),
              playerName: top.name,
              cardCount: top.hand.length,
            ),
          ),
          _buildDebugOpponentHand(
            top,
            board.statusRegionFor(PlayerSeat.top)!,
            'top',
            2,
          ),
          _buildDebugOpponentHand(
            right,
            rightStatusRect,
            'right',
            1,
          ),
          _buildDebugOpponentHand(
            left,
            leftStatusRect,
            'left',
            3,
          ),
          Positioned.fromRect(
            rect: rightStatusRect,
            child: CompactAiStatus(
              key: const ValueKey('ai-1-status'),
              playerName: right.name,
              cardCount: right.hand.length,
            ),
          ),
          Positioned.fromRect(
            rect: leftStatusRect,
            child: CompactAiStatus(
              key: const ValueKey('ai-3-status'),
              playerName: left.name,
              cardCount: left.hand.length,
            ),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: _buildOptionsMenu(),
          ),
          Positioned.fromRect(
            rect: board.humanHandRegion,
            child: Align(
              alignment: Alignment.topCenter,
              child: _buildThreePlayerHumanHand(
                player: human,
                geometry: presentation.humanHand,
                availableWidth: board.humanHandRegion.width,
              ),
            ),
          ),
          Positioned.fromRect(
            rect: board.humanControlsRegion,
            child: _buildHumanControls(
              presentation.humanHand,
              board.humanControlsRegion.width,
              availableHeight: board.humanControlsRegion.height,
              playerName: human.name,
            ),
          ),
          Positioned.fromRect(
            rect: board.pilesRegion,
            child: LayoutBuilder(
              builder: (context, pileConstraints) {
                final pileHeight =
                    pileIndicatorHeight +
                    pileIndicatorGap +
                    centreGeometry.cardHeight * 2 +
                    pileGap;
                final pileTop =
                    ((pileConstraints.maxHeight - pileHeight) / 2)
                        .clamp(0.0, double.infinity)
                        .toDouble();
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: pileTop,
                      child: Column(
                        key: const ValueKey('four-player-piles'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: pileIndicatorHeight),
                          const SizedBox(height: pileIndicatorGap),
                          _buildDrawPile(centreGeometry),
                          const SizedBox(height: pileGap),
                          _buildDiscardPile(centreGeometry),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: pileConstraints.maxHeight -
                          pileTop -
                          pileIndicatorHeight -
                          pileIndicatorGap,
                      child: Column(
                        key: const ValueKey('turn-indicator'),
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Text(
                            'Turno de',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.game.currentPlayer.name,
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThreePlayerHumanHand({
    required Player player,
    required CardGeometry geometry,
    required double availableWidth,
  }) {
    return PlayerHandWidget(
      key: const ValueKey('human-hand-group'),
      hand: player.hand,
      selectedIndexes: selectedCardIndexes,
      geometry: geometry,
      availableWidth: availableWidth,
      cardKeys: _handCardKeysFor(0),
      onCardTapped: (index) {
        if (_isLeaving || _isReplacingGame ||
            widget.game.currentPlayerIndex != 0) {
          return;
        }
        setState(() {
          if (!selectedCardIndexes.add(index)) {
            selectedCardIndexes.remove(index);
          }
        });
      },
      onSelectionChanged: (selection) {
        if (_isLeaving || _isReplacingGame) return;
        setState(() {
          selectedCardIndexes
            ..clear()
            ..addAll(selection);
        });
      },
      onCardDragStarted: (indexes) {
        if (_isLeaving || _isReplacingGame) return;
        _activeDragHandIndexes = indexes;
      },
      onCardDragUpdated: _updateHoveredMeld,
      onCardDragEnded: _clearHoveredMeld,
      onCardDropped: _handleHumanCardDropped,
    );
  }

  Widget _buildHumanControls(
    CardGeometry geometry,
    double width,
    {double? availableHeight,
    String? playerName,
  }) {
    final compactControls = width < 50;
    final narrowControls = !compactControls && width < 80;
    final sortSuitLabel = compactControls
        ? '\u2663'
        : narrowControls
            ? 'Suit'
            : 'Sort Suit';
    final sortRankLabel = compactControls
        ? '\u2195'
        : narrowControls
            ? 'Rank'
            : 'Sort Rank';
    final clearLabel = compactControls ? '\u00D7' : 'Clear';
    const interButtonGap = 1.0;
    const minimumControlHeight = 20.0;
    final availableNameHeight = availableHeight == null
        ? double.infinity
        : availableHeight -
            interButtonGap * 3 -
            minimumControlHeight * 4;
    final nameReserve = playerName == null
        ? 0.0
        : availableNameHeight.clamp(0.0, 18.0).toDouble();
    final controlHeight = availableHeight == null
        ? 26.0
        : ((availableHeight - nameReserve - interButtonGap * 3) / 4)
            .clamp(1.0, 28.0)
            .toDouble();
    final controlStyle = ElevatedButton.styleFrom(
      minimumSize: Size.zero,
      fixedSize: Size(width, controlHeight),
      maximumSize: Size(width, controlHeight),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
    return Padding(
      key: const ValueKey('human-controls-group'),
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playerName != null)
            SizedBox(
              height: nameReserve,
              child: _buildCompactPlayerName(playerName, width),
            ),
          ElevatedButton(
            key: const ValueKey('sort-suit-button'),
            style: controlStyle,
            onPressed: _sortBySuit,
            child: Text(sortSuitLabel),
          ),
          const SizedBox(height: interButtonGap),
          ElevatedButton(
            key: const ValueKey('sort-rank-button'),
            style: controlStyle,
            onPressed: _sortByRank,
            child: Text(sortRankLabel),
          ),
          const SizedBox(height: interButtonGap),
          ElevatedButton(
            key: const ValueKey('clear-hand-button'),
            style: controlStyle,
            onPressed: selectedCardIndexes.isEmpty
                ? null
                : () {
                    setState(selectedCardIndexes.clear);
                  },
            child: Text(clearLabel),
          ),
          const SizedBox(height: interButtonGap),
          ElevatedButton(
            key: ValueKey(
              gameService.canCancelOpening()
                  ? 'cancel-opening-button'
                  : 'undo-button',
            ),
            style: controlStyle,
            onPressed: gameService.canCancelOpening()
                ? _cancelOpening
                : gameService.canUndo
                    ? _undo
                    : null,
            child: gameService.canCancelOpening()
                ? const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancelar apertura'),
                  )
                : compactControls
                    ? const Tooltip(
                        message: 'Undo',
                        child: Icon(Icons.undo),
                      )
                    : const Text('Undo'),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactPlayerName(String name, double width) {
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: Text(
          name,
          key: ValueKey('player-name-$name'),
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
      ),
    );
  }

  void _handleHumanMeldTapForOwner(
    int ownerIndex,
    int meldIndex,
    Offset position,
  ) {
    if (_isLeaving || _isReplacingGame) return;
    if (widget.game.currentPlayerIndex != 0 || selectedCardIndexes.isEmpty) {
      return;
    }
    final actor = widget.game.currentPlayer;
    if (!actor.hasOpened && ownerIndex != widget.game.currentPlayerIndex) {
      _showCrossPlayerOpeningWarning();
      return;
    }
    if (!actor.hasOpened &&
        (actor.openingState != OpeningState.inProgress ||
            !actor.isOpeningMeld(actor.melds[meldIndex]))) {
      _showOpeningWarning(incompleteOpening: false);
      return;
    }
    _applyCardsToMeld(
      ownerIndex,
      meldIndex,
      selectedCardIndexes.toList(),
      position,
    );
  }

  void _showCrossPlayerOpeningWarning() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Debes completar primero tu apertura de 51 puntos para añadir cartas a otras combinaciones.',
        ),
      ),
    );
  }

  void _applyCardsToMeld(
    int ownerIndex,
    int meldIndex,
    List<int> handIndexes,
    Offset position,
  ) {
    final target = MeldTarget(ownerPlayerIndex: ownerIndex, meldIndex: meldIndex);
    final result = gameService.resolveTableMeldAddition(target, handIndexes);
    if (result == null || !result.isValid) {
      _showTableMeldAdditionRejection(
        ownerIndex,
        meldIndex,
        handIndexes,
      );
      return;
    }
    MeldAdditionAlternative? alternative;
    if (result.isUnique) {
      alternative = result.alternatives.single;
    } else {
      final rect = DragDropService.getGlobalRect(
        _meldKeysForOwner(ownerIndex)[meldIndex],
      );
      if (rect != null) {
        final ownerSeat = seatForPlayer(
          playerCount: widget.game.players.length,
          playerIndex: ownerIndex,
        );
        alternative = gameService.selectTableMeldAdditionAlternative(
          target,
          result,
          meldOrientation.isBefore(
            position,
            rect,
            rotationQuarterTurns: ownerSeat.meldQuarterTurns,
            reverseOrder: meldOrientation.reversesForSeat(ownerSeat),
          ),
        );
      }
    }
    if (alternative == null) {
      _showTableMeldAdditionRejection(
        ownerIndex,
        meldIndex,
        handIndexes,
      );
      return;
    }
    var success = false;
    setState(() {
        success = gameService.applyTableMeldAddition(target, handIndexes, alternative!);
      if (success) selectedCardIndexes.clear();
    });
    if (!success) {
      _showTableMeldAdditionRejection(
        ownerIndex,
        meldIndex,
        handIndexes,
      );
    }
  }

  void _showTableMeldAdditionRejection(
    int ownerIndex,
    int meldIndex,
    List<int> handIndexes,
  ) {
    if (!widget.game.hasDrawnThisTurn) {
      _showDrawFirstWarning();
      return;
    }
    if (widget.game.wouldRetrieveJokerBeforeOpeningFromTableMeld(
      MeldTarget(ownerPlayerIndex: ownerIndex, meldIndex: meldIndex),
      handIndexes,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Completa primero tu apertura de 51 puntos para recuperar un Joker.',
          ),
        ),
      );
      return;
    }
    _showMeldRejection();
  }

  void _handleHumanAreaTap(Offset position) {
    if (_isLeaving || _isReplacingGame) return;
    if (widget.game.currentPlayerIndex != 0 || selectedCardIndexes.isEmpty) {
      return;
    }
    final insertionIndex =
        _horizontalMeldInsertionTarget(position)?.insertionIndex ??
        _newMeldIndexForPosition(position);
    var success = false;
    MeldArrangementStatus? failureStatus;
    setState(() {
      final result = gameService.createMeldResult(
        selectedCardIndexes.toList(),
        insertionIndex: insertionIndex,
      );
      success = result.success;
      failureStatus = result.status;
      if (success) selectedCardIndexes.clear();
    });
    if (!success) _showMeldRejection(status: failureStatus);
  }

  void _handleDraggedMeldAddition(
    int ownerIndex,
    int meldIndex,
    List<int> handIndexes,
    Offset position,
  ) {
    final actor = widget.game.currentPlayer;
    if (!actor.hasOpened && ownerIndex != widget.game.currentPlayerIndex) {
      _showCrossPlayerOpeningWarning();
      return;
    }
    if (!actor.hasOpened &&
        (actor.openingState != OpeningState.inProgress ||
            !actor.isOpeningMeld(actor.melds[meldIndex]))) {
      _showOpeningWarning(incompleteOpening: false);
      return;
    }
    _applyCardsToMeld(ownerIndex, meldIndex, handIndexes, position);
  }

  void _handleHumanCardDropped(List<CardModel> draggedCards, Offset position) {
    if (_isLeaving || _isReplacingGame) return;
    if (widget.game.currentPlayerIndex != 0) return;
    final handIndexes = <int>[];
    for (final card in draggedCards) {
      final index = widget.game.players.first.hand.indexWhere(
        (candidate) => candidate.id == card.id,
      );
      if (index == -1) return;
      handIndexes.add(index);
    }
    final result = _findTableDropTarget(position);
    if (result.type == DropTargetType.discardPile) {
      if (draggedCards.length == 1 &&
          !widget.game.canDiscard() &&
          _openingIsIncomplete) {
        _showOpeningWarning(incompleteOpening: true);
        return;
      }
      if (draggedCards.length == 1 && !widget.game.canDiscard()) {
        _showDrawFirstWarning();
        return;
      }
      setState(() {
        if (draggedCards.length == 1 &&
            widget.game.canDiscard() &&
            gameService.discardCard(draggedCards.first)) {
          selectedCardIndexes.clear();
        }
      });
      if (widget.game.currentPlayerIndex != 0) _playAiTurn();
      return;
    }
    if (result.type == DropTargetType.existingMeld) {
      final ownerIndex = result.ownerPlayerIndex ?? 0;
      final meldIndex = result.meldIndex!;
      _handleDraggedMeldAddition(ownerIndex, meldIndex, handIndexes, position);
      return;
    }
    if (result.type == DropTargetType.meldArea) {
      if (result.ownerPlayerIndex != 0) return;
      final insertionIndex =
          _horizontalMeldInsertionTarget(position)?.insertionIndex ??
          _newMeldIndexForPosition(position);
      var success = false;
      MeldArrangementStatus? failureStatus;
      setState(() {
        final creation = gameService.createMeldResult(
          handIndexes,
          insertionIndex: insertionIndex,
        );
        success = creation.success;
        failureStatus = creation.status;
        if (success) selectedCardIndexes.clear();
      });
      if (!success) _showMeldRejection(status: failureStatus);
    }
  }

  int _newMeldIndexForPosition(Offset position) {
    for (int index = 0; index < playerMeldKeys.length; index++) {
      final rect = DragDropService.getGlobalRect(playerMeldKeys[index]);
      if (rect != null && position.dx < rect.center.dx) {
        return index;
      }
    }
    return playerMeldKeys.length;
  }

  HorizontalMeldInsertionTarget? _horizontalMeldInsertionTarget(
    Offset position,
  ) {
    if (meldOrientation != MeldOrientation.horizontal ||
        playerMeldKeys.isEmpty) {
      return null;
    }
    final areaRect = DragDropService.getGlobalRect(playerMeldAreaKey);
    if (areaRect == null) return null;
    final meldRects = [
      for (final key in playerMeldKeys)
        DragDropService.getGlobalRect(key),
    ];
    if (meldRects.any((rect) => rect == null)) return null;
    return DragDropService.findHorizontalMeldInsertionTarget(
      position: position,
      areaRect: areaRect,
      meldRects: meldRects.cast<Rect>(),
    );
  }

  Widget _buildDrawPile(CardGeometry geometry) {
    final topCard = widget.game.deck.cards.isEmpty
        ? null
        : widget.game.deck.cards.last;
    return GestureDetector(
      key: drawPileKey,
      onTap: widget.game.currentPlayerIndex != 0
          ? null
          : () {
              if (_isLeaving || _isReplacingGame) return;
              if (!widget.game.canDraw()) {
                if (_openingIsIncomplete) {
                  _showOpeningWarning(incompleteOpening: true);
                }
                return;
              }
              setState(() {
                gameService.drawFromDeck();
              });
            },
      child: Container(
        key: const ValueKey('draw-pile'),
        width: geometry.cardFootprintWidth,
        height: geometry.cardHeight,
        decoration: BoxDecoration(
          color: topCard == null
              ? Colors.grey
              : topCard.deck == CardDeck.red
                  ? Colors.red
                  : Colors.blue,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Text(
            'DRAW\n(${widget.game.deck.cards.length})',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscardPile(CardGeometry geometry) {
    final visibleDiscard = _hideDiscardDuringAiPickup
        ? null
        : _preservedDiscardDuringAiDiscard ??
            (widget.game.discardPile.isEmpty
                ? null
                : widget.game.discardPile.last);
    return GestureDetector(
      key: discardPileKey,
      onTap: () {
        if (_isLeaving || _isReplacingGame) return;
        final player = widget.game.players.first;

        setState(() {
          if (selectedCardIndexes.length == 1 &&
              widget.game.currentPlayerIndex == 0) {
            if (!widget.game.canDiscard()) {
              if (_openingIsIncomplete) {
                _showOpeningWarning(incompleteOpening: true);
              } else {
                _showDrawFirstWarning();
              }
              return;
            }
            final index = selectedCardIndexes.first;
            final card = player.hand[index];

            if (gameService.discardCard(card)) {
              selectedCardIndexes.clear();

              _playAiTurn();
            }

            return;
          }

          if (selectedCardIndexes.isEmpty &&
              widget.game.currentPlayerIndex == 0 &&
              widget.game.canDraw()) {
            if (!gameService.drawFromDiscard() &&
                gameService.lastDiscardPickupResult ==
                    DiscardPickupResult.openingUnavailable) {
              _showDiscardOpeningRequiredWarning();
            }
          } else if (selectedCardIndexes.isEmpty &&
              widget.game.currentPlayerIndex == 0 &&
              !widget.game.canDraw() &&
              _openingIsIncomplete) {
            _showOpeningWarning(incompleteOpening: true);
          }
        });
      },
      child: Container(
        key: const ValueKey('discard-pile-hit-area'),
        width: geometry.cardFootprintWidth,
        height: geometry.cardHeight,
        decoration: BoxDecoration(
          color: visibleDiscard == null
              ? Colors.red
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: visibleDiscard == null
              ? const Text(
                  'DISCARD',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                )
                : Opacity(
                    opacity: _preservedDiscardDuringAiDiscard != null ||
                            !_animatingCardIds.contains(visibleDiscard.id)
                        ? 1
                        : 0,
                    child: CardWidget(
                      card: visibleDiscard,
                      selected: false,
                      geometry: geometry,
                    ),
                  ),
        ),
      ),
    );
  }

  void _playAiTurn() {
    if (_isLeaving ||
        _isReplacingGame ||
        _isAiSequenceRunning ||
        widget.game.phase != GamePhase.playing ||
        widget.game.currentPlayerIndex == 0) {
      return;
    }
    final generation = _aiGeneration;
    final expectedPlayerIndex = widget.game.currentPlayerIndex;
    _aiTimer?.cancel();
    _aiTimer = Timer(const Duration(seconds: 1), () {
      _aiTimer = null;
      if (!mounted ||
          _isLeaving ||
          _isReplacingGame ||
          generation != _aiGeneration ||
          widget.game.phase != GamePhase.playing ||
          widget.game.currentPlayerIndex != expectedPlayerIndex ||
          widget.game.currentPlayerIndex == 0) {
        return;
      }

      unawaited(_runAiTurn(generation, expectedPlayerIndex));
    });
  }

  bool _isCurrentAiTurn(int generation, int playerIndex) =>
      mounted &&
      !_isLeaving &&
      !_isReplacingGame &&
      generation == _aiGeneration &&
      widget.game.phase == GamePhase.playing &&
      widget.game.currentPlayerIndex == playerIndex &&
      playerIndex != 0;

  bool _isAiGenerationActive(int generation) =>
      mounted &&
      !_isLeaving &&
      !_isReplacingGame &&
      generation == _aiGeneration;

  Future<void> _runAiTurn(int generation, int playerIndex) async {
    if (!_isCurrentAiTurn(generation, playerIndex)) return;
    final plan = aiService.planTurn();
    final beforeActions = plan.stateBeforeActions;
    if (beforeActions == null) {
      await _persistGame();
      if (_isCurrentAiTurn(generation, playerIndex)) _playAiTurn();
      return;
    }

    setState(() {
      widget.game.restoreFrom(beforeActions);
      _isAiSequenceRunning = plan.actions.isNotEmpty;
    });

    for (final action in plan.actions) {
      if (!_isCurrentAiTurn(generation, playerIndex)) break;
      final handKey = _opponentHandAreaKeyFor(playerIndex);
      final handRect = DragDropService.getGlobalRect(handKey);
      final ownerIndex = action.ownerPlayerIndex;
      final handSourceRects = <int, Rect>{};
      for (final id in action.cardIds) {
        final cardRect = DragDropService.getGlobalRect(
          _handCardKeyFor(playerIndex, id),
        );
        if (cardRect != null) handSourceRects[id] = cardRect;
      }
      final drawSourceRect = action.kind == AiTurnActionKind.draw
          ? DragDropService.getGlobalRect(
              action.drawSource == AiDrawSource.discard
                  ? discardPileKey
                  : drawPileKey,
            )
          : null;
      final recoveredJokerSourceRects = <int, Rect>{};
      final beforeMeldRect = action.recoveredJokerIds.isNotEmpty &&
              ownerIndex != null &&
              action.meldIndex != null &&
              action.meldIndex! < _meldKeysForOwner(ownerIndex).length
          ? DragDropService.getGlobalRect(
              _meldKeysForOwner(ownerIndex)[action.meldIndex!],
            )
          : null;
      if (ownerIndex != null && action.meldIndex != null &&
          action.meldIndex! < widget.game.players[ownerIndex].melds.length) {
        final oldMeld = widget.game.players[ownerIndex].melds[action.meldIndex!];
        final cardKeys = _meldCardKeysForOwner(ownerIndex);
        if (action.meldIndex! < cardKeys.length) {
          for (final id in action.recoveredJokerIds) {
            final cardIndex = oldMeld.cards.indexWhere((card) => card.id == id);
            if (cardIndex >= 0 && cardIndex < cardKeys[action.meldIndex!].length) {
              final cardRect = DragDropService.getGlobalRect(
                cardKeys[action.meldIndex!][cardIndex],
              );
              if (cardRect != null) recoveredJokerSourceRects[id] = cardRect;
            }
          }
        }
      }

      setState(() {
        if (action.kind == AiTurnActionKind.discard) {
          _preservedDiscardDuringAiDiscard = widget.game.discardPile.isEmpty
              ? null
              : widget.game.discardPile.last;
        } else if (action.kind == AiTurnActionKind.draw &&
            action.drawSource == AiDrawSource.discard) {
          _hideDiscardDuringAiPickup = true;
        }
        _animatingCardIds
          ..addAll(action.cardIds)
          ..addAll(action.recoveredJokerIds);
        widget.game.restoreFrom(action.stateAfter);
      });

      await WidgetsBinding.instance.endOfFrame;
      if (!_isAiGenerationActive(generation)) break;

      Rect? destinationRect;
      if (action.kind == AiTurnActionKind.discard) {
        destinationRect = DragDropService.getGlobalRect(discardPileKey);
      } else if (ownerIndex != null && action.meldIndex != null) {
        final keys = _meldKeysForOwner(ownerIndex);
        if (action.meldIndex! < keys.length) {
          destinationRect = DragDropService.getGlobalRect(keys[action.meldIndex!]);
        }
        destinationRect ??= DragDropService.getGlobalRect(
          _areaKeyForOwner(ownerIndex),
        );
      }
      final handDestination = DragDropService.getGlobalRect(handKey);
      Rect? handCardRectFor(int id) =>
          DragDropService.getGlobalRect(_handCardKeyFor(playerIndex, id));
      Rect handSlotFor(int id) =>
          handCardRectFor(id) ?? handDestination ?? handRect ?? Rect.zero;
      double? unrotatedCardWidthFromRect(Rect? rect) => rect == null
          ? null
          : CardGeometry.faceWidthFromOuterRect(rect);
      final movements = <_AiCardMovement>[];
      if (action.kind == AiTurnActionKind.draw &&
          drawSourceRect != null &&
          handRect != null) {
        final card = _cardById(action.stateAfter, action.cardIds.single);
        if (card != null) {
          final handCardRect = handCardRectFor(card.id);
          movements.add(_AiCardMovement(
            card: card,
            from: drawSourceRect,
            to: handSlotFor(card.id),
            revealOnArrival: false,
            showFaceDuringMovement: action.drawSource == AiDrawSource.discard,
            startCardWidth: unrotatedCardWidthFromRect(drawSourceRect),
            endCardWidth: unrotatedCardWidthFromRect(handCardRect),
          ));
        }
      }
      if (handRect != null && destinationRect != null) {
        for (final id in action.cardIds) {
          final card = _cardById(action.stateAfter, id);
          if (card != null) {
            var cardDestination = destinationRect;
            var destinationQuarterTurns = 0;
            double? destinationCardWidth;
            var destinationCornerLayout = CardCornerLayout.vertical;
            if (ownerIndex != null && action.meldIndex != null) {
              final meld = action.stateAfter.players[ownerIndex]
                  .melds[action.meldIndex!];
              final cardIndex = meld.cards.indexWhere((item) => item.id == id);
              final cardKeys = _meldCardKeysForOwner(ownerIndex);
              if (cardIndex >= 0 && action.meldIndex! < cardKeys.length &&
                  cardIndex < cardKeys[action.meldIndex!].length) {
                final renderedCardRect = DragDropService.getGlobalRect(
                  cardKeys[action.meldIndex!][cardIndex],
                );
                if (renderedCardRect != null) {
                  cardDestination = renderedCardRect;
                  destinationQuarterTurns = seatForPlayer(
                    playerCount: widget.game.players.length,
                    playerIndex: ownerIndex,
                  ).meldQuarterTurns;
                  destinationCardWidth = CardGeometry.faceWidthFromOuterRect(
                    renderedCardRect,
                    quarterTurns: destinationQuarterTurns,
                  );
                  destinationCornerLayout = meldOrientation == MeldOrientation.vertical
                      ? CardCornerLayout.horizontal
                      : CardCornerLayout.vertical;
                }
              }
            }
            movements.add(_AiCardMovement(
              card: card,
              from: handSourceRects[id] ?? handRect,
              to: cardDestination,
              revealOnArrival: true,
              spreadAtDestination: false,
              spreadAtSource: handSourceRects[id] == null,
              startCardWidth: unrotatedCardWidthFromRect(handSourceRects[id]),
              endRotationQuarterTurns: destinationQuarterTurns,
              endCardWidth: destinationCardWidth,
              endCornerLayout: destinationCornerLayout,
            ));
          }
        }
      }
      if (beforeMeldRect != null && handDestination != null) {
        for (final id in action.recoveredJokerIds) {
          final card = _cardById(action.stateAfter, id);
          if (card != null) {
            final jokerDestination = handSlotFor(id);
            final handCardRect = handCardRectFor(id);
            movements.add(_AiCardMovement(
              card: card,
              from: recoveredJokerSourceRects[id] ?? beforeMeldRect,
              to: jokerDestination,
              revealOnArrival: false,
              spreadAtSource: recoveredJokerSourceRects[id] == null,
              spreadAtDestination: handCardRect == null,
              startRotationQuarterTurns: ownerIndex == null
                  ? 0
                  : seatForPlayer(
                      playerCount: widget.game.players.length,
                      playerIndex: ownerIndex,
                    ).meldQuarterTurns,
              startCardWidth: recoveredJokerSourceRects[id] == null
                  ? null
                  : CardGeometry.faceWidthFromOuterRect(
                      recoveredJokerSourceRects[id]!,
                      quarterTurns: ownerIndex == null
                          ? 0
                          : seatForPlayer(
                              playerCount: widget.game.players.length,
                              playerIndex: ownerIndex,
                            ).meldQuarterTurns,
                    ),
              startCornerLayout: meldOrientation == MeldOrientation.vertical
                  ? CardCornerLayout.horizontal
                  : CardCornerLayout.vertical,
              endCardWidth: unrotatedCardWidthFromRect(handCardRect),
            ));
          }
        }
      }

      final completed = await _animateAiAction(movements);
      if (!mounted) return;
      if (!completed) break;
      setState(() {
        _animatingCardIds
          ..removeAll(action.cardIds)
          ..removeAll(action.recoveredJokerIds);
        if (action.kind == AiTurnActionKind.discard) {
          _preservedDiscardDuringAiDiscard = null;
        } else if (action.kind == AiTurnActionKind.draw &&
            action.drawSource == AiDrawSource.discard) {
          _hideDiscardDuringAiPickup = false;
        }
      });
    }

    if (!mounted) return;
    final stillCurrent = _isAiGenerationActive(generation);
    setState(() {
      if (stillCurrent) widget.game.restoreFrom(plan.finalState);
      _isAiSequenceRunning = false;
      _animatingCardIds.clear();
      _preservedDiscardDuringAiDiscard = null;
      _hideDiscardDuringAiPickup = false;
    });
    if (!stillCurrent) return;
    await _persistGame();
    if (mounted &&
        generation == _aiGeneration &&
        widget.game.phase == GamePhase.playing &&
        widget.game.currentPlayerIndex != 0) {
      _playAiTurn();
    }
  }

  CardModel? _cardById(Game state, int id) {
    for (final player in state.players) {
      for (final card in player.hand) {
        if (card.id == id) return card;
      }
      for (final meld in player.melds) {
        for (final card in meld.cards) {
          if (card.id == id) return card;
        }
      }
    }
    for (final card in state.discardPile) {
      if (card.id == id) return card;
    }
    return null;
  }

  Future<bool> _animateAiAction(List<_AiCardMovement> movements) async {
    if (movements.isEmpty ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      return true;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayObject = overlay.context.findRenderObject();
    if (overlayObject is! RenderBox || !overlayObject.hasSize) return true;

    Rect localRect(Rect global) {
      final corners = [
        overlayObject.globalToLocal(global.topLeft),
        overlayObject.globalToLocal(global.topRight),
        overlayObject.globalToLocal(global.bottomLeft),
        overlayObject.globalToLocal(global.bottomRight),
      ];
      var left = corners.first.dx;
      var right = left;
      var top = corners.first.dy;
      var bottom = top;
      for (final point in corners.skip(1)) {
        if (point.dx < left) left = point.dx;
        if (point.dx > right) right = point.dx;
        if (point.dy < top) top = point.dy;
        if (point.dy > bottom) bottom = point.dy;
      }
      return Rect.fromLTRB(left, top, right, bottom);
    }

    _activeAiMovements = [
      for (final movement in movements)
        _AiCardMovement(
          card: movement.card,
          from: localRect(movement.from),
          to: localRect(movement.to),
          revealOnArrival: movement.revealOnArrival,
          showFaceDuringMovement: movement.showFaceDuringMovement,
          spreadAtSource: movement.spreadAtSource,
          spreadAtDestination: movement.spreadAtDestination,
          startRotationQuarterTurns: movement.startRotationQuarterTurns,
          endRotationQuarterTurns: movement.endRotationQuarterTurns,
          startCardWidth: movement.startCardWidth,
          endCardWidth: movement.endCardWidth,
          startCornerLayout: movement.startCornerLayout,
          endCornerLayout: movement.endCornerLayout,
        ),
    ];
    final controller = AnimationController(
      vsync: this,
      duration: widget.aiActionDuration,
    );
    _aiActionController = controller;
    _aiMovementEntry = OverlayEntry(builder: _buildAiMovementOverlay);
    overlay.insert(_aiMovementEntry!);
    try {
      await controller.forward().orCancel;
      return true;
    } on TickerCanceled {
      return false;
    } finally {
      _removeAiMovementOverlay();
      if (identical(_aiActionController, controller)) {
        _aiActionController = null;
        controller.dispose();
      }
      _activeAiMovements = const [];
    }
  }

  Widget _buildAiMovementOverlay(BuildContext context) {
    final controller = _aiActionController;
    if (controller == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = Curves.easeInOutCubic.transform(controller.value);
        final count = _activeAiMovements.length;
        return IgnorePointer(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var index = 0; index < count; index++)
                _buildMovingCard(_activeAiMovements[index], index, count, t),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMovingCard(
    _AiCardMovement movement,
    int index,
    int count,
    double t,
  ) {
    double fittedWidth(double? width, Rect fallback) => (width ??
            fallback.width.clamp(24.0, 56.0).toDouble())
        .clamp(1.0, CardGeometry.maxCardWidth)
        .toDouble();
    var startQuarterTurns = movement.startRotationQuarterTurns % 4;
    var endQuarterTurns = movement.endRotationQuarterTurns % 4;
    if (startQuarterTurns == 3) startQuarterTurns = -1;
    if (endQuarterTurns == 3) endQuarterTurns = -1;
    final quarterTurns = startQuarterTurns +
        (endQuarterTurns - startQuarterTurns) * t;
    final startWidth = fittedWidth(movement.startCardWidth, movement.from);
    final endWidth = fittedWidth(movement.endCardWidth, movement.to);
    final cardWidth = startWidth + (endWidth - startWidth) * t;
    final cardHeight = cardWidth * CardGeometry.cardAspectRatio;
    final geometry = CardGeometry.fromWidth(
      cardWidth,
      allowBelowMinimum: true,
    );
    final cardOuterWidth = geometry.cardFootprintWidth;
    final spread = (index - (count - 1) / 2) * 20.0;
    final fromCenter = movement.from.center +
        (movement.spreadAtSource ? Offset(spread, 0) : Offset.zero);
    final toCenter = movement.to.center +
        (movement.spreadAtDestination ? Offset(spread, 0) : Offset.zero);
    final center = Offset.lerp(fromCenter, toCenter, t)!;
    final angle = quarterTurns * math.pi / 2;
    final visualBounds = geometry.rotatedOuterBounds(angle);
    final showFace = kDebugMode && _showOpponentCards ||
        movement.showFaceDuringMovement ||
        (movement.revealOnArrival && t >= .78);
    return Positioned(
      left: center.dx - visualBounds.width / 2,
      top: center.dy - visualBounds.height / 2,
      width: visualBounds.width,
      height: visualBounds.height,
      child: Center(
        key: ValueKey('ai-moving-card-${movement.card.id}'),
        child: OverflowBox(
          minWidth: cardOuterWidth,
          maxWidth: cardOuterWidth,
          minHeight: cardHeight,
          maxHeight: cardHeight,
          alignment: Alignment.center,
          child: Transform.rotate(
            angle: angle,
            child: showFace
                ? DefaultTextStyle.merge(
                    style: const TextStyle(color: Colors.black),
                    child: CardWidget(
                      card: movement.card,
                      selected: false,
                      geometry: geometry,
                      cornerLayout: t < .5
                          ? movement.startCornerLayout
                          : movement.endCornerLayout,
                      geometryAnimationDuration: Duration.zero,
                    ),
                  )
                : CardBackWidget(
                    geometry: geometry,
                    deck: movement.card.deck,
                  ),
          ),
        ),
      ),
    );
  }

  void _removeAiMovementOverlay() {
    _aiMovementEntry?.remove();
    _aiMovementEntry?.dispose();
    _aiMovementEntry = null;
  }

  void _cancelAiAnimation() {
    _isAiSequenceRunning = false;
    _removeAiMovementOverlay();
    final controller = _aiActionController;
    _aiActionController = null;
    controller?.stop(canceled: true);
    controller?.dispose();
    _activeAiMovements = const [];
    _animatingCardIds.clear();
    _preservedDiscardDuringAiDiscard = null;
    _hideDiscardDuringAiPickup = false;
  }
}

class _AiCardMovement {
  final CardModel card;
  final Rect from;
  final Rect to;
  final bool revealOnArrival;
  final bool showFaceDuringMovement;
  final bool spreadAtSource;
  final bool spreadAtDestination;
  final int startRotationQuarterTurns;
  final int endRotationQuarterTurns;
  final double? startCardWidth;
  final double? endCardWidth;
  final CardCornerLayout startCornerLayout;
  final CardCornerLayout endCornerLayout;

  const _AiCardMovement({
    required this.card,
    required this.from,
    required this.to,
    required this.revealOnArrival,
    this.showFaceDuringMovement = false,
    this.spreadAtSource = true,
    this.spreadAtDestination = true,
    this.startRotationQuarterTurns = 0,
    this.endRotationQuarterTurns = 0,
    this.startCardWidth,
    this.endCardWidth,
    this.startCornerLayout = CardCornerLayout.vertical,
    this.endCornerLayout = CardCornerLayout.vertical,
  });
}
