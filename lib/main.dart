import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:crypto/crypto.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const SimulasiGpsApp());

const _navy = Color(0xFF2E2A6B);
const _dark = Color(0xFF1B1B3A);
const _channel = MethodChannel('simulasi_gps/mock');

class SimulasiGpsApp extends StatelessWidget {
  const SimulasiGpsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Simulasi GPS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _navy),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: _navy, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const ActivationGate(),
    );
  }
}


// ---------- Aktivasi ----------
const _b32 = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const _secretObf = <int>[198, 100, 115, 198, 123, 168, 185, 114, 122, 236, 151, 232, 189, 25, 113, 107, 204, 201, 34, 166, 185, 104, 119, 21, 140, 159, 39, 133, 218, 18, 10, 32];

List<int> _secret() => _secretObf.map((b) => b ^ 0x5A).toList();

String _base32(List<int> bytes, int chars) {
  var bits = 0, value = 0;
  final out = StringBuffer();
  for (final b in bytes) {
    value = (value << 8) | b;
    bits += 8;
    while (bits >= 5 && out.length < chars) {
      bits -= 5;
      out.write(_b32[(value >> bits) & 31]);
    }
    if (out.length >= chars) break;
  }
  return out.toString();
}

String deviceIdFromAndroidId(String androidId) {
  final digest = sha256.convert(utf8.encode('sgps-device|$androidId')).bytes;
  final raw = _base32(digest, 12);
  return 'SGPS-${raw.substring(0, 4)}-${raw.substring(4, 8)}-${raw.substring(8, 12)}';
}

/// Kode: 4 char masa aktif (hari sejak epoch, base32; ZZZZ = seumur hidup)
/// + 16 char HMAC. Total 20 char, grup 4.
String expectedCode(String deviceId, int expiryDay) {
  final mac = Hmac(sha256, _secret());
  final digest = mac.convert(utf8.encode('$deviceId|$expiryDay')).bytes;
  final hash = _base32(digest, 16);
  var exp = '';
  var v = expiryDay;
  for (var i = 0; i < 4; i++) {
    exp = _b32[v % 32] + exp;
    v ~/= 32;
  }
  final raw = exp + hash;
  return [
    raw.substring(0, 4),
    raw.substring(4, 8),
    raw.substring(8, 12),
    raw.substring(12, 16),
    raw.substring(16, 20),
  ].join('-');
}

/// Mengembalikan hari kedaluwarsa bila kode valid, null bila tidak.
int? validateCode(String deviceId, String code) {
  final clean = code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (clean.length != 20) return null;
  var expiryDay = 0;
  for (var i = 0; i < 4; i++) {
    final idx = _b32.indexOf(clean[i]);
    if (idx < 0) return null;
    expiryDay = expiryDay * 32 + idx;
  }
  final expected = expectedCode(deviceId, expiryDay).replaceAll('-', '');
  if (expected != clean) return null;
  return expiryDay;
}

const lifetimeDay = 1048575; // 32^4 - 1

class SavedLocation {
  String name;
  double lat;
  double lng;
  DateTime? date;

  SavedLocation({required this.name, required this.lat, required this.lng, this.date});

  Map<String, dynamic> toJson() => {
        'name': name,
        'lat': lat,
        'lng': lng,
        'date': date?.toIso8601String(),
      };

  factory SavedLocation.fromJson(Map<String, dynamic> j) => SavedLocation(
        name: j['name'] as String? ?? '',
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        date: j['date'] == null ? null : DateTime.tryParse(j['date'] as String),
      );
}


class ActivationGate extends StatefulWidget {
  const ActivationGate({super.key});
  @override
  State<ActivationGate> createState() => _ActivationGateState();
}

class _ActivationGateState extends State<ActivationGate> {
  bool? _active;
  String _deviceId = '';
  final _codeCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    var androidId = 'unknown';
    try {
      androidId =
          await _channel.invokeMethod<String>('getAndroidId') ?? 'unknown';
    } catch (_) {}
    _deviceId = deviceIdFromAndroidId(androidId);
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString('activationCode') ?? '';
    final expiry = validateCode(_deviceId, code);
    final today = DateTime.now().millisecondsSinceEpoch ~/ 86400000;
    setState(() => _active = expiry != null && expiry >= today);
  }

  Future<void> _activate() async {
    final expiry = validateCode(_deviceId, _codeCtrl.text);
    final today = DateTime.now().millisecondsSinceEpoch ~/ 86400000;
    if (expiry == null) {
      setState(() => _error = 'Kode tidak valid untuk perangkat ini');
      return;
    }
    if (expiry < today) {
      setState(() => _error = 'Kode sudah kedaluwarsa');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'activationCode', _codeCtrl.text.toUpperCase().trim());
    setState(() => _active = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_active == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_active!) return const HomePage();
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 18),
                decoration: BoxDecoration(
                  color: _navy,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: const Text('∞ Aktivasi ∞',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
              ),
              const SizedBox(height: 36),
              const Icon(Icons.location_on, color: Colors.redAccent, size: 110),
              const SizedBox(height: 16),
              const Text('Simulasi GPS',
                  style: TextStyle(
                      color: _navy,
                      fontWeight: FontWeight.bold,
                      fontSize: 26)),
              const SizedBox(height: 6),
              const Text(
                  'Masukkan kode aktivasi untuk membuka semua fitur',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54)),
              const SizedBox(height: 28),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _navy,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    const Text('Device ID kamu:',
                        style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 6),
                    Text(_deviceId,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 20)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _deviceId));
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Device ID tersalin')));
                      },
                      child: const Text('SALIN'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                  'Kirim Device ID ini ke penjual untuk mendapat kode',
                  style: TextStyle(color: Colors.black54, fontSize: 13)),
              const SizedBox(height: 24),
              TextField(
                controller: _codeCtrl,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX',
                  errorText: _error,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20)),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _activate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                  ),
                  child: const Text('AKTIVASI',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 17)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _map = MapController();
  LatLng _center = const LatLng(-6.3442199, 106.7360003);
  LatLng? _picked;
  LatLng? _realPos;
  bool _playing = false;
  List<SavedLocation> _favorites = [];
  List<SavedLocation> _history = [];

  // Main Setup toggles
  bool _fused = false;
  bool _floating = false;
  bool _markerNearby = false;
  bool _manual = false;
  String _mapType = 'standar';
  // Manual Setup params
  double _accuracy = 3;
  double _altitude = 0;
  double _speed = 0;
  double _bearing = 0;
  bool _jitter = false;
  double _jitterRadius = 8;
  // Rute / waypoint
  bool _routeMode = false;
  final List<LatLng> _waypoints = [];
  bool _routePlaying = false;
  double _routeSpeedKmh = 30;
  Timer? _routeTimer;
  // Pencarian alamat
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _searching = false;

  static const _mapTypes = <String, String>{
    'standar': 'Standar',
    'satelit': 'Satelit',
    'hybrid': 'Hybrid',
    'gelap': 'Gelap',
    'terrain': 'Terrain',
    'google': 'Google Maps',
    'googleSatelit': 'Google Satelit',
    'googleHybrid': 'Google Hybrid',
  };

  String get _tileUrl {
    switch (_mapType) {
      case 'satelit':
      case 'hybrid':
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
      case 'gelap':
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}';
      case 'terrain':
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Topo_Map/MapServer/tile/{z}/{y}/{x}';
      case 'google':
        return 'https://mt1.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
      case 'googleSatelit':
        return 'https://mt1.google.com/vt/lyrs=s&x={x}&y={y}&z={z}';
      case 'googleHybrid':
        return 'https://mt1.google.com/vt/lyrs=y&x={x}&y={y}&z={z}';
      default:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    _goToRealLocation();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    List<SavedLocation> parse(String key) {
      final raw = prefs.getString(key);
      if (raw == null) return [];
      return (jsonDecode(raw) as List)
          .map((e) => SavedLocation.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    setState(() {
      _favorites = parse('favorites');
      _history = parse('history');
      _fused = prefs.getBool('fused') ?? false;
      _floating = prefs.getBool('floating') ?? false;
      _markerNearby = prefs.getBool('markerNearby') ?? false;
      _manual = prefs.getBool('manual') ?? false;
      _mapType = prefs.getString('mapType') ?? 'standar';
      _accuracy = prefs.getDouble('accuracy') ?? 3;
      _altitude = prefs.getDouble('altitude') ?? 0;
      _speed = prefs.getDouble('speed') ?? 0;
      _bearing = prefs.getDouble('bearing') ?? 0;
      _jitter = prefs.getBool('jitter') ?? false;
      _jitterRadius = prefs.getDouble('jitterRadius') ?? 8;
      _routeSpeedKmh = prefs.getDouble('routeSpeedKmh') ?? 30;
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'favorites', jsonEncode(_favorites.map((e) => e.toJson()).toList()));
    await prefs.setString(
        'history', jsonEncode(_history.map((e) => e.toJson()).toList()));
    await prefs.setBool('fused', _fused);
    await prefs.setBool('floating', _floating);
    await prefs.setBool('markerNearby', _markerNearby);
    await prefs.setBool('manual', _manual);
    await prefs.setString('mapType', _mapType);
    await prefs.setDouble('accuracy', _accuracy);
    await prefs.setDouble('altitude', _altitude);
    await prefs.setDouble('speed', _speed);
    await prefs.setDouble('bearing', _bearing);
    await prefs.setBool('jitter', _jitter);
    await prefs.setDouble('jitterRadius', _jitterRadius);
    await prefs.setDouble('routeSpeedKmh', _routeSpeedKmh);
  }

  Future<void> _goToRealLocation() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition();
      final here = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _center = here;
        _realPos = here;
      });
      _animatedMove(here, 16);
    } catch (_) {}
  }

  void _animatedMove(LatLng dest, double zoom) {
    final start = _map.camera.center;
    final startZoom = _map.camera.zoom;
    final steps = 24;
    var i = 0;
    void tick() {
      i++;
      final t = i / steps;
      final lat = start.latitude + (dest.latitude - start.latitude) * t;
      final lng = start.longitude + (dest.longitude - start.longitude) * t;
      _map.move(LatLng(lat, lng), startZoom + (zoom - startZoom) * t);
      if (i < steps) {
        Future.delayed(const Duration(milliseconds: 16), tick);
      }
    }

    tick();
  }

  Future<String?> _reverseGeocode(double lat, double lng) async {
    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$lat&lon=$lng&zoom=16&accept-language=id'));
      req.headers.set('User-Agent', 'SimulasiGPS/1.0 (com.doctorponsl.simulasi_gps)');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await resp.transform(utf8.decoder).join();
      client.close();
      final j = jsonDecode(body) as Map<String, dynamic>;
      final addr = j['address'] as Map<String, dynamic>?;
      if (addr != null) {
        final parts = <String>[
          if (addr['road'] != null) addr['road'] as String,
          if (addr['village'] != null) addr['village'] as String,
          if (addr['suburb'] != null) addr['suburb'] as String,
          if (addr['city'] != null) addr['city'] as String,
          if (addr['town'] != null) addr['town'] as String,
          if (addr['county'] != null) addr['county'] as String,
        ];
        if (parts.isNotEmpty) return parts.take(3).join(', ');
      }
      return j['display_name'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<void> _play(LatLng point, {double? speed, double? bearing}) async {
    try {
      await _channel.invokeMethod('startMock', {
        'lat': point.latitude,
        'lng': point.longitude,
        'fused': _fused,
        'accuracy': _manual ? _accuracy : 3.0,
        'altitude': _manual ? _altitude : 0.0,
        'speed': speed ?? (_manual ? _speed : 0.0),
        'bearing': bearing ?? (_manual ? _bearing : 0.0),
        'jitter': _jitter ? _jitterRadius : 0.0,
      });
      setState(() {
        _playing = true;
        _picked = point;
      });
      _toast('Simulasi lokasi aktif');
    } catch (e) {
      _toast('Gagal: pilih aplikasi ini sebagai Aplikasi Lokasi Palsu di Opsi Pengembang');
    }
  }

  Future<void> _stop() async {
    _routeTimer?.cancel();
    _routePlaying = false;
    await _channel.invokeMethod('stopMock');
    setState(() => _playing = false);
    _toast('Simulasi lokasi berhenti');
  }

  String _fmtDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// GPX 1.1 dari daftar lokasi (waypoints).
  String _gpxOf(List<SavedLocation> items) {
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="Simulasi GPS" '
          'xmlns="http://www.topografix.com/GPX/1/1">');
    for (final l in items) {
      sb.writeln('  <wpt lat="${l.lat}" lon="${l.lng}">');
      sb.writeln('    <name>${_xmlEscape(l.name)}</name>');
      if (l.date != null) {
        sb.writeln('    <time>${l.date!.toIso8601String()}</time>');
      }
      sb.writeln('  </wpt>');
    }
    sb.writeln('</gpx>');
    return sb.toString();
  }

  Future<void> _exportGpx(List<SavedLocation> items, bool favorites) async {
    if (items.isEmpty) {
      _toast('Belum ada lokasi untuk diekspor');
      return;
    }
    final ok = await _channel.invokeMethod<bool>('shareText', {
      'text': _gpxOf(items),
      'subject': favorites
          ? 'Favorite Simulasi GPS'
          : 'History Simulasi GPS',
    });
    if (ok != true) _toast('Gagal membuka pembagi file');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _searchPlace(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _searching = true);
    try {
      final client = HttpClient();
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/search?format=jsonv2&limit=6&accept-language=id&q=${Uri.encodeQueryComponent(query)}');
      final req = await client.getUrl(uri);
      req.headers
          .set('User-Agent', 'SimulasiGPS/1.0 (com.doctorponsl.simulasi_gps)');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp.transform(utf8.decoder).join();
      client.close();
      final list = (jsonDecode(body) as List).cast<Map<String, dynamic>>();
      setState(() => _searchResults = list);
      if (list.isEmpty) _toast('Tempat tidak ditemukan');
    } catch (_) {
      _toast('Pencarian gagal, cek koneksi');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  double _distanceMeters(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * pi / 180;
    final dLng = (b.longitude - a.longitude) * pi / 180;
    final h = sin(dLat / 2) * sin(dLat / 2) +
        cos(a.latitude * pi / 180) *
            cos(b.latitude * pi / 180) *
            sin(dLng / 2) *
            sin(dLng / 2);
    return 2 * r * asin(sqrt(h));
  }

  /// Bearing awal (derajat, 0-360) dari titik a ke titik b.
  double _bearingDeg(LatLng a, LatLng b) {
    final lat1 = a.latitude * pi / 180;
    final lat2 = b.latitude * pi / 180;
    final dLng = (b.longitude - a.longitude) * pi / 180;
    final y = sin(dLng) * cos(lat2);
    final x = cos(lat1) * sin(lat2) -
        sin(lat1) * cos(lat2) * cos(dLng);
    return (atan2(y, x) * 180 / pi + 360) % 360;
  }

  void _playRoute() {
    if (_waypoints.length < 2) {
      _toast('Tandai minimal 2 titik rute dulu');
      return;
    }
    _routeTimer?.cancel();
    var segment = 0;
    var travelled = 0.0;
    final speedMs = _routeSpeedKmh * 1000 / 3600;
    setState(() {
      _routePlaying = true;
      _picked = _waypoints.first;
    });
    _play(_waypoints.first,
        speed: speedMs,
        bearing: _bearingDeg(_waypoints[0], _waypoints[1]));
    _routeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (segment >= _waypoints.length - 1) {
        timer.cancel();
        setState(() => _routePlaying = false);
        _toast('Rute selesai');
        return;
      }
      final a = _waypoints[segment];
      final b = _waypoints[segment + 1];
      final segLen = _distanceMeters(a, b);
      final segBearing = _bearingDeg(a, b);
      travelled += speedMs;
      if (travelled >= segLen) {
        segment++;
        travelled = 0;
        if (segment < _waypoints.length) {
          setState(() => _picked = _waypoints[segment]);
          _play(_waypoints[segment],
              speed: speedMs,
              bearing: segment < _waypoints.length - 1
                  ? _bearingDeg(_waypoints[segment], _waypoints[segment + 1])
                  : segBearing);
          _animatedMove(_waypoints[segment], _map.camera.zoom);
        }
        return;
      }
      final t = segLen == 0 ? 1.0 : travelled / segLen;
      final pos = LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
      setState(() => _picked = pos);
      _play(pos, speed: speedMs, bearing: segBearing);
    });
  }

  void _showPointMenu(LatLng point) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
                '${point.latitude.toStringAsFixed(7)}, ${point.longitude.toStringAsFixed(7)}',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 14),
            ListTile(
              leading: const Icon(Icons.copy, color: _navy),
              title: const Text('Salin koordinat'),
              onTap: () {
                Clipboard.setData(ClipboardData(
                    text:
                        '${point.latitude.toStringAsFixed(7)}, ${point.longitude.toStringAsFixed(7)}'));
                Navigator.pop(ctx);
                _toast('Koordinat tersalin');
              },
            ),
            ListTile(
              leading: const Icon(Icons.map, color: _navy),
              title: const Text('Buka di Google Maps'),
              onTap: () {
                Navigator.pop(ctx);
                _channel.invokeMethod('openUrl', {
                  'url':
                      'https://www.google.com/maps/search/?api=1&query=${point.latitude},${point.longitude}'
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.play_arrow, color: _navy),
              title: const Text('Simulasi di titik ini'),
              onTap: () {
                Navigator.pop(ctx);
                _showLocationInfo(point);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showLocationInfo(LatLng point,
      {SavedLocation? existing, bool fromHistory = false}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    if (existing == null) {
      _reverseGeocode(point.latitude, point.longitude).then((name) {
        if (name != null && nameCtrl.text.isEmpty) nameCtrl.text = name;
      });
    }
    final latCtrl =
        TextEditingController(text: point.latitude.toStringAsFixed(7));
    final lngCtrl =
        TextEditingController(text: point.longitude.toStringAsFixed(7));

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Location Info',
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (ctx, anim, _, child) => ScaleTransition(
        scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
        child: FadeTransition(opacity: anim, child: child),
      ),
      pageBuilder: (ctx, _, __) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('∞ Location Info ∞',
            textAlign: TextAlign.center,
            style: TextStyle(color: _navy, fontWeight: FontWeight.bold)),
        content: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _navy,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field('Name :', nameCtrl),
              _field('Latitude :', latCtrl, number: true),
              _field('Longtitude :', lngCtrl, number: true),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        actions: [
          if (existing != null)
            _dialogButton('DELETE', () {
              setState(() {
                _favorites.remove(existing);
                _history.remove(existing);
              });
              _save();
              Navigator.pop(ctx);
            }),
          const SizedBox(width: 10),
          _dialogButton(existing == null ? 'SAVE' : 'UPDATE', () {
            final lat = double.tryParse(latCtrl.text) ?? point.latitude;
            final lng = double.tryParse(lngCtrl.text) ?? point.longitude;
            setState(() {
              if (existing != null) {
                existing
                  ..name = nameCtrl.text
                  ..lat = lat
                  ..lng = lng;
              } else {
                _favorites.insert(
                    0,
                    SavedLocation(
                        name: nameCtrl.text.isEmpty
                            ? 'Lokasi Favorit'
                            : nameCtrl.text,
                        lat: lat,
                        lng: lng));
              }
            });
            _save();
            Navigator.pop(ctx);
            _toast('Tersimpan');
          }),
          const SizedBox(width: 10),
          _dialogButton('PLAY', () {
            final lat = double.tryParse(latCtrl.text) ?? point.latitude;
            final lng = double.tryParse(lngCtrl.text) ?? point.longitude;
            setState(() {
              _history.insert(
                  0,
                  SavedLocation(
                      name: nameCtrl.text.isEmpty
                          ? 'Lokasi Simulasi'
                          : nameCtrl.text,
                      lat: lat,
                      lng: lng,
                      date: DateTime.now()));
            });
            _save();
            Navigator.pop(ctx);
            _play(LatLng(lat, lng));
          }),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl,
      {bool number = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 15)),
          ),
          Expanded(
            child: TextField(
              controller: ctrl,
              keyboardType: number
                  ? const TextInputType.numberWithOptions(
                      decimal: true, signed: true)
                  : TextInputType.text,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                isDense: true,
                enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white54)),
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dialogButton(String label, VoidCallback onTap) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  void _showMainSetup() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SingleChildScrollView(
          child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                decoration: BoxDecoration(
                  color: _navy,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.settings, color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Text('Main Setup',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 17)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _setupRow(
                  Icons.bolt,
                  'Fused Location',
                  'Lokasi simulasi juga dikirim ke provider fused (GPS + jaringan) agar konsisten di semua aplikasi.',
                  _fused, (v) {
                setSheet(() => _fused = v);
                setState(() {});
              }),
              _setupRow(
                  Icons.picture_in_picture_alt,
                  'Floating Window',
                  'Tombol melayang di atas aplikasi lain untuk kembali ke aplikasi ini. Butuh izin tampil di atas aplikasi lain.',
                  _floating, (v) async {
                setSheet(() => _floating = v);
                setState(() {});
                if (v) {
                  final ok =
                      await _channel.invokeMethod<bool>('showFloating');
                  if (ok != true) {
                    _toast('Izinkan tampil di atas aplikasi lain dulu');
                    await _channel.invokeMethod('openOverlaySettings');
                  }
                } else {
                  await _channel.invokeMethod('hideFloating');
                }
              }),
              _setupRow(
                  Icons.place,
                  'Marker Nearby',
                  'Menampilkan penanda lokasi Favorite dan History di peta.',
                  _markerNearby, (v) {
                setSheet(() => _markerNearby = v);
                setState(() {});
              }),
              _setupRow(
                  Icons.bar_chart,
                  'Manual Setup',
                  'Atur manual akurasi, ketinggian, kecepatan, dan arah yang dikirim bersama titik simulasi.',
                  _manual, (v) {
                setSheet(() => _manual = v);
                setState(() {});
              }),
              if (_manual)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8E8EE),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      _manualField('Akurasi (m)', _accuracy,
                          (v) => setSheet(() => _accuracy = v)),
                      _manualField('Ketinggian (m)', _altitude,
                          (v) => setSheet(() => _altitude = v)),
                      _manualField('Kecepatan (m/s)', _speed,
                          (v) => setSheet(() => _speed = v)),
                      _manualField('Arah / Bearing (°)', _bearing,
                          (v) => setSheet(() => _bearing = v)),
                    ],
                  ),
                ),
              _setupRow(
                  Icons.gps_fixed,
                  'Goyangan Alami',
                  'Titik bergeser acak beberapa meter seperti GPS asli, tidak diam membeku.',
                  _jitter, (v) {
                setSheet(() => _jitter = v);
                setState(() {});
              }),
              if (_jitter)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8E8EE),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: _manualField('Radius goyangan (m)', _jitterRadius,
                      (v) => setSheet(() => _jitterRadius = v)),
                ),
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8E8EE),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.map, color: _navy),
                        SizedBox(width: 14),
                        Text('Jenis Maps',
                            style: TextStyle(
                                color: _navy,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _mapTypes.entries.map((e) {
                        final selected = _mapType == e.key;
                        return ChoiceChip(
                          label: Text(e.value),
                          selected: selected,
                          selectedColor: _navy,
                          labelStyle: TextStyle(
                              color: selected ? Colors.white : _navy,
                              fontWeight: FontWeight.bold),
                          onSelected: (_) {
                            setSheet(() => _mapType = e.key);
                            setState(() {});
                            _save();
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () =>
                      _channel.invokeMethod('openDeveloperOptions'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('GOTO DEVELOPER OPTIONS',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    _save();
                    Navigator.pop(ctx);
                    _toast('Pengaturan diterapkan');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('APPLY!',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  Widget _manualField(String label, double value, ValueChanged<double> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: _navy, fontSize: 14))),
          SizedBox(
            width: 90,
            child: TextFormField(
              initialValue: value.toString(),
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              textAlign: TextAlign.right,
              decoration: const InputDecoration(isDense: true),
              onChanged: (t) => onChanged(double.tryParse(t) ?? value),
            ),
          ),
        ],
      ),
    );
  }

  Widget _setupRow(IconData icon, String label, String description, bool value,
      ValueChanged<bool> onChanged) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE8E8EE),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: _navy),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: _navy,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                const SizedBox(height: 2),
                Text(description,
                    style:
                        const TextStyle(color: Colors.black54, fontSize: 12)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: _navy,
          ),
          Text(value ? 'ON' : 'OFF',
              style: const TextStyle(color: _navy, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  void _showList({required bool favorites}) {
    final items = favorites ? _favorites : _history;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.75,
        child: Column(
          children: [
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              decoration: BoxDecoration(
                color: _dark,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                favorites
                    ? '☰ Total Favorite : ${items.length}'
                    : '∞ History Location ∞',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 17),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _exportGpx(items, favorites),
                    icon: const Icon(Icons.file_download,
                        color: _navy, size: 20),
                    label: const Text('Ekspor GPX',
                        style: TextStyle(
                            color: _navy, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: _navy)),
                  ),
                ),
                if (!favorites) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _history.clear());
                        _save();
                        Navigator.pop(ctx);
                        _toast('History dibersihkan');
                      },
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      label: const Text('Bersihkan',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.redAccent)),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: items.isEmpty
                  ? const Center(child: Text('Belum ada data'))
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final item = items[i];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: _dark,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              _animatedMove(LatLng(item.lat, item.lng), 16);
                              _showLocationInfo(LatLng(item.lat, item.lng),
                                  existing: item,
                                  fromHistory: !favorites);
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    favorites
                                        ? 'Nama : ${item.name}'
                                        : 'Lokasi: ${item.name}',
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 15)),
                                Text('Latitude: ${item.lat}',
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 15)),
                                Text('Longitude : ${item.lng}',
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 15)),
                                if (item.date != null)
                                  Text('History Date : ${_fmtDate(item.date!)}',
                                      style: const TextStyle(
                                          color: Colors.white70, fontSize: 15)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: 16,
              onTap: (_, point) {
                if (_routeMode) {
                  setState(() => _waypoints.add(point));
                  return;
                }
                setState(() => _picked = point);
                _showLocationInfo(point);
              },
              onLongPress: (_, point) => _showPointMenu(point),
              onPositionChanged: (camera, _) {
                _center = camera.center;
              },
            ),
            children: [
              TileLayer(
                key: ValueKey(_mapType),
                urlTemplate: _tileUrl,
                userAgentPackageName: 'com.doctorponsl.simulasi_gps',
              ),
              if (_mapType == 'hybrid')
                TileLayer(
                  urlTemplate:
                      'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
                  userAgentPackageName: 'com.doctorponsl.simulasi_gps',
                ),
              if (_markerNearby)
                MarkerLayer(markers: [
                  for (final f in _favorites)
                    Marker(
                      point: LatLng(f.lat, f.lng),
                      width: 34,
                      height: 34,
                      child: const Icon(Icons.star,
                          color: Colors.amber, size: 34),
                    ),
                  for (final h in _history.take(20))
                    Marker(
                      point: LatLng(h.lat, h.lng),
                      width: 28,
                      height: 28,
                      child: const Icon(Icons.history,
                          color: Colors.deepPurple, size: 28),
                    ),
                ]),
              if (_realPos != null)
                MarkerLayer(markers: [
                  Marker(
                    point: _realPos!,
                    width: 22,
                    height: 22,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A73E8),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 4)
                        ],
                      ),
                    ),
                  ),
                ]),
              if (_waypoints.length >= 2)
                PolylineLayer(polylines: [
                  Polyline(
                      points: _waypoints,
                      strokeWidth: 4,
                      color: Colors.deepPurple),
                ]),
              if (_waypoints.isNotEmpty)
                MarkerLayer(markers: [
                  for (var i = 0; i < _waypoints.length; i++)
                    Marker(
                      point: _waypoints[i],
                      width: 30,
                      height: 30,
                      child: CircleAvatar(
                        backgroundColor: Colors.deepPurple,
                        child: Text('${i + 1}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                ]),
              if (_picked != null)
                MarkerLayer(markers: [
                  Marker(
                    point: _picked!,
                    width: 48,
                    height: 48,
                    child: const Icon(Icons.location_on,
                        color: Colors.red, size: 48),
                  ),
                ]),
            ],
          ),
          // Info koordinat kiri atas
          Positioned(
            top: 44,
            left: 12,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Lat : ${_center.latitude.toStringAsFixed(7)}\n'
                'Long : ${_center.longitude.toStringAsFixed(7)}',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
          // Pencarian alamat
          Positioned(
            top: 44,
            left: 150,
            right: 76,
            child: Column(
              children: [
                Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(28),
                  child: TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _searchPlace,
                    decoration: InputDecoration(
                      hintText: 'Cari alamat / tempat…',
                      prefixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2)))
                          : const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() {
                          _searchCtrl.clear();
                          _searchResults = [];
                        }),
                      ),
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (_searchResults.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 6)
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final r in _searchResults)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.place, color: _navy),
                            title: Text(r['display_name'] as String? ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13)),
                            onTap: () {
                              final lat =
                                  double.parse(r['lat'] as String);
                              final lng =
                                  double.parse(r['lon'] as String);
                              final point = LatLng(lat, lng);
                              setState(() {
                                _searchResults = [];
                                _picked = point;
                              });
                              _animatedMove(point, 16);
                              _showLocationInfo(point);
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // Tombol kanan
          Positioned(
            right: 14,
            top: 120,
            child: Column(
              children: [
                _roundButton(Icons.settings, _showMainSetup),
                const SizedBox(height: 12),
                _roundButton(Icons.star, () => _showList(favorites: true)),
                const SizedBox(height: 12),
                _roundButton(Icons.history, () => _showList(favorites: false)),
                const SizedBox(height: 12),
                _roundButton(Icons.my_location, _goToRealLocation),
                const SizedBox(height: 12),
                Material(
                  color: _routeMode ? Colors.deepPurple : _navy,
                  shape: const CircleBorder(),
                  elevation: 4,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _routeMode = !_routeMode),
                    child: const Padding(
                      padding: EdgeInsets.all(13),
                      child: Icon(Icons.route, color: Colors.white, size: 24),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Panel rute
          if (_routeMode)
            Positioned(
              left: 14,
              right: 14,
              bottom: 128,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.deepPurple,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                        'Mode Rute: ketuk peta untuk menambah titik (${_waypoints.length} titik)',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('Kecepatan',
                            style: TextStyle(color: Colors.white)),
                        Expanded(
                          child: Slider(
                            value: _routeSpeedKmh,
                            min: 5,
                            max: 80,
                            divisions: 15,
                            activeColor: Colors.white,
                            onChanged: (v) =>
                                setState(() => _routeSpeedKmh = v),
                            onChangeEnd: (_) => _save(),
                          ),
                        ),
                        Text('${_routeSpeedKmh.round()} km/jam',
                            style: const TextStyle(color: Colors.white)),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _routePlaying ? _stop : _playRoute,
                            icon: Icon(
                                _routePlaying ? Icons.stop : Icons.play_arrow),
                            label: Text(_routePlaying
                                ? 'Berhenti'
                                : 'Jalankan Rute'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _waypoints.clear()),
                            icon: const Icon(Icons.delete, color: Colors.white),
                            label: const Text('Hapus Titik',
                                style: TextStyle(color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          // Panel bawah
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 26),
              decoration: const BoxDecoration(
                color: _dark,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: _playing ? _stop : null,
                    child: CircleAvatar(
                      radius: 30,
                      backgroundColor:
                          _playing ? Colors.green : Colors.white24,
                      child: const Icon(Icons.power_settings_new,
                          color: Colors.white, size: 30),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_playing ? 'Simulasi Aktif' : 'Simulasi GPS',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 17)),
                        Text(
                          _picked == null
                              ? 'Ketuk peta untuk memilih titik lokasi'
                              : 'Lat ${_picked!.latitude.toStringAsFixed(6)}, '
                                  'Long ${_picked!.longitude.toStringAsFixed(6)}',
                          style: const TextStyle(color: Colors.white60),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _shortcut('GoPartner', 'com.gojek.partner'),
                            const SizedBox(width: 8),
                            _shortcut('Grab Driver', 'com.grabtaxi.driver2'),
                            const SizedBox(width: 8),
                            _shortcut('ShopeeFood', 'com.shopee.foody.driver'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shortcut(String label, String package) {
    return OutlinedButton(
      onPressed: () async {
        final ok = await _channel
            .invokeMethod<bool>('launchApp', {'package': package});
        if (ok != true) _toast('$label tidak terpasang di HP ini');
      },
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white38),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onTap) {
    return Material(
      color: _navy,
      shape: const CircleBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }
}
