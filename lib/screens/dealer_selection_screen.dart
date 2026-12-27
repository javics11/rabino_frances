import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../models/dealer_selection.dart';
import '../models/game.dart';
import '../models/game_state.dart';
import '../services/game_persistence.dart';
import '../services/player_name_settings.dart';
import '../widgets/card_back_widget.dart';
import '../widgets/card_geometry.dart';
import '../widgets/card_widget.dart';
import '../widgets/meld_orientation.dart';
import 'game_screen.dart';

const Duration dealerSelectionTransitionDelay = Duration(seconds: 2);

const bool _logSaveStackTraces = bool.fromEnvironment(
  'LOG_SAVE_STACK_TRACES',
  defaultValue: false,
);

class DealerSelectionScreen extends StatefulWidget {
  final Game game;
  final GamePersistence persistence;
  final MeldOrientation initialMeldOrientation;
  final PlayerNameSettingsPersistence playerNameSettings;
  final void Function(String message)? onPersistenceError;

  const DealerSelectionScreen({
    super.key,
    required this.game,
    this.persistence = const SharedPreferencesGamePersistence(),
    this.initialMeldOrientation = MeldOrientation.vertical,
    this.playerNameSettings = const SharedPreferencesPlayerNameSettings(),
    this.onPersistenceError,
  });

  @override
  State<DealerSelectionScreen> createState() => _DealerSelectionScreenState();
}

class _DealerSelectionScreenState extends State<DealerSelectionScreen> {
  String _message = 'Elige una carta para decidir qui\u00e9n reparte.';
  bool _waitingForTieBreak = false;
  Timer? _aiTimer;
  Timer? _transitionTimer;
  Future<void> _pendingSave = Future<void>.value();
  int _generation = 0;
  bool _isLeaving = false;
  bool _allowPop = false;
  bool _transitionRetryAvailable = false;
  bool _transitionInProgress = false;

  DealerSelectionState? get selection => widget.game.dealerSelection;

  @override
  void initState() {
    super.initState();
    if (widget.game.phase == GamePhase.readyForNextMatch &&
        widget.game.dealerIndex != null) {
      _message = '¡${widget.game.players[widget.game.dealerIndex!].name} '
          'ser\u00e1 el repartidor!';
      _scheduleFirstMatchTransition();
    }
    final selection = widget.game.dealerSelection!;
    final humanMustDraw = selection.eligiblePlayerIndices.contains(0) &&
        !selection.currentRoundDraws.containsKey(0);
    if (!humanMustDraw) {
      _scheduleAiSelections(const Duration(seconds: 1));
    }
  }

  @override
  void dispose() {
    _generation++;
    _aiTimer?.cancel();
    _transitionTimer?.cancel();
    super.dispose();
  }

  Future<bool> _saveGame() {
    final snapshot = widget.game.deepCopy();
    final save = _pendingSave.then((_) async {
      try {
        await widget.persistence.saveGame(snapshot);
        return true;
      } catch (error, stackTrace) {
        final message = _logSaveStackTraces
            ? 'Failed to save dealer selection: $error\n$stackTrace'
            : 'Failed to save dealer selection: $error';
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

  Future<void> _leaveToMenu() async {
    if (_isLeaving || _transitionInProgress) {
      return;
    }
    _isLeaving = true;
    _generation++;
    _transitionTimer?.cancel();
    _transitionTimer = null;
    _aiTimer?.cancel();
    if (mounted) {
      setState(() {});
    }
    final navigator = Navigator.of(context);
    final saved = await _saveGame();
    if (!saved) {
      _isLeaving = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la partida.')),
        );
        setState(() {});
        _resumePendingWorkAfterFailedLeave();
      }
      return;
    }
    if (!mounted) {
      return;
    }
    _allowPop = true;
    setState(() {});
    navigator.pop();
  }

  void _scheduleAiSelections([Duration delay = Duration.zero]) {
    if (!mounted ||
        _isLeaving ||
        widget.game.phase != GamePhase.dealerSelection) {
      return;
    }
    _aiTimer?.cancel();
    _aiTimer = Timer(delay, _runAiSelections);
  }

  Future<void> _runAiSelections() async {
    final generation = _generation;
    if (!mounted ||
        _isLeaving ||
        generation != _generation ||
        widget.game.phase != GamePhase.dealerSelection) {
      return;
    }
    final state = selection;
    if (state == null) {
      return;
    }
    for (final playerIndex in List<int>.of(state.eligiblePlayerIndices)) {
      if (playerIndex == 0 || state.currentRoundDraws.containsKey(playerIndex)) {
        continue;
      }
      if (state.remainingCards.isEmpty) {
        return;
      }
      if (!_drawCard(
        playerIndex,
        cardIndex: Random().nextInt(state.remainingCards.length),
      )) {
        return;
      }
      if (!mounted || generation != _generation) return;
      if (widget.game.phase == GamePhase.dealerSelection) {
        _scheduleAiSelections(const Duration(seconds: 1));
      }
      return;
    }
  }

  bool _drawCard(int playerIndex, {int? cardIndex}) {
    if (_isLeaving || widget.game.phase != GamePhase.dealerSelection) {
      return false;
    }
    final beforeRound = selection?.roundNumber;
    final beforeDrawCount = selection?.draws.length;
    final beforeRemaining = selection?.remainingCards.length;
    final success = widget.game.drawDealerSelectionCard(
      playerIndex,
      cardIndex: cardIndex,
    );
    if (!success) return false;

    final state = selection!;
    final restarted = state.roundNumber == 1 &&
        state.draws.isEmpty &&
        (beforeDrawCount ?? 0) > 0;
    final tied = !restarted &&
        beforeRound != null &&
        state.roundNumber > beforeRound &&
        state.currentRoundDraws.isEmpty;
    if (restarted) {
      _message = 'No quedan suficientes cartas. '
          'Se baraja de nuevo y repetimos la elecci\u00f3n.';
      _waitingForTieBreak = false;
    } else if (tied) {
      _message = '¡Empate! Los jugadores con la carta m\u00e1s alta '
          'vuelven a elegir.';
      _waitingForTieBreak = true;
    } else if (state.currentRoundComplete && state.draws.isNotEmpty) {
      _message = 'Todos han elegido. ¡Vamos a descubrir las cartas!';
    } else if (beforeRemaining != null) {
      _message = 'Los dem\u00e1s jugadores est\u00e1n eligiendo sus cartas…';
    }
    _saveGame();
    if (widget.game.phase == GamePhase.readyForNextMatch &&
        widget.game.dealerIndex != null) {
      _message = '¡${widget.game.players[widget.game.dealerIndex!].name} '
          'ser\u00e1 el repartidor!';
    }
    if (mounted) setState(() {});
    if (widget.game.phase == GamePhase.readyForNextMatch) {
      _scheduleFirstMatchTransition();
    } else if ((tied || restarted) &&
        !(state.eligiblePlayerIndices.contains(0) &&
            !state.currentRoundDraws.containsKey(0))) {
      _scheduleAiSelections(const Duration(seconds: 1));
    }
    return true;
  }

  void _scheduleFirstMatchTransition() {
    if (_isLeaving ||
        _transitionRetryAvailable ||
        _transitionInProgress ||
        _transitionTimer != null) {
      return;
    }
    _transitionTimer = Timer(dealerSelectionTransitionDelay, () async {
      _transitionTimer = null;
      if (!mounted ||
          _isLeaving ||
          _transitionInProgress ||
          widget.game.phase != GamePhase.readyForNextMatch) {
        return;
      }
      _transitionInProgress = true;
      final beforeTransition = widget.game.deepCopy();
      widget.game.startFirstMatch();
      final saved = await _saveGame();
      _transitionInProgress = false;
      if (!saved) {
        widget.game.restoreFrom(beforeTransition);
        _transitionRetryAvailable = true;
        _message = 'La partida está lista para comenzar. Vuelve a intentarlo.';
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo guardar la partida.')),
          );
        }
        return;
      }
      if (!mounted || _isLeaving) {
        return;
      }
      _transitionRetryAvailable = false;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => GameScreen(
            game: widget.game,
            initialMeldOrientation: widget.initialMeldOrientation,
            persistence: widget.persistence,
            playerNameSettings: widget.playerNameSettings,
          ),
        ),
      );
    });
  }

  void _retryFirstMatchTransition() {
    if (!_transitionRetryAvailable || _isLeaving || _transitionInProgress) {
      return;
    }
    _transitionRetryAvailable = false;
    setState(() {});
    _scheduleFirstMatchTransition();
  }

  void _resumePendingWorkAfterFailedLeave() {
    if (!mounted || _isLeaving || _transitionRetryAvailable) return;
    if (widget.game.phase == GamePhase.readyForNextMatch &&
        widget.game.dealerIndex != null) {
      _scheduleFirstMatchTransition();
      return;
    }
    if (widget.game.phase != GamePhase.dealerSelection) return;
    final state = selection;
    if (state == null) return;
    final humanMustDraw = state.eligiblePlayerIndices.contains(0) &&
        !state.currentRoundDraws.containsKey(0);
    final aiSelectionPending = state.eligiblePlayerIndices.any(
      (playerIndex) =>
          playerIndex != 0 && !state.currentRoundDraws.containsKey(playerIndex),
    );
    if (!humanMustDraw && aiSelectionPending) {
      _scheduleAiSelections(const Duration(seconds: 1));
    }
  }

  Map<int, DealerSelectionDraw> get _visibleDraws {
    final state = selection;
    if (state == null) return {};
    if (state.currentRoundDraws.isNotEmpty) {
      return {
        for (final entry in state.currentRoundDraws.entries)
          entry.key: DealerSelectionDraw(
            playerIndex: entry.key,
            roundNumber: state.roundNumber,
            card: entry.value,
          ),
      };
    }
    if (state.currentRoundDraws.isNotEmpty) return {};
    final previousRound = state.roundNumber - 1;
    return {
      for (final draw in state.draws.where(
        (draw) => draw.roundNumber == previousRound,
      ))
        draw.playerIndex: draw,
    };
  }

  Widget _playerCard(int playerIndex, CardGeometry geometry) {
    final draw = _visibleDraws[playerIndex];
    if (draw == null) {
      return CardBackWidget(
        key: ValueKey('dealer-card-back-$playerIndex'),
        geometry: geometry,
      );
    }
    return CardWidget(
      key: ValueKey('dealer-card-revealed-$playerIndex'),
      card: draw.card,
      selected: false,
      geometry: geometry,
    );
  }

  Widget _selectionPile(CardGeometry geometry) {
    final state = selection!;
    final canChoose = state.remainingCards.isNotEmpty &&
        state.eligiblePlayerIndices.contains(0) &&
        !state.currentRoundDraws.containsKey(0) &&
        widget.game.phase == GamePhase.dealerSelection;
    return GestureDetector(
      key: const ValueKey('dealer-selection-pile'),
      onTap: canChoose
          ? () {
              _drawCard(
                0,
                cardIndex: Random().nextInt(state.remainingCards.length),
              );
              final updated = selection;
              final humanMustDraw =
                  updated != null &&
                  updated.eligiblePlayerIndices.contains(0) &&
                  !updated.currentRoundDraws.containsKey(0);
              if (widget.game.phase == GamePhase.dealerSelection &&
                  !humanMustDraw) {
                _scheduleAiSelections(const Duration(seconds: 1));
              }
            }
          : null,
      child: SizedBox(
        width: geometry.cardFootprintWidth + 24,
        height: geometry.cardHeight + 12,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (int offset = 2; offset >= 0; offset--)
              Transform.translate(
                offset: Offset(offset * 3, -offset * 2),
                child: CardBackWidget(geometry: geometry),
              ),
          ],
        ),
      ),
    );
  }

  Widget _playerSlot(
    int playerIndex,
    CardGeometry geometry, {
    bool nameBelow = false,
  }) {
    final name = Text(
      widget.game.players[playerIndex].name,
      textAlign: TextAlign.center,
    );
    final card = _playerCard(playerIndex, geometry);
    return KeyedSubtree(
      key: ValueKey('dealer-selection-player-$playerIndex'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: nameBelow ? [card, name] : [name, card],
      ),
    );
  }

  Widget _seatingArea(CardGeometry geometry) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final pileWidth = geometry.cardFootprintWidth + 24;
        final pileHeight = geometry.cardHeight + 12;
        final slotHeight = geometry.cardHeight + 24;
        final gap = min<double>(
          20,
          max<double>(
            4,
            (constraints.maxHeight - pileHeight - 2 * slotHeight) / 4,
          ),
        );
        final centreX = constraints.maxWidth / 2;
        final centreY = constraints.maxHeight / 2;
        final pileLeft = centreX - pileWidth / 2;
        final pileTop = centreY - pileHeight / 2;
        final top = pileTop - gap - slotHeight;
        final bottom = centreY + pileHeight / 2 + gap;
        final sideOffset = max<double>(
          0,
          pileLeft - geometry.cardFootprintWidth - gap,
        );
        final lateralTop = centreY - geometry.cardHeight / 2 -
            (slotHeight - geometry.cardHeight);
        final topPlayerIndex = widget.game.players.length == 2 ? 1 : 2;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: pileLeft,
              top: pileTop,
              child: _selectionPile(geometry),
            ),
            Positioned(
              left: centreX - geometry.cardFootprintWidth / 2,
              top: top,
              child: _playerSlot(topPlayerIndex, geometry),
            ),
            Positioned(
              left: centreX - geometry.cardFootprintWidth / 2,
              top: bottom,
              child: _playerSlot(0, geometry, nameBelow: true),
            ),
            if (widget.game.players.length == 4)
              Positioned(
                left: sideOffset,
                top: lateralTop,
                child: _playerSlot(3, geometry),
              ),
            if (widget.game.players.length >= 3)
              Positioned(
                right: sideOffset,
                top: lateralTop,
                child: _playerSlot(1, geometry),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = selection;
    if (state == null) {
      return const Scaffold(body: Center(child: Text('Selección no disponible')));
    }
    final geometry = CardGeometry.fromConstraints(
      BoxConstraints.tightFor(
        width: MediaQuery.sizeOf(context).width,
        height: MediaQuery.sizeOf(context).height,
      ),
    );
    return PopScope<void>(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _isLeaving) {
          return;
        }
        await _leaveToMenu();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Elecci\u00f3n del repartidor')),
        backgroundColor: tableSurfaceColor(),
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: _seatingArea(geometry)),
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _message,
                        key: const ValueKey('dealer-selection-message'),
                        textAlign: TextAlign.center,
                      ),
                      if (_transitionRetryAvailable)
                        ElevatedButton(
                          key: const ValueKey('retry-first-match-button'),
                          onPressed: _retryFirstMatchTransition,
                          child: const Text('Intentar de nuevo'),
                        ),
                      if (_waitingForTieBreak)
                        const Text('Contin\u00faa la elecci\u00f3n.'),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: OutlinedButton(
                    key: const ValueKey('dealer-selection-home-button'),
                    onPressed: _leaveToMenu,
                    child: const Text('Volver al men\u00fa'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
