import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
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
      home: const HomePage(),
    );
  }
}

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

  Future<void> _play(LatLng point) async {
    try {
      await _channel.invokeMethod('startMock', {
        'lat': point.latitude,
        'lng': point.longitude,
        'fused': _fused,
        'accuracy': _manual ? _accuracy : 3.0,
        'altitude': _manual ? _altitude : 0.0,
        'speed': _manual ? _speed : 0.0,
        'bearing': _manual ? _bearing : 0.0,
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
    await _channel.invokeMethod('stopMock');
    setState(() => _playing = false);
    _toast('Simulasi lokasi berhenti');
  }

  String _fmtDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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
                setState(() => _picked = point);
                _showLocationInfo(point);
              },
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
              ],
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
