import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../controllers/search_routes_controller.dart';
import '../models/route_model.dart';

class SearchRoutesScreen extends StatefulWidget {
  const SearchRoutesScreen({super.key});

  @override
  State<SearchRoutesScreen> createState() => _SearchRoutesScreenState();
}

class _SearchRoutesScreenState extends State<SearchRoutesScreen> {
  static const Color _primaryColor = Color(0xFF6C5CE7);
  static const Color _cardColor = Color(0xFF1E1E2C);
  static const Color _bgColor = Color(0xFF121212);

  late final SearchRoutesController _controller;
  final TextEditingController _searchFieldController = TextEditingController();
  final _storage = const FlutterSecureStorage();

  final List<String> _difficultyFilters = ['All', 'Easy', 'Medium', 'Hard'];
  String _distanceUnit = 'km';

  @override
  void initState() {
    super.initState();
    _controller = SearchRoutesController();
    _controller.addListener(_onControllerUpdate);
    _controller.fetchRoutes();
    _loadUnit();
  }

  Future<void> _loadUnit() async {
    final unit = await _storage.read(key: 'pref_distance_unit');
    if (mounted && unit != null) setState(() => _distanceUnit = unit);
  }

  /// Format jarak rute sesuai satuan preferensi user
  String _formatRouteDist(double km) {
    if (_distanceUnit == 'miles') {
      return '${(km * 0.621371).toStringAsFixed(1)} mi';
    }
    return '${km.toStringAsFixed(1)} km';
  }

  /// Format jarak dari lokasi user ke titik start rute
  String _formatNearbyDist(double km) {
    if (km == double.infinity) return '';
    if (_distanceUnit == 'miles') {
      final mi = km * 0.621371;
      return mi < 0.1 ? '< 0.1 mi' : '${mi.toStringAsFixed(1)} mi dari lokasi';
    }
    return km < 0.1 ? '< 100 m dari lokasi' : '${km.toStringAsFixed(1)} km dari lokasi';
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    _searchFieldController.dispose();
    super.dispose();
  }

  Color _getDifficultyColor(String difficulty) {
    switch (difficulty.toLowerCase()) {
      case 'easy':
        return Colors.greenAccent;
      case 'medium':
        return Colors.orangeAccent;
      case 'hard':
        return Colors.redAccent;
      default:
        return Colors.blueAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        title: const Text(
          'Cari Rute Lari',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: _cardColor,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Bar Pencarian & Filter
          Container(
            padding: const EdgeInsets.all(16),
            color: _cardColor,
            child: Column(
              children: [
                // Input Pencarian
                TextField(
                  controller: _searchFieldController,
                  style: const TextStyle(color: Colors.white),
                  onChanged: (val) => _controller.onSearchQueryChanged(val),
                  decoration: InputDecoration(
                    hintText: 'Cari rute (contoh: UGM, Merapi)...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    prefixIcon: const Icon(Icons.search, color: _primaryColor),
                    suffixIcon: _searchFieldController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: Colors.white54),
                            onPressed: () {
                              _searchFieldController.clear();
                              _controller.onSearchQueryChanged('');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: _bgColor,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Filter Tingkat Kesulitan
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _difficultyFilters.map((difficulty) {
                      final isSelected =
                          _controller.selectedDifficulty.toLowerCase() ==
                              difficulty.toLowerCase();
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            difficulty == 'All' ? 'Semua' : difficulty,
                            style: TextStyle(
                              color: isSelected ? Colors.white : Colors.white70,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          selected: isSelected,
                          selectedColor: _primaryColor,
                          backgroundColor: _bgColor,
                          side: BorderSide(
                            color: isSelected ? _primaryColor : Colors.white12,
                          ),
                          onSelected: (_) {
                            _controller.onDifficultyFilterChanged(difficulty);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // Konten List Rute
          Expanded(
            child: Builder(
              builder: (context) {
                if (_controller.isLoading) {
                  return const Center(
                    child: CircularProgressIndicator(color: _primaryColor),
                  );
                }

                // Error fatal (tidak pernah terjadi karena ada fallback, tapi untuk safety)
                if (_controller.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline,
                              color: Colors.redAccent, size: 48),
                          const SizedBox(height: 16),
                          Text(
                            _controller.errorMessage ?? 'Terjadi kesalahan',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: _primaryColor),
                            onPressed: () => _controller.fetchRoutes(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                if (_controller.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.route_outlined,
                            color: Colors.white24, size: 64),
                        const SizedBox(height: 12),
                        const Text('Rute tidak ditemukan',
                            style: TextStyle(
                                color: Colors.white54,
                                fontSize: 16,
                                fontWeight: FontWeight.w500)),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () {
                            _searchFieldController.clear();
                            _controller.resetFilters();
                          },
                          child: const Text('Reset Filter',
                              style: TextStyle(color: _primaryColor)),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  color: _primaryColor,
                  backgroundColor: _cardColor,
                  onRefresh: () => _controller.fetchRoutes(),
                  child: Column(
                    children: [
                      // Banner jika menggunakan data lokal (Supabase belum dikonfigurasi)
                      if (_controller.usingLocalFallback)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline,
                                  color: Colors.amber, size: 16),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Menampilkan rute contoh lokal. Hubungkan tabel '
                                  '"routes" di Supabase untuk rute dari server.',
                                  style: TextStyle(
                                      color: Colors.amber,
                                      fontSize: 11,
                                      height: 1.4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _controller.routes.length,
                          separatorBuilder: (ctx, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final route = _controller.routes[index];
                            return _buildRouteCard(route);
                          },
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
    );
  }

  Widget _buildRouteCard(RouteModel route) {
    final diffColor = _getDifficultyColor(route.difficulty);

    return Container(
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            _controller.selectRoute(route);
            // Kembalikan rute yang dipilih jika dibuka dengan Navigator.push
            Navigator.pop(context, route);
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _primaryColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.directions_run,
                        color: _primaryColor,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            route.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            route.activityType == 'trail_run'
                                ? 'Trail Run'
                                : 'Running',
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: diffColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: diffColor.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        route.difficulty,
                        style: TextStyle(
                          color: diffColor,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                if (route.description != null &&
                    route.description!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    route.description!,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.straighten,
                          size: 16,
                          color: Colors.white54,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _formatRouteDist(route.distanceKm),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 16),
                        const Icon(
                          Icons.category_outlined,
                          size: 16,
                          color: Colors.white54,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          route.activityType,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        // Jarak dari lokasi user (jika tersedia)
                        if (_controller.userPosition != null)
                          Text(
                            _formatNearbyDist(_controller.distanceToRoute(route)),
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        const SizedBox(width: 6),
                        const Text(
                          'Pilih',
                          style: TextStyle(
                            color: _primaryColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.arrow_forward_ios,
                          size: 12,
                          color: _primaryColor,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

