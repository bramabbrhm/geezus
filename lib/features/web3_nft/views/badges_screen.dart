import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/services/gym_store.dart';
import '../controllers/web3_nft_controller.dart';
import '../models/nft_badge_model.dart';

class BadgesScreen extends StatefulWidget {
  const BadgesScreen({super.key});

  @override
  State<BadgesScreen> createState() => _BadgesScreenState();
}

class _BadgesScreenState extends State<BadgesScreen> {
  static const Color _primaryColor = Color(0xFF6C5CE7);
  static const Color _cardColor = Color(0xFF1E1E2C);
  static const Color _bgColor = Color(0xFF121212);

  late final Web3NftController _controller;

  @override
  void initState() {
    super.initState();
    _controller = Web3NftController();
    _controller.addListener(_onControllerUpdate);
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleMint(NftBadgeModel badge) async {
    final result = await _controller.mintBadge(badge.id);

    if (!mounted) return;

    if (result != null) {
      _showMintSuccessDialog(result);
    } else if (_controller.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text(_controller.lastError!),
        ),
      );
    }
  }

  void _showMintSuccessDialog(NftBadgeModel badge) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFF8247E5),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.verified_rounded, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Badge Berhasil Diklaim!',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: badge.badgeColor.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: badge.badgeColor, width: 3),
                  boxShadow: [
                    BoxShadow(
                      color: badge.badgeColor.withValues(alpha: 0.4),
                      blurRadius: 20,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: Icon(badge.icon, color: badge.badgeColor, size: 48),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                badge.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Center(
              child: Text(
                'Token ID: ${badge.tokenId ?? "-"} • Standard ERC-721',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            const SizedBox(height: 16),
            const Divider(color: Colors.white12),
            const SizedBox(height: 8),
            const Text(
              'Jaringan Blockchain:',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const Text(
              'Polygon Amoy Testnet (Chain ID 80002)',
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            const Text(
              'Transaction Hash:',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: _bgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      badge.txHash ?? '-',
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Salin TX Hash',
                    onPressed: () {
                      if (badge.txHash != null) {
                        Clipboard.setData(ClipboardData(text: badge.txHash!));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('TX Hash disalin ke clipboard!')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF8247E5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Simulasi Explorer: ${Web3NftController.explorerBaseUrl}${badge.txHash ?? ""}',
                  ),
                ),
              );
            },
            child: const Text('Cek Explorer', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        title: const Text(
          'Pencapaian Badge',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: _cardColor,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Banner Status Wallet & Polygon Amoy Network
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF281C4F), Color(0xFF1E1E2C)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF8247E5).withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: Colors.greenAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Polygon Amoy Testnet',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8247E5).withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'ID: 80002',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Connected Wallet (Simulated):',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          Web3NftController.walletAddress,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: 'Salin Alamat Wallet',
                        onPressed: () {
                          Clipboard.setData(const ClipboardData(text: Web3NftController.walletAddress));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Alamat wallet disalin!')),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Badge Terklaim: ${_controller.mintedCount} / ${_controller.badges.length}',
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Unlocked: ${_controller.unlockedCount}',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Progress bar keseluruhan klaim badge
                  _buildOverallProgressBar(),
                ],
              ),
            ),
            const SizedBox(height: 20),

            const Text(
              'Milestone Medals',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Capai milestone latihan gym dan lari untuk membuka dan mengklaim Badge prestasi Anda.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 16),

            // List Card Badge NFT
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _controller.badges.length,
              separatorBuilder: (context, i) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                final badge = _controller.badges[index];
                return _buildBadgeCard(badge);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Progress bar keseluruhan badge terklaim
  Widget _buildOverallProgressBar() {
    final total = _controller.badges.length;
    final minted = _controller.mintedCount;
    final progress = total == 0 ? 0.0 : minted / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: Colors.white12,
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF8247E5)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$minted dari $total badge terklaim',
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
      ],
    );
  }

  /// Progress per-badge berdasarkan kondisi milestone masing-masing
  double _getBadgeProgress(NftBadgeModel badge) {
    if (badge.isMinted || badge.isUnlocked) return 1.0;
    final runKm = GymStore.instance.weeklyRunKm;
    final gymVol = GymStore.instance.totalVolumeKg;

    switch (badge.id) {
      case 'first_5k':
        return (runKm / 5.0).clamp(0.0, 1.0);
      case 'speed_demon':
        return (runKm / 10.0).clamp(0.0, 1.0);
      case 'century_lifter':
        return (gymVol / 1000.0).clamp(0.0, 1.0);
      default:
        return 0.0;
    }
  }

  /// Label progres per-badge
  String _getBadgeProgressLabel(NftBadgeModel badge) {
    if (badge.isMinted || badge.isUnlocked) return 'Selesai';
    final runKm = GymStore.instance.weeklyRunKm;
    final gymVol = GymStore.instance.totalVolumeKg;

    switch (badge.id) {
      case 'first_5k':
        return '${runKm.toStringAsFixed(1)} / 5.0 km';
      case 'speed_demon':
        return '${runKm.toStringAsFixed(1)} / 10.0 km';
      case 'century_lifter':
        return '${gymVol.toInt()} / 1000 kg';
      default:
        return 'Belum terbuka';
    }
  }

  Widget _buildBadgeCard(NftBadgeModel badge) {
    final bool isMintingThis = _controller.isBadgeMinting(badge.id);
    final double progress = _getBadgeProgress(badge);
    final String progressLabel = _getBadgeProgressLabel(badge);

    // Glow hanya untuk badge yang unlocked/minted
    final List<BoxShadow> glowShadow = (badge.isUnlocked || badge.isMinted)
        ? [
            BoxShadow(
              color: badge.badgeColor.withValues(alpha: badge.isMinted ? 0.35 : 0.2),
              blurRadius: badge.isMinted ? 18 : 10,
              spreadRadius: 1,
              offset: const Offset(0, 2),
            ),
          ]
        : [];

    return AnimatedBuilder(
      animation: GymStore.instance,
      builder: (context, _) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: badge.isMinted
                ? badge.badgeColor.withValues(alpha: 0.6)
                : (badge.isUnlocked ? _primaryColor.withValues(alpha: 0.5) : Colors.white10),
            width: badge.isMinted ? 1.5 : 1,
          ),
          boxShadow: glowShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Ikon Medal dengan glow overlay untuk yang unlocked
                _buildBadgeIcon(badge),
                const SizedBox(width: 14),

                // Detail Teks Badge
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              badge.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          _buildStatusChip(badge),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        badge.category.toUpperCase(),
                        style: TextStyle(
                          color: badge.badgeColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        badge.description,
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Progress bar per-badge (kecuali boss_slayer yang manual)
            if (!badge.isMinted && badge.id != 'boss_slayer') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: Colors.white10,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          badge.isUnlocked ? badge.badgeColor : Colors.white38,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    progressLabel,
                    style: TextStyle(
                      color: badge.isUnlocked ? badge.badgeColor : Colors.white38,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 14),
            const Divider(color: Colors.white10),
            const SizedBox(height: 8),

            // Action Section
            if (badge.isMinted) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'TX: ${badge.txHash != null ? "${badge.txHash!.substring(0, 10)}...${badge.txHash!.substring(badge.txHash!.length - 6)}" : "-"}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _showMintSuccessDialog(badge),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Detail Badge', style: TextStyle(color: Colors.amberAccent, fontSize: 12)),
                  ),
                ],
              ),
            ] else if (badge.isUnlocked) ...[
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Gas: ~0.002 POL • Polygon Amoy',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8247E5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    onPressed: isMintingThis ? null : () => _handleMint(badge),
                    icon: isMintingThis
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.token_rounded, color: Colors.white, size: 16),
                    label: Text(
                      isMintingThis ? 'Mengklaim...' : 'Klaim Badge',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '🔒 Kunci milestone belum tercapai',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  TextButton(
                    onPressed: () => _controller.toggleUnlock(badge.id),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                    ),
                    child: const Text(
                      'Test Unlock',
                      style: TextStyle(color: _primaryColor, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Ikon badge dengan efek glow untuk yang unlocked/minted
  Widget _buildBadgeIcon(NftBadgeModel badge) {
    return Stack(
      alignment: Alignment.topRight,
      children: [
        Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            color: badge.isUnlocked
                ? badge.badgeColor.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.05),
            shape: BoxShape.circle,
            border: Border.all(
              color: badge.isUnlocked ? badge.badgeColor : Colors.white24,
              width: 2,
            ),
            boxShadow: (badge.isUnlocked || badge.isMinted)
                ? [
                    BoxShadow(
                      color: badge.badgeColor.withValues(alpha: 0.3),
                      blurRadius: 12,
                      spreadRadius: 2,
                    ),
                  ]
                : [],
          ),
          child: Icon(
            badge.icon,
            color: badge.isUnlocked ? badge.badgeColor : Colors.white38,
            size: 32,
          ),
        ),
        // Checkmark kecil di pojok kanan atas jika sudah minted
        if (badge.isMinted)
          Container(
            width: 18,
            height: 18,
            decoration: const BoxDecoration(
              color: Colors.greenAccent,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check, color: Colors.black, size: 11),
          ),
      ],
    );
  }

  /// Chip status badge (TERKUNCI / SIAP KLAIM / TERKLAIM)
  Widget _buildStatusChip(NftBadgeModel badge) {
    Color bg;
    Color textColor;
    String label;

    if (badge.isMinted) {
      bg = Colors.greenAccent.withValues(alpha: 0.2);
      textColor = Colors.greenAccent;
      label = 'TERKLAIM';
    } else if (badge.isUnlocked) {
      bg = _primaryColor.withValues(alpha: 0.2);
      textColor = _primaryColor;
      label = 'SIAP KLAIM';
    } else {
      bg = Colors.white10;
      textColor = Colors.white54;
      label = 'TERKUNCI';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
