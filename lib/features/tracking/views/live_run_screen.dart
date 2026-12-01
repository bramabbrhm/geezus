import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../../core/services/gym_store.dart';
import '../../../core/storage/sqlite_helper.dart';

class LiveRunScreen extends StatefulWidget {
  const LiveRunScreen({super.key});

  @override
  State<LiveRunScreen> createState() => _LiveRunScreenState();
}

class _LiveRunScreenState extends State<LiveRunScreen> {
  static const Color _primaryColor = Color(0xFF6C5CE7);
  static const Color _cardColor = Color(0xFF1E1E2C);
  static const Color _bgColor = Color(0xFF121212);

  // Tracking state
  bool _isTracking = false;
  bool _isMapReady = false;
  final List<LatLng> _routePoints = [];
  double _totalDistanceMeters = 0.0;
  StreamSubscription<Position>? _positionSubscription;

  // Duration timer
  int _elapsedSeconds = 0;
  Timer? _durationTimer;

  // Default position (Jakarta) — will be replaced once GPS returns real coords
  LatLng _currentPosition = const LatLng(-6.200000, 106.816666);
  bool _hasRealPosition = false;
  final MapController _mapController = MapController();

  // Permission / GPS state messaging
  String? _statusMessage;

  // ── Step Counter & Sensor state ───────────────────────────────────────────
  StreamSubscription<UserAccelerometerEvent>? _accelSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;

  int _stepCount = 0;
  final int _dailyGoal = 10000;
  bool _canCountStep = true;
  bool _sensorAvailable = true;

  double _gyroX = 0.0;
  double _gyroY = 0.0;
  double _gyroZ = 0.0;

  bool _isStepsLoading = true;
  String _todayKey = '';
  Timer? _saveDebounce;

  // Tab state: 0 = Map/Run, 1 = Sensor & Steps
  int _selectedTab = 0;

  // Preferensi satuan jarak
  final _storage = const FlutterSecureStorage();
  String _distanceUnit = 'km';

  @override
  void initState() {
    super.initState();
    if (!GymStore.instance.isLoaded) {
      GymStore.instance.loadFromDatabase();
    }
    _checkLocationPermission();
    _todayKey = DateTime.now().toIso8601String().substring(0, 10);
    _loadTodaySteps();
    _initSensors();
    _loadDistanceUnit();
  }

  Future<void> _loadDistanceUnit() async {
    final unit = await _storage.read(key: 'pref_distance_unit');
    if (mounted && unit != null) setState(() => _distanceUnit = unit);
  }

  /// Format jarak (meter → km atau miles) sesuai preferensi
  String _formatDist(double meters) {
    if (_distanceUnit == 'miles') {
      final mi = meters / 1609.344;
      return '${mi.toStringAsFixed(2)} mi';
    }
    return '${(meters / 1000).toStringAsFixed(2)} km';
  }

  /// Format jarak langkah (km → km atau miles)
  String _formatStepDist(double km) {
    if (_distanceUnit == 'miles') {
      return '${(km * 0.621371).toStringAsFixed(2)} mi';
    }
    return '${km.toStringAsFixed(2)} km';
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _durationTimer?.cancel();
    _mapController.dispose();
    _accelSubscription?.cancel();
    _gyroSubscription?.cancel();
    _saveDebounce?.cancel();
    _persistSteps();
    super.dispose();
  }

  // ── Step Counter persistence ──────────────────────────────────────────────

  Future<void> _loadTodaySteps() async {
    try {
      final row = await SqliteHelper.instance.getTodayStepCount();
      if (row != null && row['date'] == _todayKey) {
        final saved = (row['step_count'] as num?)?.toInt() ?? 0;
        if (mounted) setState(() => _stepCount = saved);
      }
    } catch (e) {
      debugPrint('LiveRun: loadTodaySteps error: $e');
    } finally {
      if (mounted) setState(() => _isStepsLoading = false);
    }
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(seconds: 3), _persistSteps);
  }

  Future<void> _persistSteps() async {
    try {
      final km = _stepCount * 0.00075;
      final cal = (_stepCount * 0.04).round();
      await SqliteHelper.instance.saveStepCount(
        steps: _stepCount,
        estimatedKm: km,
        estimatedCalories: cal,
      );
    } catch (e) {
      debugPrint('LiveRun: persistSteps error: $e');
    }
  }

  // ── Sensor init ───────────────────────────────────────────────────────────

  void _initSensors() {
    try {
      _accelSubscription = userAccelerometerEventStream().listen(
        (UserAccelerometerEvent event) {
          if (!mounted) return;
          final double magnitude = sqrt(
            event.x * event.x + event.y * event.y + event.z * event.z,
          );
          if (magnitude > 11.5 && _canCountStep) {
            setState(() {
              _stepCount++;
              _canCountStep = false;
            });
            Future.delayed(const Duration(milliseconds: 350), () {
              if (mounted) setState(() => _canCountStep = true);
            });
            _scheduleSave();
          }
        },
        onError: (_) {
          if (mounted) setState(() => _sensorAvailable = false);
        },
      );

      _gyroSubscription = gyroscopeEventStream().listen(
        (GyroscopeEvent event) {
          if (!mounted) return;
          setState(() {
            _gyroX = event.x;
            _gyroY = event.y;
            _gyroZ = event.z;
          });
        },
        onError: (_) {},
      );
    } catch (e) {
      debugPrint('Sensor init failed: $e');
      if (mounted) setState(() => _sensorAvailable = false);
    }
  }

  Future<void> _resetSteps() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardColor,
        title: const Text('Reset Hitungan?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'Hitungan langkah hari ini akan di-reset ke 0.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:
                const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style:
                ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                const Text('Reset', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() => _stepCount = 0);
      await _persistSteps();
    }
  }

  // ── Permission & GPS ──────────────────────────────────────────────────────

  Future<void> _checkLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        setState(() => _statusMessage = 'GPS nonaktif. Aktifkan GPS untuk tracking.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _cardColor,
            content: const Text(
              'Layanan GPS nonaktif. Aktifkan GPS untuk tracking.',
              style: TextStyle(color: Colors.white),
            ),
            action: SnackBarAction(
              label: 'Buka GPS',
              textColor: _primaryColor,
              onPressed: () => Geolocator.openLocationSettings(),
            ),
          ),
        );
      }
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          setState(() => _statusMessage = 'Izin lokasi ditolak.');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Izin akses lokasi ditolak.')),
          );
        }
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() => _statusMessage = 'Izin lokasi ditolak permanen.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _cardColor,
            content: const Text(
              'Izin lokasi ditolak permanen. Buka pengaturan untuk mengizinkan.',
              style: TextStyle(color: Colors.white),
            ),
            action: SnackBarAction(
              label: 'Pengaturan',
              textColor: _primaryColor,
              onPressed: () => Geolocator.openAppSettings(),
            ),
          ),
        );
      }
      return;
    }

    // Permission granted — get current position
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (mounted) {
        setState(() {
          _currentPosition = LatLng(position.latitude, position.longitude);
          _hasRealPosition = true;
          _statusMessage = null;
        });
        _safeMoveMap(_currentPosition, 16.0);
      }
    } catch (e) {
      debugPrint('Error getting initial location: $e');
    }
  }

  void _safeMoveMap(LatLng center, double zoom) {
    if (_isMapReady) {
      try {
        _mapController.move(center, zoom);
      } catch (_) {}
    }
  }

  // ── Tracking control ──────────────────────────────────────────────────────

  void _startTracking() {
    setState(() {
      _isTracking = true;
      _routePoints.clear();
      _totalDistanceMeters = 0.0;
      _elapsedSeconds = 0;
      _routePoints.add(_currentPosition);
    });

    // Start duration timer
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });

    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 3, // only update when moved ≥3 m (reduces GPS jumping)
    );

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (Position position) {
        if (!mounted) return;

        final newPoint = LatLng(position.latitude, position.longitude);
        setState(() {
          if (_routePoints.isNotEmpty) {
            final double addedMeters = const Distance().as(
              LengthUnit.Meter,
              _routePoints.last,
              newPoint,
            );
            // Guard against GPS jumping: ignore jumps > 100m in a single update
            if (addedMeters < 100) {
              _totalDistanceMeters += addedMeters;
            }
          }
          _routePoints.add(newPoint);
          _currentPosition = newPoint;
          _hasRealPosition = true;
        });

        _safeMoveMap(newPoint, 17.0);
      },
      onError: (e) {
        debugPrint('GPS stream error: $e');
      },
    );
  }

  Future<void> _stopTracking() async {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _durationTimer?.cancel();
    _durationTimer = null;

    final double runKm = _totalDistanceMeters / 1000;

    if (runKm > 0.01) {
      // Persist to GymStore (in-memory + SQLite)
      GymStore.instance.addRunDistance(runKm);
      final int bossDmg = (runKm * 25).round();
      final int calories = (runKm * 65).round(); // ~65 kcal per km

      await GymStore.instance.insertRunRecord(
        distanceKm: runKm,
        durationSeconds: _elapsedSeconds,
        estimatedCalories: calories,
        bossDamage: bossDmg,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _primaryColor,
            duration: const Duration(seconds: 4),
            content: Text(
              '🏃 Lari Selesai! '
              '+${runKm.toStringAsFixed(2)} km '
              '(+$bossDmg Speed DMG, +$calories kcal) '
              'tersimpan ke Dungeon!',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
    } else if (mounted && runKm > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Jarak terlalu pendek untuk dicatat (<10m).'),
        ),
      );
    }

    if (mounted) {
      setState(() => _isTracking = false);
    }
  }

  void _toggleTracking() {
    if (_isTracking) {
      _stopTracking();
    } else {
      _startTracking();
    }
  }

  String _formatDuration(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final double runKm = _totalDistanceMeters / 1000;
    final int estimatedRunDamage = (runKm * 25).round();

    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        title: const Text(
          'Live Run Tracking',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: _cardColor,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Tab switcher
            Container(
              color: _cardColor,
              child: Row(
                children: [
                  _buildTab(0, Icons.map_outlined, 'MAP & RUN'),
                  _buildTab(1, Icons.directions_walk, 'SENSOR & STEPS'),
                ],
              ),
            ),

            // Status message (permission denied / GPS off) — only on map tab
            if (_selectedTab == 0 && _statusMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                color: Colors.orange.withValues(alpha: 0.15),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber,
                        color: Colors.orange, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style:
                            const TextStyle(color: Colors.orange, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            if (_selectedTab == 0) ...[
              // Real-time stats panel
              Container(
                padding: const EdgeInsets.all(14),
                color: _cardColor,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildStatItem(
                        'JARAK', _formatDist(_totalDistanceMeters), Colors.white),
                    _buildDivider(),
                    _buildStatItem('WAKTU', _formatDuration(_elapsedSeconds),
                        Colors.cyanAccent),
                    _buildDivider(),
                    _buildStatItem('EST. DMG', '+$estimatedRunDamage', Colors.amber),
                    _buildDivider(),
                    _buildStatItem(
                        'STATUS',
                        _isTracking ? 'RUNNING' : 'STOPPED',
                        _isTracking ? Colors.greenAccent : Colors.redAccent),
                  ],
                ),
              ),

              // Map
              Expanded(
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: _currentPosition,
                        initialZoom: 15.0,
                        onMapReady: () {
                          setState(() => _isMapReady = true);
                          _safeMoveMap(_currentPosition, 15.0);
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.geezus.app',
                        ),
                        if (_routePoints.length >= 2)
                          PolylineLayer(
                            polylines: [
                              Polyline(
                                points: _routePoints,
                                strokeWidth: 5.0,
                                color: _primaryColor,
                              ),
                            ],
                          ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: _currentPosition,
                              width: 44,
                              height: 44,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _primaryColor.withValues(alpha: 0.25),
                                  shape: BoxShape.circle,
                                  border:
                                      Border.all(color: _primaryColor, width: 3),
                                ),
                                child: const Icon(
                                  Icons.directions_run_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),

                    // Not-real-position warning
                    if (!_hasRealPosition)
                      Positioned(
                        top: 10,
                        left: 16,
                        right: 16,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '⚠️ Posisi default (Jakarta) — GPS belum mendapat fix lokasi nyata',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w500),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),

                    // Re-center button
                    Positioned(
                      right: 16,
                      bottom: 16,
                      child: FloatingActionButton.small(
                        heroTag: 'recenter',
                        backgroundColor: _cardColor,
                        child: const Icon(Icons.my_location,
                            color: Colors.white),
                        onPressed: () => _safeMoveMap(_currentPosition, 17.0),
                      ),
                    ),
                  ],
                ),
              ),

              // Start / Stop button
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: _cardColor,
                  border: Border(top: BorderSide(color: Colors.white10)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          _isTracking ? Colors.redAccent : _primaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    onPressed: _toggleTracking,
                    icon: Icon(
                      _isTracking
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                    ),
                    label: Text(
                      _isTracking ? 'STOP & SIMPAN HASIL' : 'MULAI TRACKING',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ] else ...[
              // ── Sensor & Step Counter tab ──────────────────────────────────
              Expanded(
                child: _isStepsLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: Color(0xFF6C5CE7)))
                    : _buildSensorTab(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Tab switcher widget ───────────────────────────────────────────────────

  Widget _buildTab(int index, IconData icon, String label) {
    final bool isSelected = _selectedTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? _primaryColor : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 16,
                  color: isSelected ? _primaryColor : Colors.white38),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? _primaryColor : Colors.white38,
                  fontSize: 11,
                  fontWeight:
                      isSelected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Sensor & Step Counter UI ──────────────────────────────────────────────

  Widget _buildSensorTab() {
    final double progress = (_stepCount / _dailyGoal).clamp(0.0, 1.0);
    final double estimatedKm = _stepCount * 0.00075;
    final int estimatedCalories = (_stepCount * 0.04).round();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Sensor unavailable warning
          if (!_sensorAvailable)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: Colors.orange.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.sensors_off, color: Colors.orange, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sensor akselerometer tidak tersedia di perangkat ini.',
                      style: TextStyle(color: Colors.orange, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),

          // Step counter panel
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                const Text('Langkah Hari Ini',
                    style: TextStyle(color: Colors.white54, fontSize: 14)),
                const SizedBox(height: 12),
                Text(
                  '$_stepCount',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 56,
                      fontWeight: FontWeight.bold),
                ),
                Text(
                  'Target: $_dailyGoal langkah',
                  style: const TextStyle(
                      color: _primaryColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 12,
                    backgroundColor: Colors.white10,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(_primaryColor),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${(progress * 100).toStringAsFixed(1)}% dari target harian',
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildSubStat(
                        'JARAK', _formatStepDist(estimatedKm)),
                    Container(height: 24, width: 1, color: Colors.white24),
                    _buildSubStat('KALORI*', '$estimatedCalories kcal'),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  '* Estimasi kasar — bukan pengukuran medis',
                  style: TextStyle(color: Colors.white24, fontSize: 10),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Gyroscope panel
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.screen_rotation,
                        color: _primaryColor, size: 20),
                    SizedBox(width: 8),
                    Text('Gyroscope (Kemiringan HP)',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    width: 160,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 100),
                          left: (70 + (_gyroY * 20)).clamp(10.0, 130.0),
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: const BoxDecoration(
                              color: _primaryColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Text('X: ${_gyroX.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12)),
                    Text('Y: ${_gyroY.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12)),
                    Text('Z: ${_gyroZ.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Reset button
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.redAccent),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(25)),
              ),
              onPressed: _resetSteps,
              icon: const Icon(Icons.refresh, color: Colors.redAccent),
              label: const Text(
                'RESET HITUNGAN HARI INI',
                style: TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubStat(String label, String value) {
    return Column(
      children: [
        Text(label,
            style: const TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildStatItem(String title, String val, Color color) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(
              color: Colors.white54, fontSize: 9, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 3),
        Text(
          val,
          style: TextStyle(
              color: color, fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildDivider() =>
      Container(height: 28, width: 1, color: Colors.white12);
}
