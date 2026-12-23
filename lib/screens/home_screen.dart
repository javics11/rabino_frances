import 'package:flutter/material.dart';

import '../models/game_state.dart';
import '../services/game_factory.dart';
import '../services/game_persistence.dart';
import '../services/player_name_settings.dart';
import 'game_screen.dart';
import 'dealer_selection_screen.dart';
import 'settings_screen.dart';

enum GameDifficulty { easy, normal, master }

class HomeScreen extends StatefulWidget {
  final GamePersistence persistence;
  final PlayerNameSettingsPersistence playerNameSettings;

  const HomeScreen({
    super.key,
    this.persistence = const SharedPreferencesGamePersistence(),
    this.playerNameSettings = const SharedPreferencesPlayerNameSettings(),
  });
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const supportedPlayerCounts = [2, 3, 4];
  int selectedPlayerCount = 2;
  GameDifficulty selectedDifficulty = GameDifficulty.easy;
  bool? hasSavedGame;
  bool _homeActionInProgress = false;

  @override
  void initState() { super.initState(); _refreshSavedGame(); }

  Future<void> _refreshSavedGame() async {
    final available = await widget.persistence.hasSavedGame();
    if (mounted) setState(() => hasSavedGame = available);
  }

  Future<void> _startNewGame() async {
    if (_homeActionInProgress) return;
    setState(() => _homeActionInProgress = true);
    try {
      if (await widget.persistence.hasSavedGame()) {
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('¿Empezar una nueva partida?'),
            content: const Text(
              'Ya tienes una partida guardada. Si empiezas una nueva, '
              'perderás el progreso de la partida anterior.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Nueva partida'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }

      final names = await widget.playerNameSettings.load();
      final game = GameFactory.createDealerSelectionGame(
        playerCount: selectedPlayerCount,
        names: names,
      );
      await widget.persistence.saveGame(game);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DealerSelectionScreen(
          game: game,
          persistence: widget.persistence,
          playerNameSettings: widget.playerNameSettings,
        ),
      ));
      if (mounted) await _refreshSavedGame();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar la nueva partida: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _homeActionInProgress = false);
    }
  }

  Future<void> _continueGame() async {
    if (_homeActionInProgress) return;
    setState(() => _homeActionInProgress = true);
    try {
      final game = await widget.persistence.loadGame();
      if (!mounted) return;
      if (game == null) {
        setState(() => hasSavedGame = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo cargar la partida guardada.')),
        );
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => game.phase == GamePhase.dealerSelection ||
                (game.phase == GamePhase.readyForNextMatch &&
                    game.dealerSelection != null)
            ? DealerSelectionScreen(
                game: game,
                persistence: widget.persistence,
                playerNameSettings: widget.playerNameSettings,
              )
            : GameScreen(
                game: game,
                persistence: widget.persistence,
                playerNameSettings: widget.playerNameSettings,
              ),
      ));
      if (mounted) await _refreshSavedGame();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo cargar la partida guardada: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _homeActionInProgress = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Rabino Francés', textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 32),
                    ElevatedButton(
                      key: const ValueKey('new-game-button'),
                      onPressed: _homeActionInProgress ? null : _startNewGame,
                      child: const Text('Nueva partida'),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      key: const ValueKey('continue-game-button'),
                      onPressed: hasSavedGame == true && !_homeActionInProgress
                          ? _continueGame
                          : null,
                      child: const Text('Continuar partida'),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Dificultad',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<GameDifficulty>(
                      key: const ValueKey('difficulty-selector'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: GameDifficulty.easy,
                          label: Text('Fácil'),
                        ),
                        ButtonSegment(
                          value: GameDifficulty.normal,
                          label: Text('Normal'),
                          enabled: false,
                        ),
                        ButtonSegment(
                          value: GameDifficulty.master,
                          label: Text('Maestro'),
                          enabled: false,
                        ),
                      ],
                      selected: {selectedDifficulty},
                      onSelectionChanged: (selection) {
                        if (selection.contains(GameDifficulty.easy)) {
                          setState(() {
                            selectedDifficulty = GameDifficulty.easy;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 24),
                    DropdownButtonFormField<int>(
                      key: const ValueKey('player-count-selector'),
                      initialValue: selectedPlayerCount,
                      decoration: const InputDecoration(
                        labelText: 'Número de jugadores',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final count in supportedPlayerCounts)
                          DropdownMenuItem(value: count, child: Text('$count')),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => selectedPlayerCount = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const ValueKey('settings-button'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SettingsScreen(
                            persistence: widget.playerNameSettings,
                          ),
                        ),
                      ),
                      child: const Text('Ajustes'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
