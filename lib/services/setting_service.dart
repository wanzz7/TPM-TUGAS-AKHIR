// lib/services/settings_service.dart
//
// Service singleton untuk menyimpan preferensi timezone & mata uang user.
// Menggunakan shared_preferences agar persist antar sesi.
//
// Dependensi (tambahkan di pubspec.yaml):
//   shared_preferences: ^2.3.0
//   http: ^1.2.0   (sudah ada)

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

// ══════════════════════════════════════════════════════════════════════════════
//  ENUM — Timezone
// ══════════════════════════════════════════════════════════════════════════════

enum AppTimezone {
  wib,    // UTC+7  – Waktu Indonesia Barat
  wita,   // UTC+8  – Waktu Indonesia Tengah
  wit,    // UTC+9  – Waktu Indonesia Timur
  london, // UTC+0 / UTC+1 (BST summer)
}

extension AppTimezoneExt on AppTimezone {
  String get label {
    switch (this) {
      case AppTimezone.wib:    return 'WIB (UTC+7)';
      case AppTimezone.wita:   return 'WITA (UTC+8)';
      case AppTimezone.wit:    return 'WIT (UTC+9)';
      case AppTimezone.london: return 'London (GMT/BST)';
    }
  }

  String get shortLabel {
    switch (this) {
      case AppTimezone.wib:    return 'WIB';
      case AppTimezone.wita:   return 'WITA';
      case AppTimezone.wit:    return 'WIT';
      case AppTimezone.london: return 'London';
    }
  }

  /// Nama timezone IANA untuk DateTime.now() konversi
  String get ianaName {
    switch (this) {
      case AppTimezone.wib:    return 'Asia/Jakarta';
      case AppTimezone.wita:   return 'Asia/Makassar';
      case AppTimezone.wit:    return 'Asia/Jayapura';
      case AppTimezone.london: return 'Europe/London';
    }
  }

  /// Offset dari UTC dalam jam (perkiraan; London pakai DST)
  int get utcOffsetHours {
    switch (this) {
      case AppTimezone.wib:    return 7;
      case AppTimezone.wita:   return 8;
      case AppTimezone.wit:    return 9;
      case AppTimezone.london:
        // Deteksi BST (British Summer Time): akhir Maret – akhir Oktober
        final now = DateTime.now().toUtc();
        final isBST = now.month > 3 && now.month < 10 ||
            (now.month == 3 && now.day >= 25) ||
            (now.month == 10 && now.day < 25);
        return isBST ? 1 : 0;
    }
  }

  /// Konversi DateTime UTC ke timezone ini
  DateTime convertFromUtc(DateTime utc) {
    return utc.add(Duration(hours: utcOffsetHours));
  }

  /// Format jam untuk ditampilkan
  String formatTime(DateTime utc) {
    final local = convertFromUtc(utc);
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m $shortLabel';
  }

  /// Format hari + jam
  String formatDateTime(DateTime utc) {
    final local = convertFromUtc(utc);
    const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    final day = days[local.weekday - 1];
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$day $h:$m $shortLabel';
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  ENUM — Currency
// ══════════════════════════════════════════════════════════════════════════════

enum AppCurrency { idr, usd, eur, gbp }

extension AppCurrencyExt on AppCurrency {
  String get code {
    switch (this) {
      case AppCurrency.idr: return 'IDR';
      case AppCurrency.usd: return 'USD';
      case AppCurrency.eur: return 'EUR';
      case AppCurrency.gbp: return 'GBP';
    }
  }

  String get symbol {
    switch (this) {
      case AppCurrency.idr: return 'Rp';
      case AppCurrency.usd: return '\$';
      case AppCurrency.eur: return '€';
      case AppCurrency.gbp: return '£';
    }
  }

  String get label {
    switch (this) {
      case AppCurrency.idr: return 'Rupiah (IDR)';
      case AppCurrency.usd: return 'US Dollar (USD)';
      case AppCurrency.eur: return 'Euro (EUR)';
      case AppCurrency.gbp: return 'British Pound (GBP)';
    }
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  MODEL — Exchange Rates
// ══════════════════════════════════════════════════════════════════════════════

class ExchangeRates {
  /// Kurs dari IDR ke mata uang lain
  final double idrToUsd;
  final double idrToEur;
  final double idrToGbp;
  final DateTime fetchedAt;

  const ExchangeRates({
    required this.idrToUsd,
    required this.idrToEur,
    required this.idrToGbp,
    required this.fetchedAt,
  });

  /// Fallback hardcoded (dipakai jika API gagal)
  factory ExchangeRates.fallback() => ExchangeRates(
        idrToUsd: 1 / 15800,
        idrToEur: 1 / 17200,
        idrToGbp: 1 / 20100,
        fetchedAt: DateTime.now(),
      );

  double convertFromIdr(double idrAmount, AppCurrency to) {
    switch (to) {
      case AppCurrency.idr: return idrAmount;
      case AppCurrency.usd: return idrAmount * idrToUsd;
      case AppCurrency.eur: return idrAmount * idrToEur;
      case AppCurrency.gbp: return idrAmount * idrToGbp;
    }
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  SERVICE — SettingsService (singleton)
// ══════════════════════════════════════════════════════════════════════════════

class SettingsService extends ChangeNotifier {
  SettingsService._();
  static final SettingsService instance = SettingsService._();

  // ── State ─────────────────────────────────────────────────────────────────
  AppTimezone _timezone = AppTimezone.wib;
  AppCurrency _currency = AppCurrency.idr;
  ExchangeRates _rates = ExchangeRates.fallback();
  bool _isLoadingRates = false;
  String? _ratesError;
  bool _initialized = false;

  // ── Getters ───────────────────────────────────────────────────────────────
  AppTimezone get timezone => _timezone;
  AppCurrency get currency => _currency;
  ExchangeRates get rates => _rates;
  bool get isLoadingRates => _isLoadingRates;
  String? get ratesError => _ratesError;

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final prefs = await SharedPreferences.getInstance();
    final tzIndex = prefs.getInt('app_timezone') ?? 0;
    final curIndex = prefs.getInt('app_currency') ?? 0;

    _timezone = AppTimezone.values[tzIndex.clamp(0, AppTimezone.values.length - 1)];
    _currency = AppCurrency.values[curIndex.clamp(0, AppCurrency.values.length - 1)];

    notifyListeners();
    await _fetchRates();
  }

  // ── Setters ───────────────────────────────────────────────────────────────

  Future<void> setTimezone(AppTimezone tz) async {
    _timezone = tz;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('app_timezone', tz.index);
  }

  Future<void> setCurrency(AppCurrency cur) async {
    _currency = cur;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('app_currency', cur.index);
    // Refresh rates jika diperlukan
    if (_rates.fetchedAt
        .isBefore(DateTime.now().subtract(const Duration(hours: 1)))) {
      await _fetchRates();
    }
  }

  // ── Fetch Exchange Rates ──────────────────────────────────────────────────
  //
  //  Menggunakan Open Exchange Rates (free, no key needed for latest.json
  //  dengan base USD) lalu konversi ke IDR base.
  //
  //  Alternatif gratis tanpa API key:
  //  https://open.er-api.com/v6/latest/IDR
  //
  //  Jika Anda punya key dari exchangerate-api.com, ganti URL di bawah.

  Future<void> _fetchRates() async {
    _isLoadingRates = true;
    _ratesError = null;
    notifyListeners();

    try {
      // open.er-api.com – gratis, tidak perlu API key, limit 1500 req/bln
      final uri = Uri.parse('https://open.er-api.com/v6/latest/IDR');
      final res = await http.get(uri).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        if (json['result'] == 'success') {
          final rates = (json['rates'] as Map<String, dynamic>);
          _rates = ExchangeRates(
            idrToUsd: (rates['USD'] as num).toDouble(),
            idrToEur: (rates['EUR'] as num).toDouble(),
            idrToGbp: (rates['GBP'] as num).toDouble(),
            fetchedAt: DateTime.now(),
          );
          debugPrint('💱 Rates fetched: USD=${_rates.idrToUsd} EUR=${_rates.idrToEur} GBP=${_rates.idrToGbp}');
        } else {
          throw Exception('API result not success');
        }
      } else {
        throw Exception('HTTP ${res.statusCode}');
      }
    } catch (e) {
      _ratesError = 'Kurs tidak dapat dimuat, pakai data cadangan.';
      debugPrint('⚠️ Rate fetch error: $e');
      // Tetap pakai fallback — tidak throw
    } finally {
      _isLoadingRates = false;
      notifyListeners();
    }
  }

  /// Paksa refresh kurs (dipanggil dari Settings page)
  Future<void> refreshRates() => _fetchRates();

  // ── Helpers — format harga ────────────────────────────────────────────────

  /// Konversi teks harga "Rp 15.000" → mata uang aktif
  /// Mengembalikan null jika tidak bisa di-parse
  String? convertTicketPriceText(String? rawPrice) {
    if (rawPrice == null) return null;
    if (_currency == AppCurrency.idr) return rawPrice;

    // Parse setiap baris (harga bisa multi-line)
    final lines = rawPrice.split('\n');
    final converted = lines.map((line) {
      // Ekstrak semua angka dari baris (e.g. "Rp 15.000" → 15000)
      final cleaned = line.replaceAll('.', '').replaceAll(',', '');
      final match = RegExp(r'\d+').firstMatch(cleaned);
      if (match == null) return line; // kembalikan apa adanya jika tidak ada angka

      final idrValue = double.tryParse(match.group(0)!);
      if (idrValue == null || idrValue == 0) return line;

      final converted = _rates.convertFromIdr(idrValue, _currency);
      final label = line.replaceAll(RegExp(r'Rp\s*[\d.,]+'), '').trim();

      String formatted;
      if (_currency == AppCurrency.idr) {
        formatted = 'Rp ${idrValue.toStringAsFixed(0)}';
      } else if (converted < 1) {
        formatted = '${_currency.symbol}${converted.toStringAsFixed(2)}';
      } else if (converted < 100) {
        formatted = '${_currency.symbol}${converted.toStringAsFixed(2)}';
      } else {
        formatted = '${_currency.symbol}${converted.toStringAsFixed(0)}';
      }

      return label.isEmpty ? formatted : '$formatted $label';
    }).toList();

    return converted.join('\n');
  }

  /// Format IDR value langsung ke currency aktif
  String formatAmount(double idrAmount) {
    if (_currency == AppCurrency.idr) {
      // Format Rupiah: 15.000
      final n = idrAmount.toInt();
      final s = n.toString();
      final buffer = StringBuffer();
      int count = 0;
      for (int i = s.length - 1; i >= 0; i--) {
        if (count > 0 && count % 3 == 0) buffer.write('.');
        buffer.write(s[i]);
        count++;
      }
      return 'Rp ${buffer.toString().split('').reversed.join()}';
    }

    final converted = _rates.convertFromIdr(idrAmount, _currency);
    if (converted < 100) {
      return '${_currency.symbol}${converted.toStringAsFixed(2)}';
    }
    return '${_currency.symbol}${converted.toStringAsFixed(0)}';
  }

  // ── Current time in selected timezone ────────────────────────────────────

  DateTime get nowInTimezone => _timezone.convertFromUtc(DateTime.now().toUtc());

  String get currentTimeFormatted => _timezone.formatTime(DateTime.now().toUtc());
}