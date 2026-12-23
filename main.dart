import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart'
    show CuboidGeometry, Mesh, Node, PerspectiveCamera, PhysicallyBasedMaterial, Scene, SceneView;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:vector_math/vector_math.dart' as vm;

const ink = Color(0xFF101114);
const cream = Color(0xFFF2EBDD);
const orange = Color(0xFFFF5A1F);
const teal = Color(0xFF16C2B0);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: Game()));
}

class CarSpec {
  const CarSpec(this.file, this.name, this.price, this.top, this.accel, this.grip);
  final String file, name;
  final int price;
  final double top, accel, grip;
}

const cars = [
  CarSpec('drift-hatchback', 'Si Kancil', 0, 30, 13, 3.2),
  CarSpec('drift-sedan', 'Sedan Malam', 2500, 33, 14, 3.0),
  CarSpec('drift-wagon', 'Gerobak Liar', 3500, 34, 14, 3.1),
  CarSpec('drift-missile', 'Rudal Bekas', 5000, 36, 16, 2.7),
  CarSpec('drift-pickup', 'Bak Terbang', 6000, 35, 17, 2.6),
  CarSpec('pro-drift-coupe', 'Raja Coupe', 12000, 42, 19, 2.9),
  CarSpec('widebody-drift-coupe', 'Lebar Badan', 9000, 39, 17, 3.0),
  CarSpec('classic-v8-fastback', 'Otot Tua', 8000, 40, 18, 2.4),
  CarSpec('targa-sports-car', 'Atap Buka', 10000, 43, 17, 3.3),
];

class MapSpec {
  const MapSpec(this.name, this.ground, this.road, this.sky, this.prop, this.points);
  final String name;
  final Color ground, road, sky, prop;
  final List<List<double>> points;
}

const maps = [
  MapSpec('Lembah Pinus', Color(0xFF3E5C32), Color(0xFF3A3B3F), Color(0xFF86A9C4), Color(0xFF1F4A2A), [
    [0, -60], [45, -55], [62, -20], [35, 0], [65, 35], [40, 65], [0, 45], [-40, 68], [-65, 35], [-38, 5], [-62, -30], [-40, -60]
  ]),
  MapSpec('Pelabuhan', Color(0xFF55585E), Color(0xFF2B2D31), Color(0xFFD99A6C), Color(0xFFA9432E), [
    [0, -55], [70, -55], [75, -20], [25, -10], [25, 20], [72, 30], [68, 62], [-30, 62], [-70, 40], [-35, 10], [-72, -15], [-60, -55]
  ]),
  MapSpec('Kota Neon', Color(0xFF14151C), Color(0xFF23242C), Color(0xFF0B0C1A), Color(0xFF2A2F4A), [
    [0, -70], [55, -65], [70, -35], [45, -20], [70, 10], [60, 55], [20, 40], [-5, 70], [-55, 60], [-70, 20], [-40, -5], [-70, -45], [-45, -70]
  ]),
];

const paints = [null, Color(0xFFD7261E), Color(0xFF1456D9), Color(0xFFF2C200), Color(0xFF12A35A), Color(0xFF7B2FD0), Color(0xFFF2F2F2), Color(0xFF15161A), orange];
const rims = [null, Color(0xFFD8B04A), Color(0xFFEDEDED), Color(0xFFD7261E), teal, Color(0xFF17181C)];
const neons = [null, Color(0xFF00E5FF), Color(0xFFFF2BD6), Color(0xFF6CFF3A), orange];
const modNames = ['Cat', 'Velg', 'Ceper', 'Ban besar', 'Sayap', 'Neon'];
const modMax = [9, 6, 4, 4, 3, 5];
const upNames = ['Mesin', 'Turbo', 'Ban', 'Nitro'];
const drivers = ['schoolgirl', 'jogger', 'tourist'];

enum Screen { loading, error, menu, garage, select, race, pause, result }

/// Satu mobil: holder untuk posisi, body untuk kemiringan, wheels untuk putaran.
class Car {
  Car(this.holder, this.body, this.model, this.wheels);
  final Node holder, body, model;
  final List<(Node, vm.Matrix4, bool)> wheels;
  double x = 0, z = 0, h = 0, t = 0, lateral = 0, pace = 0, travelled = 0;

  static Future<Car> load(String file) async {
    final model = await Node.fromGlbAsset('assets/$file.glb');
    final wheels = <(Node, vm.Matrix4, bool)>[];
    void walk(Node n) {
      if (n.name.startsWith('Wheel_')) {
        wheels.add((n, n.localTransform.clone(), n.name.startsWith('Wheel_F')));
        return;
      }
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(model);
    final body = Node()..add(model);
    return Car(Node()..add(body), body, model, wheels);
  }
}

class Game extends StatefulWidget {
  const Game({super.key});
  @override
  State<Game> createState() => _GameState();
}

class _GameState extends State<Game> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final scene = Scene();
  final hud = ValueNotifier<int>(0);
  final rng = math.Random(4);
  late final Ticker ticker;
  SharedPreferences? store;
  Screen screen = Screen.loading;
  String info = 'Memanaskan mesin';

  final available = <int>[];
  final availableDrivers = <String>[];
  int car = 0, driver = 0, map = 0, mode = 0, coins = 0, tab = 0;
  Car? player;
  Node? driverNode;
  final rivals = <Car>[];
  final world = <Node>[];
  final path = <vm.Vector2>[];
  bool busy = false, flipSteer = false, flipModel = false, muted = false;

  double vx = 0, vz = 0, steer = 0, clock = 0, spin = 0, nitro = 1, combo = 1, pending = 0, hold = 0;
  double camX = 0, camZ = 0, orbit = .7, raceTime = 0, countdown = 0, bump = 0;
  int score = 0, lap = 0, nearest = 0, progress = 0, place = 1, reward = 0;
  bool left = false, right = false, gas = false, brake = false, hand = false, boost = false, drifting = false;
  Duration last = Duration.zero;

  final music = AudioPlayer(), engine = AudioPlayer(), screech = AudioPlayer(), fx = AudioPlayer();
  String track = '';
  VideoPlayerController? intro;
  bool introDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker(tick);
    startIntro();
    boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    intro?.dispose();
    for (final p in [music, engine, screech, fx]) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!introDone) {
      state == AppLifecycleState.resumed ? intro?.play() : intro?.pause();
      return;
    }
    for (final p in [music, engine, screech]) {
      state == AppLifecycleState.resumed ? p.resume() : p.pause();
    }
  }

  Future<void> startIntro() async {
    final video = VideoPlayerController.asset('assets/intro.mp4');
    try {
      await video.initialize();
      if (!mounted || introDone) {
        video.dispose();
        return;
      }
      video.addListener(() {
        final v = video.value;
        if (v.hasError || (v.duration > Duration.zero && v.position >= v.duration)) endIntro();
      });
      setState(() => intro = video);
      await video.play();
    } catch (_) {
      video.dispose();
      endIntro();
    }
  }

  void endIntro() {
    if (introDone || !mounted) return;
    setState(() => introDone = true);
    final video = intro;
    intro = null;
    // dibuang setelah frame ini supaya tidak dipakai lagi oleh layar
    WidgetsBinding.instance.addPostFrameCallback((_) => video?.dispose());
    if (screen == Screen.menu) playMusic('garasi.wav');
  }

  int read(String k, [int d = 0]) => store?.getInt(k) ?? d;
  void put(String k, int v) => store?.setInt(k, v);
  CarSpec get spec => cars[car];
  int mod(int i) => read('mod_${car}_$i');
  int up(int i) => read('up_${car}_$i');

  Future<bool> has(String file) async {
    try {
      await rootBundle.load('assets/$file');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> boot() async {
    try {
      store = await SharedPreferences.getInstance();
      coins = read('coins', 1500);
      car = read('car');
      driver = read('driver');
      flipSteer = read('flipS') == 1;
      flipModel = read('flipM') == 1;
      muted = read('mute') == 1;
      await AudioPlayer.global.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
      for (var i = 0; i < cars.length; i++) {
        if (await has('${cars[i].file}.glb')) available.add(i);
      }
      for (final d in drivers) {
        if (await has('$d.glb')) availableDrivers.add(d);
      }
      if (!available.contains(car)) car = available.first;
      await Scene.initializeStaticResources();
      scene.exposure = 1.1;
      await buildMap(0);
      await loadPlayer();
      await loadDriver();
      for (final p in [music, engine, screech]) {
        await p.setReleaseMode(ReleaseMode.loop);
      }
      screen = Screen.menu;
      if (introDone) playMusic('garasi.wav');
      ticker.start();
      if (mounted) setState(() {});
    } catch (e) {
      screen = Screen.error;
      info = '$e';
      if (mounted) setState(() {});
    }
  }

  Future<void> playMusic(String file) async {
    if (await has('musik.mp3')) file = 'musik.mp3';
    if (track == file) return;
    track = file;
    await music.play(AssetSource(file), volume: muted ? 0 : .55);
  }

  Node box(double w, double h, double d, Color c, double x, double y, double z, {double glow = 0, double metal = 0, double yaw = 0}) {
    final m = PhysicallyBasedMaterial()
      ..baseColorFactor = vm.Vector4(c.r, c.g, c.b, 1)
      ..emissiveFactor = vm.Vector4(c.r * glow, c.g * glow, c.b * glow, 1)
      ..metallicFactor = metal
      ..roughnessFactor = .8;
    final n = Node(mesh: Mesh(CuboidGeometry(vm.Vector3(w, h, d)), m));
    n.localTransform = vm.Matrix4.translation(vm.Vector3(x, y, z))..rotateY(yaw);
    return n;
  }

  vm.Vector2 spline(List<List<double>> p, double u) {
    final n = p.length, i = u.floor(), f = u - i;
    double axis(int k) {
      final a = p[(i - 1 + n) % n][k], b = p[i % n][k], c = p[(i + 1) % n][k], d = p[(i + 2) % n][k];
      return .5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f * f + (3 * b - a - 3 * c + d) * f * f * f);
    }

    return vm.Vector2(axis(0), axis(1));
  }

  Future<void> buildMap(int index) async {
    for (final n in world) {
      scene.remove(n);
    }
    world.clear();
    path.clear();
    final m = maps[index];
    const count = 130;
    for (var i = 0; i < count; i++) {
      path.add(spline(m.points, i / count * m.points.length));
    }
    void add(Node n) {
      world.add(n);
      scene.add(n);
    }

    add(box(300, .2, 300, m.ground, 0, -.16, 0));
    for (var i = 0; i < count; i++) {
      final a = path[i], b = path[(i + 1) % count];
      final d = b - a, mid = (a + b) * .5;
      final yaw = math.atan2(d.x, d.y), len = d.length * 1.25;
      final rx = math.cos(yaw), rz = -math.sin(yaw);
      add(box(12, .06, len, m.road, mid.x, i.isEven ? -.03 : -.027, mid.y, yaw: yaw));
      for (final s in [-6.2, 6.2]) {
        add(box(.5, .12, d.length, i.isEven ? const Color(0xFFC92A20) : cream, mid.x + rx * s, .02, mid.y + rz * s, yaw: yaw));
      }
      if (i % 3 == 0) {
        final side = i % 2 == 0 ? 11.0 : -11.0;
        final px = mid.x + rx * side, pz = mid.y + rz * side;
        if (path.every((p) => (p.x - px) * (p.x - px) + (p.y - pz) * (p.y - pz) > 64)) {
          if (index == 0) {
            add(box(.5, 2, .5, const Color(0xFF4A3524), px, 1, pz));
            for (var k = 0; k < 3; k++) {
              add(box(3.0 - k * .8, 1.1, 3.0 - k * .8, m.prop, px, 2.4 + k * 1.05, pz, yaw: k * .8));
            }
          } else if (index == 1) {
            add(box(2.6, 2.6, 6, i % 2 == 0 ? m.prop : const Color(0xFF2E6C8E), px, 1.3, pz, yaw: yaw));
            if (i % 9 == 0) add(box(2.6, 2.6, 6, const Color(0xFFC9962C), px, 3.95, pz, yaw: yaw + .12));
          } else {
            final tall = 6 + rng.nextDouble() * 12;
            add(box(5, tall, 5, m.prop, px, tall / 2, pz, yaw: yaw));
            add(box(5.15, .35, 5.15, neons[1 + i % 4]!, px, tall * .7, pz, glow: 1.6, yaw: yaw));
          }
        }
      }
    }
    final s = path[0], d = path[1] - s;
    final yaw = math.atan2(d.x, d.y);
    final rx = math.cos(yaw), rz = -math.sin(yaw);
    for (var i = -6; i < 6; i++) {
      add(box(1, .08, 1, i.isEven ? cream : ink, s.x + rx * (i + .5), .005, s.y + rz * (i + .5), yaw: yaw));
    }
    for (final k in [-7.0, 7.0]) {
      add(box(.4, 5, .4, ink, s.x + rx * k, 2.5, s.y + rz * k, yaw: yaw));
    }
    add(box(14.4, .9, .3, orange, s.x, 5, s.y, yaw: yaw, glow: .4));
  }

  void tint(Node n, Color c, {bool Function(vm.Vector4)? when}) {
    for (final p in n.mesh?.primitives ?? const []) {
      final m = p.material;
      if (m is PhysicallyBasedMaterial && (when == null || when(m.baseColorFactor))) {
        m.baseColorFactor = vm.Vector4(c.r, c.g, c.b, m.baseColorFactor.w);
      }
    }
    for (final child in n.children) {
      if (!child.name.startsWith('Wheel_')) tint(child, c, when: when);
    }
  }

  bool colourful(vm.Vector4 v) => v.w > .9 && math.max(v.x, math.max(v.y, v.z)) - math.min(v.x, math.min(v.y, v.z)) > .15;

  bool anyColourful(Node n) =>
      (n.mesh?.primitives ?? const []).any((p) {
        final m = p.material;
        return m is PhysicallyBasedMaterial && colourful(m.baseColorFactor);
      }) ||
      n.children.any(anyColourful);

  Future<void> loadPlayer() async {
    if (busy) return;
    busy = true;
    final c = await Car.load(spec.file);
    final paint = paints[mod(0)];
    if (paint != null) tint(c.model, paint, when: anyColourful(c.model) ? colourful : null);
    final rim = rims[mod(1)];
    if (rim != null) {
      for (final w in c.wheels) {
        tint(w.$1, rim, when: (v) => math.max(v.x, math.max(v.y, v.z)) > .2);
      }
    }
    final wing = mod(4);
    if (wing > 0) {
      final y = wing == 1 ? 1.42 : 1.68;
      c.body.add(box(1.9, .05, .38, ink, 0, y, -2.0, metal: .6));
      for (final k in [-.62, .62]) {
        c.body.add(box(.06, y - 1.0, .16, ink, k, (y + 1.0) / 2, -1.98, metal: .6));
        c.body.add(box(.05, .28, .46, paint ?? orange, k * 1.54, y + .05, -2.0));
      }
    }
    final neon = neons[mod(5)];
    if (neon != null) {
      for (final k in [-.92, .92]) {
        c.body.add(box(.07, .04, 2.6, neon, k, .14, 0, glow: 3));
      }
      c.body.add(box(1.5, .04, .07, neon, 0, .14, -1.8, glow: 3));
    }
    if (player != null) scene.remove(player!.holder);
    player = c;
    scene.add(c.holder);
    busy = false;
    setStart();
  }

  Future<void> loadDriver() async {
    if (availableDrivers.isEmpty) return;
    final model = await Node.fromGlbAsset('assets/${availableDrivers[driver % availableDrivers.length]}.glb');
    final idle = model.findAnimationByName('Idle');
    if (idle != null) {
      model.createAnimationClip(idle)
        ..loop = true
        ..play();
    }
    if (driverNode != null) scene.remove(driverNode!);
    driverNode = Node()..add(model);
    scene.add(driverNode!);
  }

  void setStart() {
    final p = player!;
    final d = path[1] - path[0];
    p
      ..x = path[0].x
      ..z = path[0].y
      ..h = math.atan2(d.x, d.y);
    vx = vz = steer = 0;
    nearest = 0;
    camX = p.x - d.x;
    camZ = p.z - d.y;
  }

  Future<void> startRace() async {
    setState(() {
      screen = Screen.loading;
      info = 'Menyiapkan lintasan ${maps[map].name}';
    });
    await buildMap(map);
    await loadPlayer();
    for (final r in rivals) {
      scene.remove(r.holder);
    }
    rivals.clear();
    if (mode == 1) {
      final files = ['race-car-01', 'sports-car-01', 'race-car-01'];
      for (var i = 0; i < 3; i++) {
        if (!await has('${files[i]}.glb')) continue;
        final r = await Car.load(files[i]);
        r
          ..t = 4.0 + i * 3
          ..travelled = 4.0 + i * 3
          ..lateral = (i - 1) * 2.8
          ..pace = spec.top * (.6 + i * .06);
        rivals.add(r);
        scene.add(r.holder);
      }
    }
    score = lap = progress = reward = 0;
    combo = nitro = 1;
    pending = hold = raceTime = 0;
    place = 1;
    countdown = 3;
    left = right = gas = brake = hand = boost = false;
    setState(() => screen = Screen.race);
    playMusic('balap.wav');
    engine.play(AssetSource('mesin.wav'), volume: muted ? 0 : .45);
    screech.play(AssetSource('decit.wav'), volume: 0);
  }

  void stopRaceSounds() {
    engine.stop();
    screech.stop();
  }

  void finish() {
    score += (pending * combo).round();
    pending = 0;
    reward = score ~/ 10 + (mode == 1 ? [1500, 900, 500, 200][place - 1] : 0);
    coins += reward;
    put('coins', coins);
    final key = 'best_${map}_$mode';
    if (score > read(key)) put(key, score);
    stopRaceSounds();
    setState(() => screen = Screen.result);
  }

  void leave() {
    stopRaceSounds();
    for (final r in rivals) {
      scene.remove(r.holder);
    }
    rivals.clear();
    setStart();
    playMusic('garasi.wav');
    setState(() => screen = Screen.menu);
  }

  void tick(Duration now) {
    final dt = ((now - last).inMicroseconds / 1e6).clamp(0.0, .04).toDouble();
    last = now;
    if (player == null || busy || screen == Screen.pause || screen == Screen.loading) return;
    clock += dt;
    if (screen == Screen.race) {
      if (countdown > 0) {
        countdown -= dt;
      } else {
        drive(dt);
      }
    }
    draw(dt);
    hud.value++;
  }

  void drive(double dt) {
    final p = player!;
    raceTime += dt;
    final top = spec.top * (1 + up(0) * .07);
    final power = spec.accel * (1 + up(1) * .1);
    final grip = spec.grip * (1 + up(2) * .08);
    var fx0 = math.sin(p.h), fz0 = math.cos(p.h);
    var forward = vx * fx0 + vz * fz0;
    var side = vx * fz0 - vz * fx0;
    final input = (right ? 1.0 : 0) - (left ? 1.0 : 0);
    steer += (input - steer) * math.min(1, dt * 7);
    final turn = steer * (hand ? 3.1 : 2.2) * (forward / 12).clamp(-1.0, 1.0);
    p.h += turn * dt;
    final useNitro = boost && nitro > 0;
    if (useNitro) {
      nitro = math.max(0, nitro - dt * (.5 - up(3) * .07));
    }
    if (gas && forward < top * (useNitro ? 1.3 : 1)) forward += power * (useNitro ? 1.9 : 1) * dt;
    if (brake) forward = math.max(-8.0, forward - 24 * dt);
    forward *= 1 - dt * (hand ? .55 : .22);
    final g = hand ? grip * .22 : (gas && steer.abs() > .6 ? grip * .55 : grip);
    side *= math.exp(-g * dt);
    vx = fx0 * forward + fz0 * side;
    vz = fz0 * forward - fx0 * side;
    fx0 = math.sin(p.h);
    fz0 = math.cos(p.h);
    p.x += vx * dt;
    p.z += vz * dt;
    spin += forward * dt / .34;

    var best = 1e9;
    var at = nearest;
    for (var i = -6; i <= 8; i++) {
      final k = (nearest + i + path.length) % path.length;
      final dx = p.x - path[k].x, dz = p.z - path[k].y;
      if (dx * dx + dz * dz < best) {
        best = dx * dx + dz * dz;
        at = k;
      }
    }
    var moved = at - nearest;
    if (moved > path.length / 2) moved -= path.length;
    if (moved < -path.length / 2) moved += path.length;
    nearest = at;
    progress += moved;
    final off = math.sqrt(best);
    bump = math.max(0, bump - dt);
    if (off > 6.4) {
      vx *= 1 - dt * 1.4;
      vz *= 1 - dt * 1.4;
    }
    if (off > 8.8) {
      final nx = (p.x - path[at].x) / off, nz = (p.z - path[at].y) / off;
      p.x = path[at].x + nx * 8.8;
      p.z = path[at].y + nz * 8.8;
      final out = vx * nx + vz * nz;
      if (out > 0) {
        vx -= nx * out * 1.5;
        vz -= nz * out * 1.5;
      }
      crash();
    }

    final speed = math.sqrt(vx * vx + vz * vz);
    final slip = math.atan2(side.abs(), forward.abs());
    drifting = speed > 9 && slip > .2 && off < 7;
    if (drifting) {
      pending += slip * speed * dt * 14;
      combo = math.min(5, combo + dt * .35);
      nitro = math.min(1, nitro + dt * .12);
      hold = .8;
    } else if (hold > 0) {
      hold -= dt;
      if (hold <= 0) {
        score += (pending * combo).round();
        pending = 0;
        combo = 1;
      }
    }
    if (!muted) {
      screech.setVolume(drifting ? math.min(.6, slip) : 0);
      // Nada mesin naik turun mengikuti gigi.
      final gear = (speed / top * 5) % 1;
      if ((clock * 12).floor() != ((clock - dt) * 12).floor()) engine.setPlaybackRate(.7 + speed / top * .7 + gear * .35);
    }

    for (final r in rivals) {
      final step = r.pace * dt / (path[(r.t.floor() + 1) % path.length] - path[r.t.floor() % path.length]).length;
      r.t = (r.t + step) % path.length;
      r.travelled += step;
      final dx = p.x - r.x, dz = p.z - r.z, d = math.sqrt(dx * dx + dz * dz);
      if (d > .01 && d < 2.6) {
        p.x += dx / d * (2.6 - d);
        p.z += dz / d * (2.6 - d);
        vx *= .96;
        vz *= .96;
        crash();
      }
    }
    place = 1 + rivals.where((r) => r.travelled > progress).length;
    lap = math.max(0, progress ~/ path.length);
    if (mode != 2 && lap >= 3) finish();
  }

  void crash() {
    if (bump > 0 || math.sqrt(vx * vx + vz * vz) < 7) return;
    bump = .8;
    pending = 0;
    combo = 1;
    HapticFeedback.mediumImpact();
    if (!muted) fx.play(AssetSource('tabrak.wav'), volume: .8);
  }

  vm.Matrix4 at(double x, double y, double z, double yaw) => vm.Matrix4.translation(vm.Vector3(x, y, z))..rotateY(yaw);

  void draw(double dt) {
    final p = player!;
    final face = flipModel ? math.pi : 0.0;
    final racing = screen == Screen.race || screen == Screen.result;
    final big = 1 + mod(3) * .06;
    p.holder.localTransform = at(p.x, 0, p.z, p.h);
    p.body.localTransform = at(0, -mod(2) * .045, 0, face)..rotateZ(racing ? steer * .05 * math.min(1, vx.abs() + vz.abs()) : 0);
    for (final w in p.wheels) {
      final m = w.$2.clone();
      if (w.$3) m.rotateY(steer * .45);
      m
        ..rotateX(spin)
        ..multiply(vm.Matrix4.diagonal3Values(big, big, big));
      w.$1.localTransform = m;
    }
    for (final r in rivals) {
      final i = r.t.floor() % path.length, f = r.t - r.t.floor();
      final a = path[i], b = path[(i + 1) % path.length];
      final d = b - a, yaw = math.atan2(d.x, d.y);
      r.x = a.x + d.x * f + math.cos(yaw) * r.lateral;
      r.z = a.y + d.y * f - math.sin(yaw) * r.lateral;
      r.h += math.atan2(math.sin(yaw - r.h), math.cos(yaw - r.h)) * math.min(1, dt * 8);
      r.holder.localTransform = at(r.x, 0, r.z, r.h + face);
    }
    final d = driverNode;
    if (d != null) {
      d.visible = !racing && screen != Screen.pause;
      final a = p.h + 1.9;
      d.localTransform = at(p.x + math.sin(a) * 2.1, 0, p.z + math.cos(a) * 2.1, p.h + .7)..multiply(vm.Matrix4.diagonal3Values(1.6, 1.6, 1.6));
    }
    if (racing) {
      final k = math.min(1.0, dt * 6);
      camX += (p.x - math.sin(p.h) * 8.5 - camX) * k;
      camZ += (p.z - math.cos(p.h) * 8.5 - camZ) * k;
    }
  }

  PerspectiveCamera camera(Duration _) {
    final p = player;
    if (p == null) return PerspectiveCamera(position: vm.Vector3(0, 3, -8), target: vm.Vector3.zero());
    if (screen == Screen.race || screen == Screen.result || screen == Screen.pause) {
      return PerspectiveCamera(position: vm.Vector3(camX, 3.6, camZ), target: vm.Vector3(p.x, 1, p.z));
    }
    final a = p.h + orbit + (screen == Screen.garage ? 0 : clock * .12);
    return PerspectiveCamera(position: vm.Vector3(p.x + math.sin(a) * 7.5, 2.2, p.z + math.cos(a) * 7.5), target: vm.Vector3(p.x, .7, p.z));
  }

  @override
  Widget build(BuildContext context) {
    final ready = player != null && screen != Screen.error;
    return Scaffold(
      backgroundColor: ink,
      body: Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [maps[map].sky, ink]),
          ),
        ),
        if (ready)
          GestureDetector(
            onPanUpdate: (d) => orbit -= d.delta.dx * .01,
            child: SceneView(scene, cameraBuilder: camera),
          ),
        SafeArea(child: overlay()),
        if (!introDone)
          ColoredBox(
            color: Colors.black,
            child: Stack(fit: StackFit.expand, children: [
              if (intro != null)
                Center(child: AspectRatio(aspectRatio: intro!.value.aspectRatio, child: VideoPlayer(intro!))),
            ]),
          ),
      ]),
    );
  }

  TextStyle type(double size, [Color c = cream]) => TextStyle(
      fontSize: size, color: c, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, shadows: const [Shadow(blurRadius: 6, color: Colors.black87)]);

  Widget slab(String text, VoidCallback onTap, {Color color = ink, IconData? icon, bool small = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.all(4),
          transform: Matrix4.skewX(-.18),
          padding: EdgeInsets.symmetric(horizontal: small ? 12 : 22, vertical: small ? 8 : 12),
          decoration: BoxDecoration(color: color.withValues(alpha: .92), border: const Border(bottom: BorderSide(color: cream, width: 3))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) Icon(icon, color: cream, size: small ? 16 : 22),
            if (icon != null) const SizedBox(width: 8),
            Text(text, style: type(small ? 13 : 19)),
          ]),
        ),
      );

  Widget overlay() {
    switch (screen) {
      case Screen.loading:
      case Screen.error:
        return Center(
          child: SingleChildScrollView(
            child: Text(screen == Screen.error ? 'Gagal. Foto layar ini:\n$info' : info, textAlign: TextAlign.center, style: type(18)),
          ),
        );
      case Screen.menu:
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('RAJA', style: type(44).copyWith(height: .9)),
              Text('MIRING', style: type(54, orange).copyWith(height: .9)),
              const Spacer(),
              slab('BALAPAN', () => setState(() => screen = Screen.select), color: orange, icon: Icons.sports_score),
              slab('GARASI', () => setState(() => screen = Screen.garage), icon: Icons.build),
            ]),
            Align(alignment: Alignment.topRight, child: Text('$coins koin', style: type(20, teal))),
            Align(
              alignment: Alignment.bottomRight,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                slab(muted ? 'Suara mati' : 'Suara', () {
                  setState(() => muted = !muted);
                  put('mute', muted ? 1 : 0);
                  music.setVolume(muted ? 0 : .55);
                }, small: true),
                slab('Balik setir', () {
                  flipSteer = !flipSteer;
                  put('flipS', flipSteer ? 1 : 0);
                }, small: true),
                slab('Balik mobil', () {
                  flipModel = !flipModel;
                  put('flipM', flipModel ? 1 : 0);
                }, small: true),
              ]),
            ),
            const Align(alignment: Alignment.topCenter, child: Text('Model: vinish.dev, CC BY 4.0', style: TextStyle(color: Colors.white54, fontSize: 9))),
          ]),
        );
      case Screen.garage:
        return garage();
      case Screen.select:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < maps.length; i++) slab(maps[i].name, () => setState(() => map = i), color: map == i ? orange : ink),
            ]),
            SizedBox(width: 220, height: 120, child: CustomPaint(painter: MapPainter(maps[map].points))),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final (i, name) in ['Drift', 'Lawan 3', 'Latihan'].indexed) slab(name, () => setState(() => mode = i), color: mode == i ? teal : ink),
            ]),
            Text('Rekor ${read('best_${map}_$mode')}', style: type(14)),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              slab('Kembali', () => setState(() => screen = Screen.menu)),
              slab('MULAI', startRace, color: orange, icon: Icons.flag),
            ]),
          ]),
        );
      case Screen.race:
        return raceHud();
      case Screen.pause:
        return Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            slab('Keluar', leave),
            slab('Ulang', startRace),
            slab('Lanjut', () {
              engine.resume();
              screech.resume();
              setState(() => screen = Screen.race);
            }, color: orange),
          ]),
        );
      case Screen.result:
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(mode == 1 ? 'FINIS POSISI $place' : 'FINIS', style: type(44, orange)),
            Text('Skor $score   Waktu ${raceTime.toStringAsFixed(1)} dtk   +$reward koin', style: type(18)),
            const SizedBox(height: 14),
            Row(mainAxisSize: MainAxisSize.min, children: [slab('Menu', leave), slab('Ulang', startRace, color: orange)]),
          ]),
        );
    }
  }

  void swapCar(int step) async {
    if (busy) return;
    car = available[(available.indexOf(car) + step + available.length) % available.length];
    await loadPlayer();
    if (mounted) setState(() {});
  }

  void buy(int price, VoidCallback done) {
    if (coins < price) return;
    coins -= price;
    put('coins', coins);
    done();
    setState(() {});
  }

  Widget garage() {
    final owned = car == available.first || read('own_$car') == 1;
    return Stack(children: [
      Positioned(
        left: 8,
        top: 4,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(spec.name, style: type(28)),
          Text('Top ${(spec.top * 6 * (1 + up(0) * .07)).round()} km/j', style: type(13, teal)),
          Row(children: [slab('<', () => swapCar(-1), small: true), slab('>', () => swapCar(1), small: true)]),
          if (availableDrivers.length > 1)
            slab('Ganti pembalap', () async {
              driver++;
              put('driver', driver % availableDrivers.length);
              await loadDriver();
            }, small: true, icon: Icons.person),
        ]),
      ),
      Positioned(right: 12, top: 6, child: Text('$coins koin', style: type(20, teal))),
      Positioned(
        left: 8,
        bottom: 6,
        child: slab('Kembali', () {
          if (!owned) {
            car = available.first;
            loadPlayer();
          }
          put('car', car);
          setState(() => screen = Screen.menu);
        }, icon: Icons.arrow_back),
      ),
      if (!owned)
        Positioned(right: 12, bottom: 12, child: slab('Beli ${spec.price}', () => buy(spec.price, () => put('own_$car', 1)), color: orange, icon: Icons.lock_open))
      else
        Positioned(
          right: 6,
          top: 36,
          bottom: 6,
          width: 210,
          child: Column(children: [
            Row(children: [
              slab('Modif', () => setState(() => tab = 0), small: true, color: tab == 0 ? orange : ink),
              slab('Upgrade', () => setState(() => tab = 1), small: true, color: tab == 1 ? orange : ink),
            ]),
            Expanded(
              child: ListView(children: [
                if (tab == 0)
                  for (var i = 0; i < modNames.length; i++)
                    slab('${modNames[i]}  ${mod(i)}/${modMax[i] - 1}', () async {
                      if (busy) return;
                      put('mod_${car}_$i', (mod(i) + 1) % modMax[i]);
                      await loadPlayer();
                      if (mounted) setState(() {});
                    }, small: true)
                else
                  for (var i = 0; i < upNames.length; i++)
                    slab(up(i) >= 5 ? '${upNames[i]} penuh' : '${upNames[i]} ${up(i)}/5  ${(up(i) + 1) * 600}', () {
                      if (up(i) < 5) buy((up(i) + 1) * 600, () => put('up_${car}_$i', up(i) + 1));
                    }, small: true),
              ]),
            ),
          ]),
        ),
    ]);
  }

  Widget pad(IconData icon, void Function(bool) set, {Color color = ink, double size = 70}) => Listener(
        onPointerDown: (_) => set(true),
        onPointerUp: (_) => set(false),
        onPointerCancel: (_) => set(false),
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.all(5),
          decoration: BoxDecoration(color: color.withValues(alpha: .6), shape: BoxShape.circle, border: Border.all(color: cream, width: 2)),
          child: Icon(icon, color: cream, size: size * .5),
        ),
      );

  Widget raceHud() => Stack(children: [
        ValueListenableBuilder(
          valueListenable: hud,
          builder: (_, __, ___) {
            final speed = (math.sqrt(vx * vx + vz * vz) * 6).round();
            return Stack(children: [
              Positioned(
                left: 10,
                top: 4,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(mode == 2 ? 'Latihan' : 'Putaran ${math.min(3, lap + 1)}/3', style: type(18)),
                  Text('Skor $score', style: type(24)),
                  if (pending > 0) Text('+${pending.round()}  x${combo.toStringAsFixed(1)}', style: type(22, orange)),
                  if (mode == 1) Text('Posisi $place', style: type(18, teal)),
                ]),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('$speed', style: type(36)),
                  SizedBox(width: 120, child: LinearProgressIndicator(value: nitro, color: teal, backgroundColor: Colors.black54)),
                ]),
              ),
              Positioned(
                right: 60,
                top: 4,
                width: 110,
                height: 90,
                child: CustomPaint(
                  painter: MapPainter(maps[map].points, dots: [
                    Offset(player!.x, player!.z),
                    for (final r in rivals) Offset(r.x, r.z),
                  ]),
                ),
              ),
              if (countdown > 0) Center(child: Text('${countdown.ceil()}', style: type(90, orange))),
            ]);
          },
        ),
        Positioned(
          right: 4,
          top: 0,
          child: IconButton(
            onPressed: () {
              engine.pause();
              screech.pause();
              setState(() => screen = Screen.pause);
            },
            icon: const Icon(Icons.pause, color: cream, size: 30),
          ),
        ),
        Positioned(
          left: 6,
          bottom: 6,
          child: Row(children: [
            pad(Icons.arrow_left, (v) => flipSteer ? right = v : left = v, size: 86),
            pad(Icons.arrow_right, (v) => flipSteer ? left = v : right = v, size: 86),
          ]),
        ),
        Positioned(
          right: 6,
          bottom: 6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Row(children: [
              pad(Icons.local_fire_department, (v) {
                boost = v;
                if (v && nitro > 0 && !muted) fx.play(AssetSource('nitro.wav'), volume: .7);
              }, color: teal, size: 60),
              pad(Icons.sync, (v) => hand = v, size: 60),
            ]),
            Row(children: [
              pad(Icons.stop, (v) => brake = v),
              pad(Icons.keyboard_double_arrow_up, (v) => gas = v, color: orange, size: 88),
            ]),
          ]),
        ),
      ]);
}

class MapPainter extends CustomPainter {
  MapPainter(this.points, {this.dots = const []});
  final List<List<double>> points;
  final List<Offset> dots;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height) / 160;
    Offset at(double x, double z) => Offset(size.width / 2 + x * s, size.height / 2 - z * s);
    final path = Path()..addPolygon([for (final p in points) at(p[0], p[1])], true);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round
          ..color = cream);
    for (var i = 0; i < dots.length; i++) {
      canvas.drawCircle(at(dots[i].dx, dots[i].dy), 4, Paint()..color = i == 0 ? orange : teal);
    }
  }

  @override
  bool shouldRepaint(covariant MapPainter old) => true;
}
