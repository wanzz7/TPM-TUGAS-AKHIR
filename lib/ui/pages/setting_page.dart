// lib/pages/settings_page.dart
//
// Halaman pengaturan yang diakses dari tombol di profil.
// Mengatur:
//   1. Zona waktu (WIB / WITA / WIT / London)
//   2. Mata uang harga tiket (IDR / USD / EUR / GBP)
//
// Memanggil SettingsService.instance untuk menyimpan & notifikasi perubahan.

import 'package:flutter/material.dart';
import 'package:warisanbudaya/services/setting_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _svc = SettingsService.instance;

  // ── Warna tema merah-marun konsisten dengan MapPage ──────────────────────
  static const Color _primary = Color(0xFF800000);
  static const Color _accent  = Color(0xFFC0A080);
  static const Color _bg      = Color(0xFFFAF7F2);

  @override
  void initState() {
    super.initState();
    _svc.addListener(_rebuild);
  }

  @override
  void dispose() {
    _svc.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        title: const Text(
          'Pengaturan',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ── Zona Waktu ─────────────────────────────────────────────────
          _SectionHeader(
            icon: Icons.schedule_rounded,
            title: 'Zona Waktu',
            subtitle: 'Jam buka tempat wisata ditampilkan dalam zona ini',
            color: _primary,
          ),
          const SizedBox(height: 12),
          _OptionCard<AppTimezone>(
            options: AppTimezone.values,
            selected: _svc.timezone,
            labelBuilder: (tz) => tz.label,
            leadingBuilder: (tz) => _tzFlag(tz),
            onSelect: (tz) => _svc.setTimezone(tz),
            accentColor: _primary,
          ),

          const SizedBox(height: 28),

          // ── Mata Uang ──────────────────────────────────────────────────
          _SectionHeader(
            icon: Icons.currency_exchange_rounded,
            title: 'Mata Uang Harga Tiket',
            subtitle: 'Harga tiket tempat wisata dikonversi secara real-time',
            color: _primary,
          ),
          const SizedBox(height: 12),
          _OptionCard<AppCurrency>(
            options: AppCurrency.values,
            selected: _svc.currency,
            labelBuilder: (c) => c.label,
            leadingBuilder: (c) => Text(
              c.symbol,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: _primary,
              ),
            ),
            onSelect: (c) => _svc.setCurrency(c),
            accentColor: _primary,
          ),

          const SizedBox(height: 28),

          // ── Status kurs ────────────────────────────────────────────────
          _RatesStatusCard(svc: _svc, primary: _primary, accent: _accent),

          const SizedBox(height: 28),

          // ── Preview ────────────────────────────────────────────────────
          _PreviewCard(svc: _svc, primary: _primary),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _tzFlag(AppTimezone tz) {
    final emoji = switch (tz) {
      AppTimezone.wib    => '🇮🇩',
      AppTimezone.wita   => '🇮🇩',
      AppTimezone.wit    => '🇮🇩',
      AppTimezone.london => '🇬🇧',
    };
    return Text(emoji, style: const TextStyle(fontSize: 22));
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  Widget — Section Header
// ══════════════════════════════════════════════════════════════════════════════

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: color)),
              Text(subtitle,
                  style:
                      const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  Widget — Option Card (generik untuk enum)
// ══════════════════════════════════════════════════════════════════════════════

class _OptionCard<T> extends StatelessWidget {
  final List<T> options;
  final T selected;
  final String Function(T) labelBuilder;
  final Widget Function(T) leadingBuilder;
  final void Function(T) onSelect;
  final Color accentColor;

  const _OptionCard({
    required this.options,
    required this.selected,
    required this.labelBuilder,
    required this.leadingBuilder,
    required this.onSelect,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: options.asMap().entries.map((entry) {
          final idx = entry.key;
          final opt = entry.value;
          final isSelected = opt == selected;
          final isLast = idx == options.length - 1;

          return GestureDetector(
            onTap: () => onSelect(opt),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              decoration: BoxDecoration(
                color: isSelected
                    ? accentColor.withOpacity(0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.vertical(
                  top: idx == 0
                      ? const Radius.circular(16)
                      : Radius.zero,
                  bottom: isLast
                      ? const Radius.circular(16)
                      : Radius.zero,
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 32,
                          child: Center(child: leadingBuilder(opt)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            labelBuilder(opt),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                              color: isSelected
                                  ? accentColor
                                  : Colors.black87,
                            ),
                          ),
                        ),
                        AnimatedOpacity(
                          opacity: isSelected ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: accentColor,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.check,
                                color: Colors.white, size: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isLast)
                    const Divider(height: 1, indent: 60, endIndent: 16),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  Widget — Rates Status Card
// ══════════════════════════════════════════════════════════════════════════════

class _RatesStatusCard extends StatelessWidget {
  final SettingsService svc;
  final Color primary;
  final Color accent;

  const _RatesStatusCard({
    required this.svc,
    required this.primary,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sync_rounded, color: primary, size: 20),
              const SizedBox(width: 8),
              Text(
                'Status Kurs',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: primary),
              ),
              const Spacer(),
              if (svc.isLoadingRates)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: primary),
                )
              else
                TextButton.icon(
                  onPressed: svc.refreshRates,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Perbarui', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: primary,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (svc.ratesError != null)
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: Colors.orange, size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    svc.ratesError!,
                    style: const TextStyle(
                        fontSize: 11, color: Colors.orange),
                  ),
                ),
              ],
            )
          else ...[
            _rateRow('1 USD', svc.rates.idrToUsd, invert: true),
            _rateRow('1 EUR', svc.rates.idrToEur, invert: true),
            _rateRow('1 GBP', svc.rates.idrToGbp, invert: true),
            const SizedBox(height: 4),
            Text(
              'Diperbarui: ${_formatDate(svc.rates.fetchedAt)}',
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rateRow(String label, double idrRate, {bool invert = false}) {
    // idrRate = IDR per 1 unit → invert = 1 unit = X IDR
    final idrValue = invert ? (1 / idrRate) : idrRate;
    final formatted = idrValue >= 1000
        ? 'Rp ${idrValue.toStringAsFixed(0).replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+$)'),
            (m) => '${m[1]}.',
          )}'
        : 'Rp ${idrValue.toStringAsFixed(2)}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87)),
          const Text(' = ',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
          Text(formatted,
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} $h:$m';
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  Widget — Preview Card
// ══════════════════════════════════════════════════════════════════════════════

class _PreviewCard extends StatelessWidget {
  final SettingsService svc;
  final Color primary;

  const _PreviewCard({required this.svc, required this.primary});

  @override
  Widget build(BuildContext context) {
    // Contoh harga tiket Kraton Yogyakarta
    const exampleIdr = 15000.0;
    final exampleConverted = svc.formatAmount(exampleIdr);
    final nowStr = svc.currentTimeFormatted;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primary, primary.withOpacity(0.8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: primary.withOpacity(0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '👁 Pratinjau Pengaturan',
            style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _PreviewChip(
                icon: Icons.schedule,
                label: 'Waktu Sekarang',
                value: nowStr,
              ),
              const SizedBox(width: 10),
              _PreviewChip(
                icon: Icons.confirmation_number_outlined,
                label: 'Tiket Kraton',
                value: exampleConverted,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _PreviewChip({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: Colors.white70, size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 10),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}