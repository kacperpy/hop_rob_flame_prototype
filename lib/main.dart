import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
  runApp(const HopRobBootstrap());
}

class HopRobBootstrap extends StatefulWidget {
  const HopRobBootstrap({super.key});

  @override
  State<HopRobBootstrap> createState() => _HopRobBootstrapState();
}

class _HopRobBootstrapState extends State<HopRobBootstrap> {
  final ProfileRepository _repository = ProfileRepository();
  final AdService _adService = AdService();
  PlayerProfile? _profile;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final profile = await _repository.load();
    if (mounted) {
      setState(() {
        _profile = profile;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Hop Rob',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF060816),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF74E3FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: _profile == null
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : GameScreen(
              profile: _profile!,
              repository: _repository,
              adService: _adService,
            ),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.profile,
    required this.repository,
    required this.adService,
  });

  final PlayerProfile profile;
  final ProfileRepository repository;
  final AdService adService;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final HopRobGame game;

  @override
  void initState() {
    super.initState();
    game = HopRobGame(
      profile: widget.profile,
      repository: widget.repository,
      adService: widget.adService,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GameWidget<HopRobGame>(
        game: game,
        overlayBuilderMap: {
          MainMenuOverlay.id: (context, game) => MainMenuOverlay(game: game),
          HudOverlay.id: (context, game) => HudOverlay(game: game),
          GameOverOverlay.id: (context, game) => GameOverOverlay(game: game),
          SkinOverlay.id: (context, game) => SkinOverlay(game: game),
          SettingsOverlay.id: (context, game) => SettingsOverlay(game: game),
        },
        initialActiveOverlays: const [MainMenuOverlay.id],
      ),
    );
  }
}

enum ScreenState { menu, playing, gameOver, skins, settings }

enum BoostType { shield, magnet, weight }

class HopRobGame extends FlameGame {
  HopRobGame({
    required this.profile,
    required this.repository,
    required this.adService,
  });

  final PlayerProfile profile;
  final ProfileRepository repository;
  final AdService adService;
  final math.Random rng = math.Random();
  final ValueNotifier<int> uiTick = ValueNotifier<int>(0);

  ScreenState state = ScreenState.menu;
  bool _didSeed = false;

  double playerX = 0;
  double playerY = 0;
  double playerVX = 0;
  double playerVY = 0;
  double playerRadius = 16;
  int gravityDir = 1;

  bool leftHeld = false;
  bool rightHeld = false;

  int score = 0;
  double timeAlive = 0;
  double scrollSpeed = 115;
  double difficulty = 0;
  int shieldCharges = 0;
  double magnetTimer = 0;
  double weightTimer = 0;
  bool wasAdRewardApplied = false;

  final List<PlatformBand> platforms = [];
  final List<CoinPickup> coins = [];
  final List<BoostPickup> boosts = [];
  final List<FxParticle> particles = [];

  double _spawnCursorY = 0;
  int _nextPlatformId = 0;

  bool get magnetActive => magnetTimer > 0;
  bool get weightActive => weightTimer > 0;
  SkinDefinition get activeSkin => skins.firstWhere(
        (skin) => skin.id == profile.selectedSkinId,
        orElse: () => skins.first,
      );

  @override
  Color backgroundColor() => const Color(0xFF050713);

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    if (!_didSeed && size.x > 0 && size.y > 0) {
      _didSeed = true;
      _seedIdleScene();
    }
  }

  void notifyUi() => uiTick.value++;

  Future<void> persistProfile() async {
    await repository.save(profile);
    notifyUi();
  }

  void _seedIdleScene() {
    playerX = size.x * 0.5;
    playerY = size.y * 0.42;
    playerVX = 0;
    playerVY = 0;
    gravityDir = 1;
    platforms
      ..clear()
      ..addAll(_buildBands(forGameplay: false));
    coins.clear();
    boosts.clear();
    particles.clear();
  }

  void startRun() {
    state = ScreenState.playing;
    score = 0;
    timeAlive = 0;
    difficulty = 0;
    scrollSpeed = 115;
    shieldCharges = 0;
    magnetTimer = 0;
    weightTimer = 0;
    gravityDir = 1;
    playerRadius = 16;
    playerX = size.x * 0.5;
    playerY = size.y * 0.42;
    playerVX = 0;
    playerVY = 160;
    leftHeld = false;
    rightHeld = false;
    platforms
      ..clear()
      ..addAll(_buildBands(forGameplay: true));
    coins.clear();
    boosts.clear();
    particles.clear();
    _spawnCursorY = platforms.last.y + 180;
    _nextPlatformId = platforms.length;
    overlays
      ..remove(MainMenuOverlay.id)
      ..remove(GameOverOverlay.id)
      ..remove(SkinOverlay.id)
      ..remove(SettingsOverlay.id)
      ..add(HudOverlay.id);
    notifyUi();
  }

  List<PlatformBand> _buildBands({required bool forGameplay}) {
    final result = <PlatformBand>[];
    final spacing = 180.0;
    final count = 8;
    for (var i = 0; i < count; i++) {
      final y = size.y * 0.1 + i * spacing;
      result.add(_generateBand(
        y: y,
        difficulty: forGameplay ? (i * 0.03) : 0.0,
        id: i,
      ));
    }
    return result;
  }

  void openMenu() {
    state = ScreenState.menu;
    overlays
      ..remove(HudOverlay.id)
      ..remove(GameOverOverlay.id)
      ..remove(SkinOverlay.id)
      ..remove(SettingsOverlay.id)
      ..add(MainMenuOverlay.id);
    _seedIdleScene();
    notifyUi();
  }

  void openSkins() {
    state = ScreenState.skins;
    overlays
      ..remove(MainMenuOverlay.id)
      ..add(SkinOverlay.id);
    notifyUi();
  }

  void openSettings() {
    state = ScreenState.settings;
    overlays
      ..remove(MainMenuOverlay.id)
      ..add(SettingsOverlay.id);
    notifyUi();
  }

  void closePanelsToMenu() {
    state = ScreenState.menu;
    overlays
      ..remove(SkinOverlay.id)
      ..remove(SettingsOverlay.id)
      ..add(MainMenuOverlay.id);
    notifyUi();
  }

  Future<void> rewardCoinsFromAd() async {
    final rewardApplied = await adService.showRewardedCoinsAd(
      onRewardEarned: () async {
        profile.coins += 40;
        wasAdRewardApplied = true;
        await persistProfile();
      },
    );
    if (!rewardApplied && !wasAdRewardApplied) {
      profile.coins += 15;
      await persistProfile();
    }
    wasAdRewardApplied = false;
  }

  Future<void> buyOrEquipSkin(SkinDefinition skin) async {
    if (!profile.unlockedSkins.contains(skin.id)) {
      if (profile.coins < skin.cost) {
        return;
      }
      profile.coins -= skin.cost;
      profile.unlockedSkins.add(skin.id);
    }
    profile.selectedSkinId = skin.id;
    await persistProfile();
  }

  @override
  void update(double dt) {
    super.update(dt);
    _updateParticles(dt);

    if (state != ScreenState.playing) {
      _idleMotion(dt);
      return;
    }

    timeAlive += dt;
    difficulty = (score / 40).clamp(0.0, 1.0).toDouble();
    scrollSpeed = 115 + (score * 2.4).clamp(0, 95).toDouble();

    magnetTimer = math.max(0.0, magnetTimer - dt).toDouble();
    weightTimer = math.max(0.0, weightTimer - dt).toDouble();

    final accel = weightActive ? 480.0 : 760.0;
    final maxSpeed = weightActive ? 160.0 : 250.0;
    final drag = math.pow(0.90, dt * 60).toDouble();

    if (leftHeld) {
      playerVX -= accel * dt;
    }
    if (rightHeld) {
      playerVX += accel * dt;
    }
    if (!leftHeld && !rightHeld) {
      playerVX *= drag;
    }
    playerVX = playerVX.clamp(-maxSpeed, maxSpeed).toDouble();
    playerX += playerVX * dt;

    if (playerX - playerRadius < 0) {
      playerX = playerRadius;
      playerVX = math.max(110.0, playerVX.abs()).toDouble();
      _spawnRing(playerX, playerY, const Color(0xFF8BE7FF));
    } else if (playerX + playerRadius > size.x) {
      playerX = size.x - playerRadius;
      playerVX = -math.max(110.0, playerVX.abs()).toDouble();
      _spawnRing(playerX, playerY, const Color(0xFF8BE7FF));
    }

    final gravity = (weightActive ? 540.0 : 720.0) * gravityDir;
    playerVY += gravity * dt;
    final previousY = playerY;
    playerY += playerVY * dt;

    for (final band in platforms) {
      band.y -= scrollSpeed * dt;
    }
    for (final coin in coins) {
      coin.y -= scrollSpeed * dt;
    }
    for (final boost in boosts) {
      boost.y -= scrollSpeed * dt;
    }

    _handlePlatformInteractions(previousY);
    _handleCoins(dt);
    _handleBoosts();
    _despawnPastContent();
    _spawnMoreContent();

    if (playerY < -120 || playerY > size.y + 120) {
      _gameOver();
    }
  }

  void _idleMotion(double dt) {
    final wave = math.sin(timeAlive * 2.2) * 18;
    playerY = size.y * 0.42 + wave;
    timeAlive += dt;

    for (final band in platforms) {
      band.y -= 18 * dt;
      if (band.y < -40) {
        band.y = size.y + 70;
      }
    }
  }

  void _handlePlatformInteractions(double previousY) {
    for (final band in platforms) {
      if (gravityDir == 1) {
        final surfaceY = band.y;
        final crossed = previousY + playerRadius <= surfaceY &&
            playerY + playerRadius >= surfaceY;
        if (!crossed) continue;

        if (band.isInsideGap(playerX)) {
          if (!band.passedDownward) {
            band.passedDownward = true;
            _scoreBandPass();
            gravityDir = -1;
            playerVY = -math.max(playerVY.abs(), 240.0).toDouble();
            _spawnRing(playerX, surfaceY, const Color(0xFF76FFD2));
          }
        } else {
          if (band.hitTopSpike(playerX)) {
            _applySpikeHit();
            if (state != ScreenState.playing) return;
          } else {
            playerY = surfaceY - playerRadius - 0.1;
            playerVY = -(weightActive ? 275.0 : 340.0);
            _spawnBounceSparks(playerX, surfaceY, upsideDown: false);
          }
        }
      } else {
        final surfaceY = band.y + band.height;
        final crossed = previousY - playerRadius >= surfaceY &&
            playerY - playerRadius <= surfaceY;
        if (!crossed) continue;

        if (band.isInsideGap(playerX)) {
          if (!band.passedUpward) {
            band.passedUpward = true;
            _scoreBandPass();
            gravityDir = 1;
            playerVY = math.max(playerVY.abs(), 240.0).toDouble();
            _spawnRing(playerX, surfaceY, const Color(0xFF76FFD2));
          }
        } else {
          if (band.hitBottomSpike(playerX)) {
            _applySpikeHit();
            if (state != ScreenState.playing) return;
          } else {
            playerY = surfaceY + playerRadius + 0.1;
            playerVY = weightActive ? 275.0 : 340.0;
            _spawnBounceSparks(playerX, surfaceY, upsideDown: true);
          }
        }
      }
    }
  }

  void _scoreBandPass() {
    score += 1;
    if (score > profile.bestScore) {
      profile.bestScore = score;
      unawaited(repository.save(profile));
    }
    notifyUi();
  }

  void _handleCoins(double dt) {
    for (final coin in coins) {
      if (coin.collected) continue;
      if (magnetActive) {
        final dx = playerX - coin.x;
        final dy = playerY - coin.y;
        final distance = math.sqrt(dx * dx + dy * dy);
        if (distance < 150 && distance > 0.01) {
          final pull = 320 * dt;
          coin.x += dx / distance * pull;
          coin.y += dy / distance * pull;
        }
      }

      final dx = playerX - coin.x;
      final dy = playerY - coin.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance <= playerRadius + coin.radius) {
        coin.collected = true;
        profile.coins += coin.value;
        _spawnCoinBurst(coin.x, coin.y);
        unawaited(repository.save(profile));
        notifyUi();
      }
    }
  }

  void _handleBoosts() {
    for (final boost in boosts) {
      if (boost.collected) continue;
      final dx = playerX - boost.x;
      final dy = playerY - boost.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance <= playerRadius + boost.radius) {
        boost.collected = true;
        switch (boost.type) {
          case BoostType.shield:
            shieldCharges = 2;
            _spawnRing(boost.x, boost.y, const Color(0xFF78D8FF));
            break;
          case BoostType.magnet:
            magnetTimer = 9;
            _spawnRing(boost.x, boost.y, const Color(0xFFF2D86B));
            break;
          case BoostType.weight:
            weightTimer = 8;
            _spawnRing(boost.x, boost.y, const Color(0xFF9A77FF));
            break;
        }
        notifyUi();
      }
    }
  }

  void _despawnPastContent() {
    platforms.removeWhere((band) => band.y < -120);
    coins.removeWhere((coin) => coin.y < -60 || coin.collected);
    boosts.removeWhere((boost) => boost.y < -60 || boost.collected);
  }

  void _spawnMoreContent() {
    while (_spawnCursorY < size.y + 320) {
      final spacing = 165 + rng.nextDouble() * 34;
      final band = _generateBand(
        y: _spawnCursorY,
        difficulty: difficulty,
        id: _nextPlatformId++,
      );
      platforms.add(band);
      _spawnBandContent(band);
      _spawnCursorY += spacing;
    }
  }

  PlatformBand _generateBand({
    required double y,
    required double difficulty,
    required int id,
  }) {
    final sideMargin = 18.0 + rng.nextDouble() * 16;
    final minGap = 104.0 - difficulty * 24;
    final maxGap = 128.0 - difficulty * 26;
    final gapWidth = (minGap + rng.nextDouble() * (maxGap - minGap))
        .clamp(72.0, 132.0)
        .toDouble();
    final gapX = 44 + rng.nextDouble() * (size.x - 88 - gapWidth);
    final spikeChance = 0.28 + difficulty * 0.34;
    final spikeCount = rng.nextDouble() < spikeChance
        ? 1 + rng.nextInt(2 + (difficulty * 2).floor())
        : 0;

    final spikeXs = <double>[];
    for (var i = 0; i < spikeCount; i++) {
      final useLeft = rng.nextBool();
      if (useLeft && gapX - sideMargin > 40) {
        spikeXs.add(sideMargin +
            18 +
            rng.nextDouble() *
                math.max(8.0, gapX - sideMargin - 36).toDouble());
      } else if (size.x - (gapX + gapWidth) - sideMargin > 40) {
        spikeXs.add(gapX +
            gapWidth +
            18 +
            rng.nextDouble() *
                math
                    .max(8.0, size.x - (gapX + gapWidth) - sideMargin - 36)
                    .toDouble());
      }
    }

    return PlatformBand(
      id: id,
      y: y,
      x: sideMargin,
      width: size.x - sideMargin * 2,
      height: 18,
      gapStart: gapX,
      gapWidth: gapWidth,
      topSpikes: spikeXs,
      bottomSpikes: List<double>.from(spikeXs),
    );
  }

  void _spawnBandContent(PlatformBand band) {
    final floatingCoinCount = 1 + rng.nextInt(2);
    for (var i = 0; i < floatingCoinCount; i++) {
      final useGap = rng.nextDouble() < 0.6;
      final coinX = useGap
          ? band.gapStart +
              18 +
              rng.nextDouble() * math.max(16.0, band.gapWidth - 36).toDouble()
          : (rng.nextBool()
              ? band.x +
                  22 +
                  rng.nextDouble() *
                      math.max(8.0, band.gapStart - band.x - 30).toDouble()
              : band.gapStart +
                  band.gapWidth +
                  22 +
                  rng.nextDouble() *
                      math
                          .max(
                              8.0,
                              band.x +
                                  band.width -
                                  (band.gapStart + band.gapWidth) -
                                  30)
                          .toDouble());
      final coinYOffset = rng.nextBool() ? -34.0 : 42.0;
      coins.add(CoinPickup(
        x: coinX,
        y: band.y + coinYOffset,
        radius: 7,
        value: 1,
      ));
    }

    if (rng.nextDouble() < 0.16) {
      final typeRoll = rng.nextDouble();
      final type = typeRoll < 0.42
          ? BoostType.shield
          : typeRoll < 0.76
              ? BoostType.magnet
              : BoostType.weight;
      final boostX =
          band.gapStart + band.gapWidth * 0.5 + (rng.nextDouble() - 0.5) * 26;
      boosts.add(BoostPickup(
        x: boostX,
        y: band.y + (rng.nextBool() ? -56 : 60),
        radius: 11,
        type: type,
      ));
    }
  }

  void _applySpikeHit() {
    if (shieldCharges > 0) {
      shieldCharges -= 1;
      _spawnRing(playerX, playerY, const Color(0xFF6FC7FF));
      playerVY = -gravityDir * 240;
      notifyUi();
      return;
    }
    _gameOver();
  }

  void _gameOver() {
    state = ScreenState.gameOver;
    overlays
      ..remove(HudOverlay.id)
      ..add(GameOverOverlay.id);
    if (score > profile.bestScore) {
      profile.bestScore = score;
    }
    unawaited(repository.save(profile));
    notifyUi();
  }

  void _spawnRing(double x, double y, Color color) {
    particles.add(FxParticle(
      kind: ParticleKind.ring,
      x: x,
      y: y,
      vx: 0,
      vy: 0,
      radius: 6,
      life: 0.34,
      color: color,
    ));
  }

  void _spawnBounceSparks(double x, double y, {required bool upsideDown}) {
    for (var i = 0; i < 7; i++) {
      particles.add(FxParticle(
        kind: ParticleKind.spark,
        x: x + (rng.nextDouble() - 0.5) * 10,
        y: y + (upsideDown ? 8 : -8),
        vx: (rng.nextDouble() - 0.5) * 120,
        vy: upsideDown
            ? 40 + rng.nextDouble() * 120
            : -40 - rng.nextDouble() * 120,
        radius: 2 + rng.nextDouble() * 2,
        life: 0.22 + rng.nextDouble() * 0.18,
        color: activeSkin.accentColor,
      ));
    }
  }

  void _spawnCoinBurst(double x, double y) {
    for (var i = 0; i < 8; i++) {
      particles.add(FxParticle(
        kind: ParticleKind.spark,
        x: x,
        y: y,
        vx: (rng.nextDouble() - 0.5) * 150,
        vy: (rng.nextDouble() - 0.5) * 150,
        radius: 2.5,
        life: 0.28 + rng.nextDouble() * 0.18,
        color: const Color(0xFFFFD65C),
      ));
    }
  }

  void _updateParticles(double dt) {
    for (final particle in particles) {
      particle.life -= dt;
      particle.x += particle.vx * dt;
      particle.y += particle.vy * dt;
      particle.radius +=
          particle.kind == ParticleKind.ring ? 58 * dt : -1.8 * dt;
    }
    particles
        .removeWhere((particle) => particle.life <= 0 || particle.radius <= 0);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    _drawBackground(canvas);
    _drawPlatforms(canvas);
    _drawPickups(canvas);
    _drawPlayer(canvas);
    _drawParticles(canvas);
  }

  void _drawBackground(Canvas canvas) {
    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF091127), Color(0xFF040711), Color(0xFF02040C)],
      ).createShader(Rect.fromLTWH(0, 0, size.x, size.y));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.x, size.y), background);

    final stripePaint = Paint()..color = const Color(0x14FFFFFF);
    for (var i = 0; i < 10; i++) {
      final y = (i * 90 + (timeAlive * 16) % 90) - 90;
      canvas.drawRect(Rect.fromLTWH(0, y, size.x, 1.4), stripePaint);
    }
  }

  void _drawPlatforms(Canvas canvas) {
    for (final band in platforms) {
      final platformPaint = Paint()..color = const Color(0xFF1A2848);
      final glowPaint = Paint()..color = const Color(0x664CC9FF);
      final topLeft =
          Rect.fromLTWH(band.x, band.y, band.gapStart - band.x, band.height);
      final topRight = Rect.fromLTWH(
        band.gapStart + band.gapWidth,
        band.y,
        band.x + band.width - (band.gapStart + band.gapWidth),
        band.height,
      );

      for (final rect in [topLeft, topRight]) {
        if (rect.width <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(2), const Radius.circular(10)),
          glowPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(10)),
          platformPaint,
        );
      }

      final spikePaint = Paint()..color = const Color(0xFFFF6B6B);
      for (final x in band.topSpikes) {
        final path = Path()
          ..moveTo(x - 10, band.y)
          ..lineTo(x, band.y - 16)
          ..lineTo(x + 10, band.y)
          ..close();
        canvas.drawPath(path, spikePaint);
      }
      for (final x in band.bottomSpikes) {
        final path = Path()
          ..moveTo(x - 10, band.y + band.height)
          ..lineTo(x, band.y + band.height + 16)
          ..lineTo(x + 10, band.y + band.height)
          ..close();
        canvas.drawPath(path, spikePaint);
      }
    }
  }

  void _drawPickups(Canvas canvas) {
    for (final coin in coins) {
      if (coin.collected) continue;
      final shadow = Paint()..color = const Color(0x55FFD65C);
      final fill = Paint()..color = const Color(0xFFFFD65C);
      canvas.drawCircle(Offset(coin.x, coin.y), coin.radius + 4, shadow);
      canvas.drawCircle(Offset(coin.x, coin.y), coin.radius, fill);
      final inner = Paint()..color = const Color(0xFFB97E00);
      canvas.drawCircle(Offset(coin.x, coin.y), coin.radius * 0.45, inner);
    }

    for (final boost in boosts) {
      if (boost.collected) continue;
      final color = switch (boost.type) {
        BoostType.shield => const Color(0xFF71D0FF),
        BoostType.magnet => const Color(0xFFF7D55C),
        BoostType.weight => const Color(0xFF9F82FF),
      };
      final paint = Paint()..color = color;
      final glow = Paint()..color = color.withOpacity(0.26);
      canvas.drawCircle(Offset(boost.x, boost.y), boost.radius + 5, glow);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(boost.x, boost.y),
            width: boost.radius * 2,
            height: boost.radius * 2,
          ),
          const Radius.circular(8),
        ),
        paint,
      );
      final icon = TextPainter(
        text: TextSpan(
          text: switch (boost.type) {
            BoostType.shield => 'S',
            BoostType.magnet => 'M',
            BoostType.weight => 'W',
          },
          style: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      icon.paint(
          canvas, Offset(boost.x - icon.width / 2, boost.y - icon.height / 2));
    }
  }

  void _drawPlayer(Canvas canvas) {
    final corePaint = Paint()..color = activeSkin.coreColor;
    final accentPaint = Paint()
      ..color = activeSkin.accentColor.withOpacity(0.32);

    canvas.drawCircle(Offset(playerX, playerY), playerRadius + 8, accentPaint);

    switch (activeSkin.effect) {
      case SkinEffect.sparkles:
        for (var i = 0; i < 6; i++) {
          final angle = timeAlive * 3 + i * 1.1;
          final orbit = playerRadius + 11 + math.sin(timeAlive * 4 + i) * 2;
          final px = playerX + math.cos(angle) * orbit;
          final py = playerY + math.sin(angle) * orbit;
          canvas.drawCircle(
              Offset(px, py), 2.2, Paint()..color = activeSkin.accentColor);
        }
        break;
      case SkinEffect.fire:
        for (var i = 0; i < 3; i++) {
          final dx = (rng.nextDouble() - 0.5) * 10;
          final offsetY = gravityDir == 1 ? 18 + i * 6 : -18 - i * 6;
          final radius = 6 - i.toDouble();
          canvas.drawCircle(
            Offset(playerX + dx, playerY + offsetY),
            radius,
            Paint()
              ..color = const Color(0xFFFF9B4A).withOpacity(0.4 - i * 0.08),
          );
        }
        break;
      case SkinEffect.smoke:
        for (var i = 0; i < 4; i++) {
          final angle = timeAlive * 1.3 + i;
          canvas.drawCircle(
            Offset(
              playerX + math.cos(angle) * (playerRadius + 8),
              playerY + math.sin(angle * 1.6) * 6,
            ),
            5 - i * 0.7,
            Paint()..color = const Color(0x66D9E3F7),
          );
        }
        break;
      case SkinEffect.tentacles:
        final tentaclePaint = Paint()
          ..color = activeSkin.accentColor
          ..strokeWidth = 3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 4; i++) {
          final startAngle = timeAlive * 2 + i * 1.5;
          final path = Path()
            ..moveTo(playerX, playerY)
            ..quadraticBezierTo(
              playerX + math.cos(startAngle) * (12 + i * 3),
              playerY + math.sin(startAngle) * (12 + i * 3),
              playerX + math.cos(startAngle + 0.6) * (20 + i * 3),
              playerY + math.sin(startAngle + 0.6) * (20 + i * 3),
            );
          canvas.drawPath(path, tentaclePaint);
        }
        break;
    }

    canvas.drawCircle(Offset(playerX, playerY), playerRadius, corePaint);
    canvas.drawCircle(
      Offset(playerX - playerRadius * 0.3, playerY - playerRadius * 0.34),
      playerRadius * 0.26,
      Paint()..color = Colors.white.withOpacity(0.55),
    );

    if (shieldCharges > 0) {
      final shieldPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF73CFFF);
      canvas.drawCircle(
          Offset(playerX, playerY), playerRadius + 7, shieldPaint);
    }
  }

  void _drawParticles(Canvas canvas) {
    for (final particle in particles) {
      final alpha = (particle.life / particle.maxLife).clamp(0, 1).toDouble();
      final paint = Paint()..color = particle.color.withOpacity(alpha);
      if (particle.kind == ParticleKind.ring) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4;
        canvas.drawCircle(
            Offset(particle.x, particle.y), particle.radius, paint);
      } else {
        canvas.drawCircle(
            Offset(particle.x, particle.y), particle.radius, paint);
      }
    }
  }
}

class MainMenuOverlay extends StatelessWidget {
  const MainMenuOverlay({super.key, required this.game});

  static const id = 'mainMenu';
  final HopRobGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: game.uiTick,
      builder: (context, _, __) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Text(
                  'HOP ROB',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Infinite gravity-flip platform runner',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Colors.white70,
                      ),
                ),
                const SizedBox(height: 30),
                _InfoCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _StatPill(label: 'Coins', value: '${game.profile.coins}'),
                      _StatPill(
                          label: 'Best', value: '${game.profile.bestScore}'),
                      _StatPill(label: 'Skin', value: game.activeSkin.name),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _MenuButton(label: 'Play', onPressed: game.startRun),
                const SizedBox(height: 12),
                _MenuButton(
                  label: 'Get more coins',
                  onPressed: game.rewardCoinsFromAd,
                ),
                const SizedBox(height: 12),
                _MenuButton(label: 'Skins', onPressed: game.openSkins),
                const SizedBox(height: 12),
                _MenuButton(label: 'Settings', onPressed: game.openSettings),
                const Spacer(),
                const Text(
                  'Touch and hold left/right while falling through gaps.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class HudOverlay extends StatelessWidget {
  const HudOverlay({super.key, required this.game});

  static const id = 'hud';
  final HopRobGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: game.uiTick,
      builder: (context, _, __) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    _StatPill(label: 'Score', value: '${game.score}'),
                    const SizedBox(width: 10),
                    _StatPill(label: 'Coins', value: '${game.profile.coins}'),
                    const Spacer(),
                    if (game.shieldCharges > 0)
                      _StatPill(
                          label: 'Shield', value: '${game.shieldCharges}'),
                    if (game.magnetActive) ...[
                      const SizedBox(width: 10),
                      _StatPill(
                          label: 'Magnet',
                          value: '${game.magnetTimer.ceil()}s'),
                    ],
                    if (game.weightActive) ...[
                      const SizedBox(width: 10),
                      _StatPill(
                          label: 'Weight',
                          value: '${game.weightTimer.ceil()}s'),
                    ],
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: HoldButton(
                        label: '◀',
                        onChanged: (held) => game.leftHeld = held,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: HoldButton(
                        label: '▶',
                        onChanged: (held) => game.rightHeld = held,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class GameOverOverlay extends StatelessWidget {
  const GameOverOverlay({super.key, required this.game});

  static const id = 'gameOver';
  final HopRobGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: game.uiTick,
      builder: (context, _, __) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _InfoCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Run ended',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Score: ${game.score}   •   Best: ${game.profile.bestScore}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 18),
                  _MenuButton(label: 'Play again', onPressed: game.startRun),
                  const SizedBox(height: 12),
                  _MenuButton(label: 'Main menu', onPressed: game.openMenu),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class SkinOverlay extends StatelessWidget {
  const SkinOverlay({super.key, required this.game});

  static const id = 'skins';
  final HopRobGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: game.uiTick,
      builder: (context, _, __) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: game.closePanelsToMenu,
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Skins',
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                    ),
                    const Spacer(),
                    _StatPill(label: 'Coins', value: '${game.profile.coins}'),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: ListView.separated(
                    itemCount: skins.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final skin = skins[index];
                      final unlocked =
                          game.profile.unlockedSkins.contains(skin.id);
                      final equipped = game.profile.selectedSkinId == skin.id;
                      return _InfoCard(
                        child: Row(
                          children: [
                            SkinPreview(skin: skin),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    skin.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    skin.description,
                                    style:
                                        const TextStyle(color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            FilledButton(
                              onPressed: equipped
                                  ? null
                                  : () => game.buyOrEquipSkin(skin),
                              child: Text(
                                equipped
                                    ? 'Equipped'
                                    : unlocked
                                        ? 'Equip'
                                        : 'Buy ${skin.cost}',
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class SettingsOverlay extends StatelessWidget {
  const SettingsOverlay({super.key, required this.game});

  static const id = 'settings';
  final HopRobGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: game.uiTick,
      builder: (context, _, __) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: game.closePanelsToMenu,
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Settings',
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _InfoCard(
                  child: Column(
                    children: [
                      SwitchListTile(
                        value: game.profile.soundOn,
                        title: const Text('Sound'),
                        subtitle: const Text(
                            'Keep this on for SFX once audio assets are added.'),
                        onChanged: (value) async {
                          game.profile.soundOn = value;
                          await game.persistProfile();
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        value: game.profile.hapticsOn,
                        title: const Text('Haptics'),
                        subtitle:
                            const Text('Reserved for bounce / hit feedback.'),
                        onChanged: (value) async {
                          game.profile.hapticsOn = value;
                          await game.persistProfile();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _InfoCard(
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Text(
                      'Prototype notes:\n'
                      '• Rewarded ads use Google test units right now.\n'
                      '• Visual skins are implemented and do not affect physics.\n'
                      '• Music, haptics, and final art can be layered in next.',
                      style: TextStyle(color: Colors.white70, height: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class HoldButton extends StatefulWidget {
  const HoldButton({
    super.key,
    required this.label,
    required this.onChanged,
  });

  final String label;
  final ValueChanged<bool> onChanged;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> {
  bool _held = false;

  void _setHeld(bool value) {
    if (_held == value) return;
    setState(() => _held = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _setHeld(true),
      onTapUp: (_) => _setHeld(false),
      onTapCancel: () => _setHeld(false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        height: 78,
        decoration: BoxDecoration(
          color:
              _held ? const Color(0xFF74E3FF) : Colors.white.withOpacity(0.10),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        alignment: Alignment.center,
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w900,
            color: _held ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.label, required this.onPressed});

  final String label;
  final FutureOr<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      onPressed: () {
        unawaited(Future.sync(onPressed));
      },
      child: Text(label,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: child,
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white60, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value,
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ],
      ),
    );
  }
}

class SkinPreview extends StatelessWidget {
  const SkinPreview({super.key, required this.skin});

  final SkinDefinition skin;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 74,
      height: 74,
      child: CustomPaint(
        painter: SkinPreviewPainter(skin),
      ),
    );
  }
}

class SkinPreviewPainter extends CustomPainter {
  SkinPreviewPainter(this.skin);

  final SkinDefinition skin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
        center, 28, Paint()..color = skin.accentColor.withOpacity(0.28));

    switch (skin.effect) {
      case SkinEffect.sparkles:
        for (var i = 0; i < 6; i++) {
          final angle = i * 1.1;
          canvas.drawCircle(
            Offset(center.dx + math.cos(angle) * 24,
                center.dy + math.sin(angle) * 24),
            2.5,
            Paint()..color = skin.accentColor,
          );
        }
        break;
      case SkinEffect.fire:
        for (var i = 0; i < 3; i++) {
          canvas.drawCircle(
            Offset(center.dx, center.dy + 18 + i * 6),
            7 - i.toDouble(),
            Paint()..color = const Color(0x66FF9B4A),
          );
        }
        break;
      case SkinEffect.smoke:
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(
            Offset(
                center.dx + i * 2 - 6, center.dy + math.sin(i.toDouble()) * 7),
            4.5 - i * 0.6,
            Paint()..color = const Color(0x66D9E3F7),
          );
        }
        break;
      case SkinEffect.tentacles:
        final paint = Paint()
          ..color = skin.accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3;
        for (var i = 0; i < 4; i++) {
          final path = Path()
            ..moveTo(center.dx, center.dy)
            ..quadraticBezierTo(
              center.dx + math.cos(i * 1.5) * 10,
              center.dy + math.sin(i * 1.5) * 10,
              center.dx + math.cos(i * 1.5 + 0.5) * 22,
              center.dy + math.sin(i * 1.5 + 0.5) * 22,
            );
          canvas.drawPath(path, paint);
        }
        break;
    }

    canvas.drawCircle(center, 20, Paint()..color = skin.coreColor);
    canvas.drawCircle(
      Offset(center.dx - 7, center.dy - 8),
      5,
      Paint()..color = Colors.white.withOpacity(0.5),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class AdService {
  RewardedAd? _rewardedAd;
  bool _isLoading = false;

  String get _rewardedUnitId {
    if (Platform.isAndroid) {
      return 'ca-app-pub-3940256099942544/5224354917';
    }
    return 'ca-app-pub-3940256099942544/1712485313';
  }

  Future<void> preloadRewarded() async {
    if (_rewardedAd != null || _isLoading) return;
    _isLoading = true;
    final completer = Completer<void>();

    RewardedAd.load(
      adUnitId: _rewardedUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedAd = ad;
          _isLoading = false;
          completer.complete();
        },
        onAdFailedToLoad: (_) {
          _isLoading = false;
          completer.complete();
        },
      ),
    );

    await completer.future;
  }

  Future<bool> showRewardedCoinsAd(
      {required FutureOr<void> Function() onRewardEarned}) async {
    await preloadRewarded();
    final ad = _rewardedAd;
    if (ad == null) {
      return false;
    }

    var rewardGranted = false;
    final completer = Completer<bool>();

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _rewardedAd = null;
        unawaited(preloadRewarded());
        if (!completer.isCompleted) {
          completer.complete(rewardGranted);
        }
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _rewardedAd = null;
        if (!completer.isCompleted) {
          completer.complete(rewardGranted);
        }
      },
    );

    ad.show(
      onUserEarnedReward: (ad, reward) async {
        rewardGranted = true;
        await onRewardEarned();
      },
    );

    return completer.future;
  }
}

class ProfileRepository {
  static const _coinsKey = 'coins';
  static const _bestScoreKey = 'best_score';
  static const _selectedSkinKey = 'selected_skin';
  static const _unlockedSkinsKey = 'unlocked_skins';
  static const _soundKey = 'sound_on';
  static const _hapticsKey = 'haptics_on';

  Future<PlayerProfile> load() async {
    final prefs = await SharedPreferences.getInstance();
    return PlayerProfile(
      coins: prefs.getInt(_coinsKey) ?? 0,
      bestScore: prefs.getInt(_bestScoreKey) ?? 0,
      selectedSkinId: prefs.getString(_selectedSkinKey) ?? 'classic',
      unlockedSkins:
          (prefs.getStringList(_unlockedSkinsKey) ?? ['classic']).toSet(),
      soundOn: prefs.getBool(_soundKey) ?? true,
      hapticsOn: prefs.getBool(_hapticsKey) ?? true,
    );
  }

  Future<void> save(PlayerProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_coinsKey, profile.coins);
    await prefs.setInt(_bestScoreKey, profile.bestScore);
    await prefs.setString(_selectedSkinKey, profile.selectedSkinId);
    await prefs.setStringList(
        _unlockedSkinsKey, profile.unlockedSkins.toList());
    await prefs.setBool(_soundKey, profile.soundOn);
    await prefs.setBool(_hapticsKey, profile.hapticsOn);
  }
}

class PlayerProfile {
  PlayerProfile({
    required this.coins,
    required this.bestScore,
    required this.selectedSkinId,
    required this.unlockedSkins,
    required this.soundOn,
    required this.hapticsOn,
  });

  int coins;
  int bestScore;
  String selectedSkinId;
  Set<String> unlockedSkins;
  bool soundOn;
  bool hapticsOn;
}

class PlatformBand {
  PlatformBand({
    required this.id,
    required this.y,
    required this.x,
    required this.width,
    required this.height,
    required this.gapStart,
    required this.gapWidth,
    required this.topSpikes,
    required this.bottomSpikes,
  });

  final int id;
  double y;
  final double x;
  final double width;
  final double height;
  final double gapStart;
  final double gapWidth;
  final List<double> topSpikes;
  final List<double> bottomSpikes;
  bool passedDownward = false;
  bool passedUpward = false;

  bool isInsideGap(double playerX) =>
      playerX > gapStart && playerX < gapStart + gapWidth;

  bool hitTopSpike(double playerX) =>
      topSpikes.any((x) => (playerX - x).abs() < 12);
  bool hitBottomSpike(double playerX) =>
      bottomSpikes.any((x) => (playerX - x).abs() < 12);
}

class CoinPickup {
  CoinPickup({
    required this.x,
    required this.y,
    required this.radius,
    required this.value,
  });

  double x;
  double y;
  final double radius;
  final int value;
  bool collected = false;
}

class BoostPickup {
  BoostPickup({
    required this.x,
    required this.y,
    required this.radius,
    required this.type,
  });

  double x;
  double y;
  final double radius;
  final BoostType type;
  bool collected = false;
}

enum ParticleKind { spark, ring }

class FxParticle {
  FxParticle({
    required this.kind,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.life,
    required this.color,
  }) : maxLife = life;

  final ParticleKind kind;
  double x;
  double y;
  double vx;
  double vy;
  double radius;
  double life;
  final double maxLife;
  final Color color;
}

enum SkinEffect { sparkles, fire, smoke, tentacles }

class SkinDefinition {
  const SkinDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.cost,
    required this.coreColor,
    required this.accentColor,
    required this.effect,
  });

  final String id;
  final String name;
  final String description;
  final int cost;
  final Color coreColor;
  final Color accentColor;
  final SkinEffect effect;
}

const skins = <SkinDefinition>[
  SkinDefinition(
    id: 'classic',
    name: 'Classic',
    description: 'Clean arcade glow.',
    cost: 0,
    coreColor: Color(0xFF74E3FF),
    accentColor: Color(0xFFB9F6FF),
    effect: SkinEffect.sparkles,
  ),
  SkinDefinition(
    id: 'ember',
    name: 'Ember Core',
    description: 'Fiery trail on every bounce.',
    cost: 120,
    coreColor: Color(0xFFFF7A3C),
    accentColor: Color(0xFFFFC46D),
    effect: SkinEffect.fire,
  ),
  SkinDefinition(
    id: 'mist',
    name: 'Mist Orb',
    description: 'Soft smoke halo and cold glow.',
    cost: 160,
    coreColor: Color(0xFFCAD8FF),
    accentColor: Color(0xFFEAF1FF),
    effect: SkinEffect.smoke,
  ),
  SkinDefinition(
    id: 'abyss',
    name: 'Abyss Eye',
    description: 'Animated tentacles with neon edges.',
    cost: 220,
    coreColor: Color(0xFF7E5CFF),
    accentColor: Color(0xFFA7A0FF),
    effect: SkinEffect.tentacles,
  ),
];
