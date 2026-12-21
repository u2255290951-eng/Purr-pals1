// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const PurrPalsApp());
}

const cream = Color(0xFFFFF0D9);
const ink = Color(0xFF665342);
const sage = Color(0xFF8DAE85);
const peach = Color(0xFFE9B991);

enum CatAction {
  idle, walk, eat, drink, sleep, stretch, groom, play, scratch, litter, pet, yawn
}

class CatModel {
  CatModel({
    required this.name,
    required this.kind,
    required this.x,
    required this.y,
  });

  String name;
  String kind;
  double x, y;
  double hunger = 82, thirst = 82, fun = 35, energy = 80;
  bool asleep = false;
  CatAction action = CatAction.idle;
  int actionTicks = 0;
  DateTime lastMealAt = DateTime.now();
  DateTime lastDrinkAt = DateTime.now();

  Map<String, dynamic> toJson() => {
    'name': name,
    'kind': kind,
    'x': x,
    'y': y,
    'hunger': hunger,
    'thirst': thirst,
    'fun': fun,
    'energy': energy,
    'asleep': asleep,
    'lastMealAt': lastMealAt.toIso8601String(),
    'lastDrinkAt': lastDrinkAt.toIso8601String(),
  };

  factory CatModel.fromJson(Map<String, dynamic> j) => CatModel(
    name: j['name'] ?? 'Котик',
    kind: j['kind'] ?? 'gray',
    x: (j['x'] ?? .5).toDouble(),
    y: (j['y'] ?? .62).toDouble(),
  )
    ..hunger = (j['hunger'] ?? 82).toDouble()
    ..thirst = (j['thirst'] ?? 82).toDouble()
    ..fun = (j['fun'] ?? 35).toDouble()
    ..energy = (j['energy'] ?? 80).toDouble()
    ..asleep = j['asleep'] ?? false
    ..lastMealAt = DateTime.tryParse(j['lastMealAt'] ?? '') ?? DateTime.now()
    ..lastDrinkAt = DateTime.tryParse(j['lastDrinkAt'] ?? '') ?? DateTime.now();
}

class PurrPalsApp extends StatelessWidget {
  const PurrPalsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Кошачий домик',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: sage),
    ),
    home: const GameScreen(),
  );
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with TickerProviderStateMixin {
  final AudioPlayer sfx = AudioPlayer();

  late List<CatModel> cats;
  Timer? simTimer, saveTimer, petTimer, aquariumFoodTimer;

  String page = 'room';
  int foodServings = 6, waterServings = 6;
  DateTime? foodFilledAt, waterFilledAt;
  Offset featherPosition = const Offset(.52, .72);
  bool fishingActive = false;
  final Set<int> draggingCats = <int>{};
  int litterCount = 0;
  int selected = -1;
  bool petActive = false;
  bool catsEntering = false;
  bool showFishEars = false;
  Offset? aquariumFoodAt;
  DateTime? aquariumFoodPlacedAt;

  final math.Random rng = math.Random();
  late AnimationController catController;

  @override
  void initState() {
    super.initState();

    cats = [
      CatModel(name: 'Снежок', kind: 'gray', x: .48, y: .60),
      CatModel(name: 'Рыжик', kind: 'ginger', x: .68, y: .61),
    ];

    catController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _restore();

    simTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _simulate(),
    );

    saveTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _save(),
    );
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('purr_pals_save_v2');

    if (raw != null) {
      try {
        final decoded = _decodeSave(raw);

        if (decoded != null) {
          cats = (decoded['cats'] as List)
              .map((e) => CatModel.fromJson(
                    Map<String, dynamic>.from(e),
                  ))
              .toList();

          foodServings = (decoded['foodServings'] ??
              ((decoded['food'] ?? true) ? 6 : 0)) as int;
          waterServings = (decoded['waterServings'] ??
              ((decoded['water'] ?? true) ? 6 : 0)) as int;
          foodServings = foodServings.clamp(0, 6).toInt();
          waterServings = waterServings.clamp(0, 6).toInt();
          litterCount = decoded['litter'] ?? 0;

          foodFilledAt = decoded['foodAt'] == null
              ? null
              : DateTime.tryParse(decoded['foodAt']);

          waterFilledAt = decoded['waterAt'] == null
              ? null
              : DateTime.tryParse(decoded['waterAt']);

          final last = DateTime.tryParse(decoded['last'] ?? '');

          if (last != null) {
            _applyOffline(DateTime.now().difference(last));
          }
        }
      } catch (_) {}
    }

    if (mounted) setState(() {});
  }

  Map<String, dynamic>? _decodeSave(String raw) {
    try {
      return Map<String, dynamic>.from(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  void _applyOffline(Duration elapsed) {
    final hours = elapsed.inSeconds / 3600.0;

    for (final c in cats) {
      c.hunger = (c.hunger - hours * (c.asleep ? 1.1 : 3.0))
          .clamp(0, 100).toDouble();

      c.thirst = (c.thirst - hours * (c.asleep ? 1.8 : 4.0))
          .clamp(0, 100).toDouble();

      c.fun = (c.fun + hours * (c.asleep ? -2.0 : 2.0))
          .clamp(0, 100).toDouble();

      if (c.asleep) {
        c.energy = (c.energy + hours * 8).clamp(0, 100).toDouble();
      } else {
        c.energy = (c.energy - hours * 1.6).clamp(0, 100).toDouble();
      }
    }

    litterCount = (litterCount + (elapsed.inHours / 5).floor())
        .clamp(0, 10).toInt();

    if (foodFilledAt != null &&
        DateTime.now().difference(foodFilledAt!).inHours >= 12) {
      foodServings = 0;
    }

    if (waterFilledAt != null &&
        DateTime.now().difference(waterFilledAt!).inHours >= 12) {
      waterServings = 0;
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();

    final data = {
      'cats': cats.map((c) => c.toJson()).toList(),
      'food': foodServings > 0,
      'water': waterServings > 0,
      'foodServings': foodServings,
      'waterServings': waterServings,
      'litter': litterCount,
      'foodAt': foodFilledAt?.toIso8601String(),
      'waterAt': waterFilledAt?.toIso8601String(),
      'last': DateTime.now().toIso8601String(),
    };

    await p.setString('purr_pals_save_v2', jsonEncode(data));
  }

  void _simulate() {
    if (!mounted) return;

    final now = DateTime.now();

    if (foodFilledAt != null &&
        now.difference(foodFilledAt!).inHours >= 12) {
      foodServings = 0;
    }

    if (waterFilledAt != null &&
        now.difference(waterFilledAt!).inHours >= 12) {
      waterServings = 0;
    }

    for (int i = 0; i < cats.length; i++) {
      final c = cats[i];

      if (c.asleep) {
        c.energy = (c.energy + .12).clamp(0, 100).toDouble();
        c.hunger = (c.hunger - .008).clamp(0, 100).toDouble();
        c.thirst = (c.thirst - .010).clamp(0, 100).toDouble();
        c.fun = (c.fun - .015).clamp(0, 100).toDouble();
        continue;
      }

      c.hunger = (c.hunger - .022).clamp(0, 100).toDouble();
      c.thirst = (c.thirst - .022).clamp(0, 100).toDouble();
      c.fun = (c.fun + .045).clamp(0, 100).toDouble();
      c.energy = (c.energy - .035).clamp(0, 100).toDouble();

      if (page == 'inside' &&
          ((c.hunger < 76 &&
                  now.difference(c.lastMealAt).inMinutes >= 15 + (i * 3)) ||
              (c.thirst < 76 &&
                  now.difference(c.lastDrinkAt).inMinutes >= 16 + (i * 3)))) {
        page = 'room';
      }

      if (c.actionTicks > 0) {
        c.actionTicks--;
        if (c.actionTicks == 0) c.action = CatAction.idle;
        continue;
      }

      // Cats wander naturally in both rooms.
      if (c.action == CatAction.idle && rng.nextDouble() < .018) {
        c.action = CatAction.walk;
        c.actionTicks = 3;
        _goTo(
          i,
          page == 'room'
              ? (.08 + rng.nextDouble() * .82)
              : (.05 + rng.nextDouble() * .84),
          .48 + rng.nextDouble() * .28,
        );
      }

      // Each cat may use one shared serving after roughly 15–20 minutes.
      if (page == 'room' && c.action == CatAction.idle &&
          foodServings > 0 && c.hunger < 76 &&
          now.difference(c.lastMealAt).inMinutes >= 15 + (i * 3)) {
        c.x = .16;
        c.y = .58;
        c.action = CatAction.eat;
        c.actionTicks = 5;
        c.lastMealAt = now;
        c.hunger = (c.hunger + 34).clamp(0, 100).toDouble();
        foodServings = (foodServings - 1).clamp(0, 6).toInt();
        _sound('food_crunch');
      } else if (page == 'room' && c.action == CatAction.idle &&
          waterServings > 0 && c.thirst < 76 &&
          now.difference(c.lastDrinkAt).inMinutes >= 16 + (i * 3)) {
        c.x = .30;
        c.y = .58;
        c.action = CatAction.drink;
        c.actionTicks = 5;
        c.lastDrinkAt = now;
        c.thirst = (c.thirst + 36).clamp(0, 100).toDouble();
        waterServings = (waterServings - 1).clamp(0, 6).toInt();
        _sound('water_lap');
      } else if (page == 'inside' &&
          c.action == CatAction.idle &&
          rng.nextDouble() < .0015) {
        page = 'room';
        c.action = CatAction.walk;
        c.actionTicks = 3;
      } else if (page == 'room' &&
          c.action == CatAction.idle &&
          rng.nextDouble() < .0015) {
        c.x = .39;
        c.y = .58;
        litterCount = (litterCount + 1).clamp(0, 10).toInt();
        c.action = CatAction.litter;
        c.actionTicks = 3;
        _sound('litter');
      } else if (page == 'inside' && c.action == CatAction.idle &&
          rng.nextDouble() < .012) {
        if (c.energy < 25) {
          c.action = CatAction.yawn;
          c.actionTicks = 3;
          _sound('yawn');
        } else if (rng.nextDouble() < .5) {
          c.action = CatAction.groom;
          c.actionTicks = 4;
        } else {
          c.action = CatAction.scratch;
          c.actionTicks = 4;
          _sound('scratch');
        }
      }

      if (fishingActive && !c.asleep) {
        final dx = featherPosition.dx - c.x;
        final dy = featherPosition.dy - c.y;
        c.x = (c.x + dx.clamp(-.045, .045)).clamp(.02, .88).toDouble();
        c.y = (c.y + dy.clamp(-.045, .045)).clamp(.16, .80).toDouble();
        if (dx.abs() < .07 && dy.abs() < .08) {
          c.action = CatAction.play;
          c.actionTicks = 2;
        }
      }
    }

    if (mounted) setState(() {});
  }

  void _goTo(int i, double x, double y) {
    final c = cats[i];
    c.x = x;
    c.y = y;
  }

  Future<void> _sound(String name) async {
    try {
      await sfx.stop();
      await sfx.play(AssetSource('sounds/$name.wav'));
    } catch (_) {}
  }

  void _enterInside() {
    _sound('soft_chime');
    setState(() => page = 'inside');
    catsEntering = true;

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && page == 'inside') {
        setState(() => catsEntering = false);
      }
    });
  }

  void _enterAquarium() {
    _sound('bubble');
    setState(() {
      page = 'aquarium';
      showFishEars = false;
    });

    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && page == 'aquarium') {
        setState(() => showFishEars = true);
      }
    });
  }

  void _back() {
    _sound('tap');
    setState(() => page = page == 'aquarium' ? 'inside' : 'room');
  }

  void _refillFood() {
    setState(() => foodServings = 6);
    foodFilledAt = DateTime.now();
    _sound('tap');
    _save();
  }

  void _refillWater() {
    setState(() => waterServings = 6);
    waterFilledAt = DateTime.now();
    _sound('tap');
    _save();
  }

  void _pet() {
    if (selected < 0) return;

    final c = cats[selected];

    if (c.asleep) {
      _toast('Тихонько: ${c.name} спит');
      return;
    }

    setState(() => petActive = true);

    c.action = CatAction.pet;
    c.actionTicks = 10;
    c.fun = (c.fun + 24).clamp(0, 100).toDouble();

    _sound('purr');

    petTimer?.cancel();

    petTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) {
        setState(() => petActive = false);
        if (c.action == CatAction.pet) c.action = CatAction.idle;
      }
    });

    _save();
  }

  void _sleep(int i, {int? bedIndex, bool outside = false}) {
    final c = cats[i];
    final slot = (bedIndex ?? i).clamp(0, 1).toInt();

    setState(() {
      c.asleep = true;
      c.action = CatAction.sleep;
      c.actionTicks = 0;
      if (outside || page == 'room') {
        c.x = slot == 0 ? .57 : .76;
        c.y = .68;
      } else {
        c.x = slot == 0 ? .61 : .79;
        c.y = .43;
      }
    });

    _sound('sleep');
    _save();
  }

  void _wake(int i) {
    final c = cats[i];

    setState(() {
      c.asleep = false;
      c.action = CatAction.stretch;
      c.actionTicks = 4;
      c.energy = (c.energy + 8).clamp(0, 100).toDouble();
      c.x = .48 + i * .16;
      c.y = .62;
    });

    _sound('stretch');
    _save();

    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && c.action == CatAction.stretch) {
        setState(() => c.action = CatAction.groom);
      }
    });
  }

  void _playToy() {
    for (final c in cats) {
      if (!c.asleep) {
        c.fun = (c.fun + 18).clamp(0, 100).toDouble();
        c.action = CatAction.play;
        c.actionTicks = 5;
      }
    }

    _sound('toy_bell');
    _save();
    setState(() {});
  }

  void _scratch(int i) {
    final c = cats[i];
    if (c.asleep) return;

    c.action = CatAction.scratch;
    c.actionTicks = 5;
    _sound('scratch');
    setState(() {});
  }

  void _litterClean() {
    if (litterCount > 0) {
      setState(() => litterCount--);
      _sound('tap');
      _save();
    } else {
      _toast('Лоток чистый!');
    }
  }

  void _aquariumTap(Offset pos, Size size) {
    setState(() {
      aquariumFoodAt = Offset(
        pos.dx / size.width,
        pos.dy / size.height,
      );
      aquariumFoodPlacedAt = DateTime.now();
    });

    _sound('bubble');

    for (final c in cats) {
      c.fun = (c.fun + 3).clamp(0, 100).toDouble();
    }

    aquariumFoodTimer?.cancel();
    aquariumFoodTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) {
        setState(() {
          aquariumFoodAt = null;
          aquariumFoodPlacedAt = null;
        });
      }
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    simTimer?.cancel();
    saveTimer?.cancel();
    petTimer?.cancel();
    aquariumFoodTimer?.cancel();
    _save();
    catController.dispose();
    sfx.dispose();
    super.dispose();
  }

  Widget _meter(String label, double value, IconData icon) {
    return SizedBox(
      width: 90,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: ink),
              const SizedBox(width: 3),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: value / 100,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: .65),
              color: value < 25
                  ? const Color(0xffd77e6c)
                  : sage,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusBar() => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
      child: Row(
        children: [
          for (final c in cats) ...[
            Container(
              padding: const EdgeInsets.all(7),
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .88),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: ink,
                    ),
                  ),
                  Row(
                    children: [
                      _meter('Еда', c.hunger, Icons.restaurant),
                      const SizedBox(width: 5),
                      _meter('Вода', c.thirst, Icons.water_drop),
                      const SizedBox(width: 5),
                      _meter('Игра', c.fun, Icons.sports_basketball),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const Spacer(),
          if (page != 'room')
            _roundButton(Icons.arrow_back_rounded, _back, 'Назад'),
        ],
      ),
    ),
  );

  Widget _roundButton(
    IconData icon,
    VoidCallback onTap,
    String tip,
  ) => Tooltip(
    message: tip,
    child: Material(
      color: Colors.white.withValues(alpha: .92),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: ink),
        ),
      ),
    ),
  );

  Widget _pill(
    String label,
    IconData icon,
    VoidCallback tap, {
    bool active = false,
  }) => ElevatedButton.icon(
    onPressed: tap,
    icon: Icon(icon, size: 17),
    label: Text(label, style: const TextStyle(fontSize: 11)),
    style: ElevatedButton.styleFrom(
      backgroundColor: active
          ? const Color(0xffdcebd4)
          : Colors.white.withValues(alpha: .94),
      foregroundColor: ink,
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 9,
      ),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
      ),
    ),
  );

  Widget _cat(CatModel c, int i, Size size) {
    final w = size.width;
    final h = size.height;

    return AnimatedPositioned(
      duration: draggingCats.contains(i)
          ? Duration.zero
          : const Duration(milliseconds: 600),
      curve: Curves.easeInOut,
      left: (c.x * w).clamp(0, w - 100).toDouble(),
      top: (c.y * h).clamp(55, h - 140).toDouble(),
      child: GestureDetector(
        onTap: () {
          if (selected == i && petActive) return;
          setState(() => selected = i);
          _sound('tap');
          _pet();
        },
        onPanStart: (_) {
          draggingCats.add(i);
          if (c.asleep) _wake(i);
        },
        onPanUpdate: (d) {
          if (c.asleep) {
            _wake(i);
            return;
          }

          setState(() {
            c.x = (c.x + d.delta.dx / w).clamp(.03, .87).toDouble();
            c.y = (c.y + d.delta.dy / h).clamp(.16, .80).toDouble();
          });
        },
        onPanEnd: (_) {
          draggingCats.remove(i);
          if (page == 'inside' || page == 'room') _dropCat(i);
          setState(() {});
          _save();
        },
        child: AnimatedBuilder(
          animation: catController,
          builder: (context, child) {
            final double bob = c.asleep
                ? 0.0
                : math.sin(catController.value * math.pi * 2) * 2.0;

            return Transform.translate(
              offset: Offset(0, bob),
              child: child,
            );
          },
          child: SizedBox(
            width: 100,
            height: 105,
            child: CustomPaint(
              painter: CatPainter(
                kind: c.kind,
                action: c.action,
                selected: selected == i,
                phase: catController.value,
              ),
              child: Stack(
                children: [
                  if (selected == i)
                    Positioned(
                      top: 0,
                      left: 8,
                      right: 8,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            c.name,
                            style: const TextStyle(
                              fontSize: 10,
                              color: ink,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (c.asleep)
                    const Positioned(
                      top: 2,
                      right: 3,
                      child: Text(
                        'Z z z',
                        style: TextStyle(
                          color: Color(0xff8d7ca6),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _dropCat(int i) {
    final c = cats[i];

    final onBed = page == 'room'
        ? c.x > .56 && c.x < .94 && c.y > .64 && c.y < .86
        : c.x > .56 && c.x < .94 && c.y > .43 && c.y < .72;
    if (onBed) {
      _sleep(i, bedIndex: c.x < .75 ? 0 : 1, outside: page == 'room');
    } else if (page == 'room' && c.x > .05 && c.x < .24 && c.y > .66) {
      c.action = CatAction.litter;
      c.actionTicks = 3;
      litterCount = (litterCount + 1).clamp(0, 10).toInt();
      _sound('litter');
    }
  }

  Widget _roomScene(Size size) => Stack(
    children: [
      Positioned.fill(
        child: CustomPaint(painter: RoomPainter()),
      ),
      Positioned(
        left: size.width * .06,
        top: size.height * .25,
        width: size.width * .18,
        height: size.height * .60,
        child: GestureDetector(
          onTap: _enterInside,
          child: CustomPaint(painter: CatTreePainter()),
        ),
      ),
      Positioned(
        left: size.width * .56,
        top: size.height * .68,
        child: _bed(0, outside: true),
      ),
      Positioned(
        left: size.width * .76,
        top: size.height * .68,
        child: _bed(1, outside: true),
      ),
      Positioned(
        left: size.width * .10,
        top: size.height * .66,
        child: _supplyBowl(
          icon: Icons.restaurant,
          label: 'Корм · $foodServings/6',
          filled: foodServings > 0,
          onTap: _refillFood,
        ),
      ),
      Positioned(
        left: size.width * .24,
        top: size.height * .66,
        child: _supplyBowl(
          icon: Icons.water_drop,
          label: 'Вода · $waterServings/6',
          filled: waterServings > 0,
          onTap: _refillWater,
        ),
      ),
      Positioned(
        left: size.width * .39,
        top: size.height * .65,
        child: _litterBox(),
      ),
      _featherToy(size),
      for (int i = 0; i < cats.length; i++)
        _cat(cats[i], i, size),
      Positioned(
        right: 16,
                bottom: 13,
        child: _pill(
          'Открыть домик',
          Icons.cottage,
          _enterInside,
        ),
      ),
      Positioned(
        left: 15,
        bottom: 13,
        child: Text(
          'Маленький мир больших мурлыканий',
          style: TextStyle(
            color: ink.withValues(alpha: .75),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  Widget _insideScene(Size size) => Stack(
    children: [
      Positioned.fill(
        child: CustomPaint(painter: InsidePainter()),
      ),
      Positioned(
        left: size.width * .035,
        top: size.height * .24,
        width: size.width * .19,
        height: size.height * .56,
        child: CustomPaint(painter: CatTreePainter()),
      ),
      Positioned(
        left: size.width * .28,
        top: size.height * .22,
        width: size.width * .24,
        height: size.height * .54,
        child: GestureDetector(
          onTap: _enterAquarium,
          child: CustomPaint(painter: AquariumPainter()),
        ),
      ),
      Positioned(
        left: size.width * .58,
        top: size.height * .43,
        width: size.width * .30,
        height: size.height * .25,
        child: Row(
          children: [
            Expanded(child: _bed(0)),
            const SizedBox(width: 12),
            Expanded(child: _bed(1)),
          ],
        ),
      ),
      Positioned(
        left: size.width * .05,
        bottom: size.height * .08,
        child: _pill('Играть с удочкой', Icons.toys, _playToy),
      ),
      Positioned(
        left: size.width * .66,
        bottom: size.height * .08,
        child: _pill(
          'Когтеточка',
          Icons.pets,
          () => _scratch(selected < 0 ? 0 : selected),
        ),
      ),
      Positioned(
        left: size.width * .83,
        bottom: size.height * .08,
        child: _pill('Аквариум', Icons.water, _enterAquarium),
      ),
      if (catsEntering)
        Positioned.fill(
          child: Container(
            color: cream.withValues(alpha: .7),
            child: const Center(
              child: Text(
                'Котики идут исследовать домик…',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ),
          ),
        ),
      if (!catsEntering)
        for (int i = 0; i < cats.length; i++)
          _cat(cats[i], i, size),
      if (selected >= 0)
        Positioned(
          right: 12,
          top: 65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _pill(
                cats[selected].asleep ? 'Разбудить' : 'Уложить спать',
                cats[selected].asleep
                    ? Icons.wb_sunny
                    : Icons.bedtime,
                () => cats[selected].asleep
                    ? _wake(selected)
                    : _sleep(selected),
              ),
            ],
          ),
        ),
      Positioned(
        right: size.width * .05,
        top: size.height * .18,
        child: Butterfly(onTap: _playToy),
      ),
      _featherToy(size),
    ],
  );

  Widget _bed(int i, {bool outside = false}) => GestureDetector(
    onTap: () => selected >= 0
        ? (cats[selected].asleep
            ? _wake(selected)
            : _sleep(selected, bedIndex: i, outside: outside))
        : _toast('Выбери котика и нажми на кроватку'),
    child: SizedBox(
      width: outside ? 94 : null,
      height: outside ? 72 : null,
      child: CustomPaint(
        painter: BedPainter(),
        child: Center(
          child: Text(
            'Кроватка ${i + 1}',
            style: const TextStyle(
              color: ink,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _supplyBowl({
    required IconData icon,
    required String label,
    required bool filled,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 62,
          height: 34,
          decoration: BoxDecoration(
            color: filled ? const Color(0xffe6b98d) : const Color(0xffc7b9a8),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(20),
              top: Radius.circular(8),
            ),
            border: Border.all(color: const Color(0xff9b765b), width: 2),
          ),
          child: Icon(icon, color: filled ? const Color(0xff76533b) : Colors.white70),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .88),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(label, style: const TextStyle(fontSize: 9, color: ink)),
        ),
      ],
    ),
  );

  Widget _litterBox() => GestureDetector(
    onTap: _litterClean,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 76,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xffe6d7bd),
            border: Border.all(color: const Color(0xffa98968), width: 2),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(12),
              top: Radius.circular(5),
            ),
          ),
          child: Stack(
            children: [
              for (int i = 0; i < litterCount; i++)
                Positioned(
                  left: 8.0 + (i % 5) * 12,
                  top: 8.0 + (i ~/ 5) * 13,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Color(0xff8a6041),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .88),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text('Лоток $litterCount/10', style: const TextStyle(fontSize: 9, color: ink)),
        ),
      ],
    ),
  );

  Widget _featherToy(Size size) => Positioned(
    left: (featherPosition.dx * size.width).clamp(0, size.width - 48).toDouble(),
    top: (featherPosition.dy * size.height).clamp(55, size.height - 55).toDouble(),
    child: GestureDetector(
      onPanStart: (_) => setState(() => fishingActive = true),
      onPanUpdate: (d) {
        setState(() {
          featherPosition = Offset(
            (featherPosition.dx + d.delta.dx / size.width).clamp(.03, .94).toDouble(),
            (featherPosition.dy + d.delta.dy / size.height).clamp(.18, .88).toDouble(),
          );
        });
      },
      onPanEnd: (_) => setState(() => fishingActive = false),
      child: SizedBox(
        width: 48,
        height: 48,
        child: CustomPaint(painter: FeatherPainter()),
      ),
    ),
  );

  Widget _petOverlay(Size size) {
    final c = cats[selected];
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => _sound('purr'),
        onPanUpdate: (_) {
          c.action = CatAction.pet;
          c.fun = (c.fun + .15).clamp(0, 100).toDouble();
        },
        child: Container(
          color: const Color(0xff3d3028).withValues(alpha: .42),
          child: Stack(
            children: [
              Center(
                child: Container(
                  width: math.min(size.width * .48, 340).toDouble(),
                  height: math.min(size.width * .48, 340).toDouble(),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff2df),
                    borderRadius: BorderRadius.circular(34),
                    border: Border.all(color: const Color(0xffd8b99a), width: 5),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 22, spreadRadius: 3),
                    ],
                  ),
                  child: Center(
                    child: Transform.scale(
                      scale: 2.45,
                      child: SizedBox(
                        width: 100,
                        height: 105,
                        child: CustomPaint(
                          painter: CatPainter(
                            kind: c.kind,
                            action: CatAction.pet,
                            selected: true,
                            phase: catController.value,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 18,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .92),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'Погладь ${c.name} по голове',
                      style: const TextStyle(color: ink, fontWeight: FontWeight.bold),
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

  Widget _aquariumScene(Size size) => Stack(
    children: [
      Positioned.fill(
        child: CustomPaint(
          painter: AquariumClosePainter(
            foodAt: aquariumFoodAt,
            phase: catController.value,
            foodProgress: aquariumFoodPlacedAt == null
                ? 0.0
                : (DateTime.now().difference(aquariumFoodPlacedAt!).inMilliseconds /
                        6000)
                    .clamp(0.0, 1.0)
                    .toDouble(),
          ),
        ),
      ),
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, c) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _aquariumTap(
              d.localPosition,
              Size(c.maxWidth, c.maxHeight),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
      if (showFishEars)
        Positioned(
          top: 2,
          left: size.width * .39,
          width: size.width * .22,
          height: 60,
          child: CustomPaint(painter: EarsPainter()),
        ),
      Positioned(
        left: 18,
        bottom: 18,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .85),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Нажми на воду — рыбки подплывут к корму',
            style: TextStyle(color: ink, fontSize: 11),
          ),
        ),
      ),
      Positioned(
        right: 16,
        top: 14,
        child: _roundButton(
          Icons.arrow_back_rounded,
          _back,
          'Вернуться в комнату',
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: cream,
    body: LayoutBuilder(
      builder: (context, cons) {
        final size = Size(cons.maxWidth, cons.maxHeight);

        return Stack(
          children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 650),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: KeyedSubtree(
                  key: ValueKey(page),
                  child: page == 'room'
                      ? _roomScene(size)
                      : page == 'inside'
                          ? _insideScene(size)
                          : _aquariumScene(size),
                ),
              ),
            ),
            if (page != 'aquarium')
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _statusBar(),
              ),
            if (petActive && selected >= 0)
              _petOverlay(size),
          ],
        );
      },
    ),
  );
}

class CatPainter extends CustomPainter {
  final String kind;
  final CatAction action;
  final bool selected;
  final double phase;

  CatPainter({
    required this.kind,
    required this.action,
    required this.selected,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size s) {
    final ginger = kind == 'ginger';

    final body = Paint()
      ..color = ginger
          ? const Color(0xffd99855)
          : const Color(0xff77716e);

    final light = Paint()
      ..color = ginger
          ? const Color(0xffffd6a5)
          : const Color(0xffe6ddd2);

    final dark = Paint()
      ..color = ginger
          ? const Color(0xffb8753e)
          : const Color(0xff514b4c);

    final pink = Paint()..color = const Color(0xffe8a4a0);
    final white = Paint()..color = Colors.white;

    final bob = action == CatAction.sleep
        ? 2.0
        : math.sin(phase * math.pi * 2) * 2;

    canvas.save();
    canvas.translate(0, bob);

    if (selected) {
      canvas.drawOval(
        const Rect.fromLTWH(8, 9, 84, 91),
        Paint()..color = sage.withValues(alpha: .15),
      );
    }

    final tail = Path()
      ..moveTo(74, 76)
      ..cubicTo(98, 66, 100, 36, 82, 38)
      ..cubicTo(68, 39, 75, 56, 89, 51);

    canvas.drawPath(
      tail,
      Paint()
        ..color = body.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawOval(const Rect.fromLTWH(22, 48, 58, 47), body);
    canvas.drawOval(const Rect.fromLTWH(39, 59, 27, 29), light);

    final ears = Path()
      ..moveTo(25, 36)
      ..lineTo(action == CatAction.pet ? 31 : 28, action == CatAction.pet ? 25 : 8)
      ..lineTo(48, 24)
      ..lineTo(68, action == CatAction.pet ? 25 : 8)
      ..lineTo(75, 37)
      ..close();

    canvas.drawPath(ears, dark);
    canvas.drawPath(ears, body);
    canvas.drawCircle(const Offset(50, 39), 28, body);
    canvas.drawOval(const Rect.fromLTWH(34, 43, 32, 17), light);

    final blink = phase > .92 || action == CatAction.sleep || action == CatAction.pet;

    final eye = Paint()
      ..color = const Color(0xff342d2a)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    if (blink) {
      canvas.drawLine(
        const Offset(37, 38),
        const Offset(43, 38),
        eye,
      );
      canvas.drawLine(
        const Offset(57, 38),
        const Offset(63, 38),
        eye,
      );
    } else {
      canvas.drawCircle(const Offset(40, 37), 2.6, eye);
      canvas.drawCircle(const Offset(60, 37), 2.6, eye);
    }

    canvas.drawCircle(const Offset(50, 47), 2.4, pink);
    canvas.drawLine(
      const Offset(50, 49),
      const Offset(47, 52),
      eye,
    );
    canvas.drawLine(
      const Offset(50, 49),
      const Offset(53, 52),
      eye,
    );

    canvas.drawOval(const Rect.fromLTWH(30, 55, 12, 8), light);
    canvas.drawOval(const Rect.fromLTWH(59, 55, 12, 8), light);

    if (action == CatAction.eat || action == CatAction.drink) {
      canvas.drawArc(
        const Rect.fromLTWH(43, 49, 14, 9),
        0,
        math.pi,
        false,
        Paint()
          ..color = dark.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.drawCircle(const Offset(52, 63), 2, white);
    } else if (action == CatAction.groom) {
      canvas.drawLine(
        const Offset(67, 66),
        const Offset(58, 49),
        Paint()
          ..color = body.color
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      );
    } else if (action == CatAction.stretch) {
      canvas.drawOval(const Rect.fromLTWH(14, 70, 25, 11), body);
      canvas.drawOval(const Rect.fromLTWH(69, 70, 22, 11), body);
          } else if (action == CatAction.play) {
      canvas.drawCircle(
        Offset(88, 80 + math.sin(phase * 6) * 5),
        5,
        Paint()..color = const Color(0xffe6a5a0),
      );
    } else if (action == CatAction.yawn) {
      canvas.drawOval(
        const Rect.fromLTWH(45, 48, 11, 13),
        Paint()..color = const Color(0xff7a4d50),
      );
    } else if (action == CatAction.scratch) {
      canvas.drawLine(
        const Offset(72, 58),
        const Offset(83, 42),
        Paint()
          ..color = body.color
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      );
    } else if (action == CatAction.litter) {
      canvas.drawOval(
        const Rect.fromLTWH(14, 86, 12, 6),
        Paint()..color = const Color(0xff9a775e),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CatPainter old) => true;
}

class RoomPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(
      Offset.zero & s,
      Paint()..color = const Color(0xffffefd8),
    );

    final floor = Path()
      ..moveTo(0, s.height * .76)
      ..lineTo(s.width, s.height * .76)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();

    c.drawPath(
      floor,
      Paint()..color = const Color(0xffd7b98d),
    );

    final line = Paint()
      ..color = const Color(0xffbd9c72)
      ..strokeWidth = 1;

    for (int i = 0; i < 8; i++) {
      final y = s.height * (.78 + i * .03);
      c.drawLine(Offset(0, y), Offset(s.width, y), line);
    }

    for (int i = 0; i < 10; i++) {
      final x = s.width * i / 9;
      c.drawLine(
        Offset(x, s.height * .76),
        Offset(x + (i - 4) * 15, s.height),
        line,
      );
    }

    c.drawRect(
      Rect.fromLTWH(
        s.width * .37,
        s.height * .10,
        s.width * .25,
        s.height * .32,
      ),
      Paint()..color = const Color(0xffc7a77e),
    );

    c.drawRect(
      Rect.fromLTWH(
        s.width * .38,
        s.height * .115,
        s.width * .23,
        s.height * .29,
      ),
      Paint()..color = const Color(0xfffff8e9),
    );

    final sofa = Paint()..color = const Color(0xffe7d2b8);

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .29,
          s.height * .50,
          s.width * .40,
          s.height * .26,
        ),
        const Radius.circular(14),
      ),
      sofa,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .27,
          s.height * .62,
          s.width * .44,
          s.height * .17,
        ),
        const Radius.circular(12),
      ),
      Paint()..color = const Color(0xffd5bda2),
    );

    c.drawLine(
      Offset(s.width * .48, s.height * .51),
      Offset(s.width * .48, s.height * .74),
      Paint()
        ..color = const Color(0xffc6aa89)
        ..strokeWidth = 2,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .39,
          s.height * .78,
          s.width * .24,
          s.height * .07,
        ),
        const Radius.circular(10),
      ),
      Paint()..color = const Color(0xffa97e58),
    );

    c.drawLine(
      Offset(s.width * .42, s.height * .84),
      Offset(s.width * .40, s.height * .96),
      Paint()
        ..color = const Color(0xff8d6849)
        ..strokeWidth = 5,
    );

    c.drawLine(
      Offset(s.width * .60, s.height * .84),
      Offset(s.width * .62, s.height * .96),
      Paint()
        ..color = const Color(0xff8d6849)
        ..strokeWidth = 5,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s.width * .08, s.height * .63, 45, 65),
        const Radius.circular(12),
      ),
      Paint()..color = const Color(0xfff4e3c9),
    );

    final leaf = Paint()..color = const Color(0xff77966d);

    for (int i = 0; i < 8; i++) {
      final x = s.width * .10 + (i % 2) * 30;
      final y = s.height * (.42 + (i ~/ 2) * .045);

      c.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: 23,
          height: 42,
        ),
        leaf,
      );
    }

    c.drawRect(
      Rect.fromLTWH(
        s.width * .80,
        s.height * .60,
        s.width * .13,
        s.height * .17,
      ),
      Paint()..color = const Color(0xffb78f68),
    );

    c.drawRect(
      Rect.fromLTWH(
        s.width * .80,
        s.height * .60,
        s.width * .13,
        s.height * .025,
      ),
      Paint()..color = const Color(0xff8c684b),
    );

    c.drawRect(
      Rect.fromLTWH(s.width * .84, s.height * .39, 40, 45),
      Paint()..color = const Color(0xffe0cba9),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class InsidePainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xfffff0dc),
            Color(0xffe7c9a8),
          ],
        ).createShader(Offset.zero & s),
    );

    c.drawRect(
      Rect.fromLTWH(0, s.height * .76, s.width, s.height * .24),
      Paint()..color = const Color(0xffd8b98e),
    );

    for (int i = 0; i < 7; i++) {
      c.drawLine(
        Offset(0, s.height * (.78 + i * .03)),
        Offset(s.width, s.height * (.78 + i * .03)),
        Paint()..color = const Color(0xffc7a77b),
      );
    }

    final wood = Paint()..color = const Color(0xffb98f69);

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .03,
          s.height * .20,
          s.width * .20,
          s.height * .035,
        ),
        const Radius.circular(8),
      ),
      wood,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .04,
          s.height * .42,
          s.width * .18,
          s.height * .03,
        ),
        const Radius.circular(8),
      ),
      wood,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .08,
          s.height * .24,
          20,
          s.height * .48,
        ),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xffbd7565),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .04,
          s.height * .67,
          s.width * .18,
          s.height * .12,
        ),
        const Radius.circular(12),
      ),
      Paint()..color = const Color(0xffd4a778),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .06,
          s.height * .67,
          s.width * .14,
          s.height * .035,
        ),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xffe8d9bf),
    );

    c.drawOval(
      Rect.fromLTWH(s.width * .28, s.height * .72, 70, 23),
      Paint()..color = const Color(0xffc98d66),
    );

    c.drawOval(
      Rect.fromLTWH(s.width * .40, s.height * .72, 70, 23),
      Paint()..color = const Color(0xff86b8b6),
    );

    for (int i = 0; i < 3; i++) {
      final x = s.width * (.57 + i * .11);

      c.drawLine(
        Offset(x, s.height * .02),
        Offset(x + 10, s.height * .23),
        Paint()
          ..color = const Color(0xff9b8064)
          ..strokeWidth = 2,
      );

      c.drawOval(
        Rect.fromCenter(
          center: Offset(x + 10, s.height * .23),
          width: 13,
          height: 30,
        ),
        Paint()..color = const Color(0xff9dbb9a),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class CatTreePainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final post = Paint()..color = const Color(0xffbd7567);

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .22,
          s.height * .24,
          s.width * .10,
          s.height * .72,
        ),
        const Radius.circular(5),
      ),
      post,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .72,
          s.height * .55,
          s.width * .10,
          s.height * .41,
        ),
        const Radius.circular(5),
      ),
      post,
    );

    final shelf = Paint()..color = const Color(0xff8fc1ad);

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          0,
          s.height * .50,
          s.width,
          s.height * .045,
        ),
        const Radius.circular(7),
      ),
      shelf,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          0,
          s.height * .80,
          s.width * .98,
          s.height * .045,
        ),
        const Radius.circular(7),
      ),
      shelf,
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .40,
          s.height * .84,
          s.width * .52,
          s.height * .16,
        ),
        const Radius.circular(12),
      ),
      Paint()..color = const Color(0xffefb87e),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .53,
          s.height * .90,
          s.width * .28,
          s.height * .10,
        ),
        const Radius.circular(24),
      ),
      Paint()..color = const Color(0xff514052),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .02,
                    0,
          s.width * .90,
          s.height * .30,
        ),
        const Radius.circular(35),
      ),
      Paint()..color = const Color(0xfff3bd8e),
    );

    c.drawCircle(
      Offset(s.width * .80, s.height * .14),
      s.width * .13,
      Paint()..color = const Color(0xff514052),
    );

    final head = Path()
      ..moveTo(s.width * .23, s.height * .15)
      ..lineTo(s.width * .22, s.height * .05)
      ..lineTo(s.width * .37, s.height * .11)
      ..lineTo(s.width * .50, s.height * .05)
      ..lineTo(s.width * .53, s.height * .16)
      ..close();

    c.drawPath(
      head,
      Paint()..color = const Color(0xff514052),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class AquariumPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & s,
        const Radius.circular(18),
      ),
      Paint()..color = const Color(0xff5da7a4),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 5, s.width - 10, s.height - 10),
        const Radius.circular(14),
      ),
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xffb4e8df),
            Color(0xff367d89),
          ],
        ).createShader(Offset.zero & s),
    );

    for (int i = 0; i < 4; i++) {
      final x = s.width * (.16 + i * .20);
      final y = s.height * (.38 + (i % 2) * .22);

      final p = Paint()
        ..color = i.isEven
            ? const Color(0xffffd08e)
            : const Color(0xfff6a99b);

      c.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: 34,
          height: 19,
        ),
        p,
      );

      final tail = Path()
        ..moveTo(x - 15, y)
        ..lineTo(x - 28, y - 9)
        ..lineTo(x - 28, y + 9)
        ..close();

      c.drawPath(tail, p);
      c.drawCircle(
        Offset(x + 10, y - 2),
        1.7,
        Paint()..color = ink,
      );
    }

    for (int i = 0; i < 5; i++) {
      final x = s.width * (.08 + i * .18);

      c.drawLine(
        Offset(x, s.height * .94),
        Offset(x + math.sin(i) * 10, s.height * .60),
        Paint()
          ..color = const Color(0xff78b68d)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class AquariumClosePainter extends CustomPainter {
  final Offset? foodAt;
  final double phase;
  final double foodProgress;

  AquariumClosePainter({
    required this.foodAt,
    required this.phase,
    required this.foodProgress,
  });

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xff9bd9d5),
            Color(0xff397e91),
          ],
        ).createShader(Offset.zero & s),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          s.width * .07,
          s.height * .08,
          s.width * .86,
          s.height * .82,
        ),
        const Radius.circular(35),
      ),
      Paint()
        ..color = const Color(0xffdff7f0).withValues(alpha: .18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12,
    );

    for (int i = 0; i < 9; i++) {
      final x = s.width * (.10 + (i % 5) * .19);
      final y = s.height * (.18 + (i % 4) * .18);

      final fish = Paint()
        ..color = [
          const Color(0xffffd08e),
          const Color(0xfff5a69c),
          const Color(0xfff3e7ad),
        ][i % 3];

      final swim = x + math.sin(phase * math.pi * 2 + i) * 18;
      var xx = swim;
      var yy = y;
      if (foodAt != null) {
        final targetX = foodAt!.dx * s.width + ((i % 3) - 1) * 24.0;
        final targetY = foodAt!.dy * s.height + ((i % 3) - 1) * 13.0;
        final attraction = foodProgress * (i.isEven ? .92 : .78);
        xx = swim + (targetX - swim) * attraction;
        yy = y + (targetY - y) * attraction;
      }

      final facingLeft =
          foodAt != null && foodAt!.dx * s.width < swim;
      c.save();
      if (facingLeft) {
        c.translate(xx * 2, 0);
        c.scale(-1, 1);
      }

      c.drawOval(
        Rect.fromCenter(
          center: Offset(xx, yy),
          width: 65,
          height: 37,
        ),
        fish,
      );

      final tail = Path()
        ..moveTo(xx - 28, yy)
        ..lineTo(xx - 48, yy - 18)
        ..lineTo(xx - 48, yy + 18)
        ..close();

      c.drawPath(tail, fish);

      c.drawCircle(
        Offset(xx + 20, yy - 5),
        3,
        Paint()..color = ink,
      );

      if (foodAt != null && foodProgress > .72) {
        c.drawArc(
          Rect.fromCenter(
            center: Offset(xx + 29, yy + 3),
            width: 8,
            height: 6,
          ),
          0,
          math.pi,
          false,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
      c.restore();
    }

    for (int i = 0; i < 12; i++) {
      final x = s.width * (.05 + i * .08);
      final sway = math.sin(phase * math.pi * 2 + i) * 12;

      c.drawLine(
        Offset(x, s.height * .95),
        Offset(
          x + sway,
          s.height * (.65 + (i % 3) * .06),
        ),
        Paint()
          ..color = const Color(0xff7cbd91)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }

    if (foodAt != null) {
      final p = Offset(
        foodAt!.dx * s.width,
        foodAt!.dy * s.height,
      );

      for (int i = 0; i < 7; i++) {
        c.drawCircle(
          Offset(
            p.dx + (i - 3) * 7,
            p.dy + (i % 2) * 5,
          ),
          3,
          Paint()..color = const Color(0xfff7df9b),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant AquariumClosePainter old) =>
      old.foodAt != foodAt || old.phase != phase || old.foodProgress != foodProgress;
}

class BedPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 10, s.width, s.height - 10),
        const Radius.circular(18),
      ),
      Paint()..color = const Color(0xffb98f72),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 0, s.width - 10, s.height - 17),
        const Radius.circular(16),
      ),
      Paint()..color = const Color(0xfff5d9c0),
    );

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(12, 7, s.width - 24, s.height - 30),
        const Radius.circular(13),
      ),
      Paint()..color = const Color(0xffe7b5a2),
    );
  }

  @override
  bool shouldRepaint(covariant BedPainter old) => false;
}

class Butterfly extends StatefulWidget {
  final VoidCallback onTap;

  const Butterfly({super.key, required this.onTap});

  @override
  State<Butterfly> createState() => _ButterflyState();
}

class _ButterflyState extends State<Butterfly>
    with SingleTickerProviderStateMixin {
  late AnimationController a;

  @override
  void initState() {
    super.initState();

    a = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.onTap,
    child: AnimatedBuilder(
      animation: a,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, math.sin(a.value * math.pi * 2) * 12),
        child: const Icon(
          Icons.flutter_dash,
          size: 30,
          color: Color(0xffd69a9d),
        ),
      ),
    ),
  );
}

class FeatherPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final stem = Paint()
      ..color = const Color(0xff8d6849)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(5, s.height - 5), Offset(s.width - 8, 8), stem);
    final feather = Path()
      ..moveTo(s.width - 8, 8)
      ..cubicTo(s.width + 2, 15, s.width - 2, 30, 13, s.height - 8)
      ..cubicTo(18, 24, 21, 12, s.width - 8, 8)
      ..close();
    c.drawPath(feather, Paint()..color = const Color(0xffe8a4a0));
    c.drawLine(Offset(13, s.height - 8), Offset(s.width - 8, 8),
        Paint()..color = Colors.white.withValues(alpha: .8)..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant FeatherPainter old) => false;
}

class EarsPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final fur = Paint()..color = const Color(0xff77716e);
    final inner = Paint()..color = const Color(0xffd99b9a);
    // Back of a cat's head with two ears; no detached squares.
    c.drawOval(
      Rect.fromLTWH(s.width * .18, s.height * .34, s.width * .64, s.height * .66),
      fur,
    );
    final leftEar = Path()
      ..moveTo(s.width * .20, s.height * .56)
      ..lineTo(s.width * .24, s.height * .04)
      ..lineTo(s.width * .48, s.height * .40)
      ..close();
    final rightEar = Path()
      ..moveTo(s.width * .52, s.height * .40)
      ..lineTo(s.width * .76, s.height * .04)
      ..lineTo(s.width * .80, s.height * .56)
      ..close();
    c.drawPath(leftEar, fur);
    c.drawPath(rightEar, fur);
    c.drawPath(leftEar, inner);
    c.drawPath(rightEar, inner);
  }

  @override
  bool shouldRepaint(covariant EarsPainter old) => false;
}
