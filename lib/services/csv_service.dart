import 'dart:math';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter/foundation.dart';

// ══════════════════════════════════════════════════════════════════════════════
//  MODEL — Satu entri dari CSV
// ══════════════════════════════════════════════════════════════════════════════

class WisataEntry {
  final int no;
  final String nama;
  final String type;
  final double voteAverage;
  final int voteCount;
  final int htmWeekday;
  final int htmWeekend;
  final double latitude;
  final double longitude;
  final String image;
  final String description;

  const WisataEntry({
    required this.no,
    required this.nama,
    required this.type,
    required this.voteAverage,
    required this.voteCount,
    required this.htmWeekday,
    required this.htmWeekend,
    required this.latitude,
    required this.longitude,
    required this.image,
    required this.description,
  });

  LatLng get latLng => LatLng(latitude, longitude);

  /// Format harga tiket untuk ditampilkan di UI.
  /// Jika weekday == weekend → tampil satu harga.
  /// Jika 0 → "Gratis".
  String get formattedTicketPrice {
    if (htmWeekday == 0 && htmWeekend == 0) return 'Gratis';

    final weekdayStr = _formatRupiah(htmWeekday);
    final weekendStr = _formatRupiah(htmWeekend);

    if (htmWeekday == htmWeekend) return weekdayStr;

    return 'Weekday: $weekdayStr\nWeekend: $weekendStr';
  }

  static String _formatRupiah(int amount) {
    if (amount == 0) return 'Gratis';
    // Format: Rp 10.000
    final s = amount.toString();
    final buffer = StringBuffer('Rp ');
    final mod = s.length % 3;
    for (int i = 0; i < s.length; i++) {
      if (i != 0 && (i - mod) % 3 == 0) buffer.write('.');
      buffer.write(s[i]);
    }
    return buffer.toString();
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  SERVICE — Singleton, load sekali lalu cache
// ══════════════════════════════════════════════════════════════════════════════

class WisataDataService {
  WisataDataService._();
  static final WisataDataService instance = WisataDataService._();

  List<WisataEntry> _entries = [];
  bool _loaded = false;

  // ── Load CSV dari assets ──────────────────────────────────────────────────
  //
  // Pastikan sudah daftarkan di pubspec.yaml:
  //   flutter:
  //     assets:
  //       - assets/dataset-wisata-jogja-sekitar.csv
  //
  Future<void> load({String assetPath = 'assets/dataset-wisata-jogja-sekitar.csv'}) async {
    if (_loaded) return;

    try {
      final raw = await rootBundle.loadString(assetPath);
      _entries = _parseCsv(raw);
      _loaded = true;
      debugPrint('✅ WisataDataService: loaded ${_entries.length} entries');
      if (_entries.isNotEmpty) debugPrint('🗺️ Contoh entry[0]: ${_entries[0].nama} | lat=${_entries[0].latitude}');
    } catch (e) {
      debugPrint('❌ WisataDataService.load error: $e');
    }
  }

  // ── Parser CSV sederhana (tanpa library eksternal) ────────────────────────
  List<WisataEntry> _parseCsv(String raw) {
    final lines = raw.split('\n');
    final entries = <WisataEntry>[];

    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      // Split maksimal 11 kolom — kolom terakhir (description) bisa mengandung koma
      final cols = _splitCsvLine(line, maxCols: 11);
      if (cols.length < 9) continue;

      try {
        entries.add(WisataEntry(
          no: int.parse(cols[0].trim()),
          nama: cols[1].trim(),
          type: cols[2].trim(),
          voteAverage: double.parse(cols[3].trim()),
          voteCount: int.parse(cols[4].trim()),
          htmWeekday: int.parse(cols[5].trim()),
          htmWeekend: int.parse(cols[6].trim()),
          latitude: double.parse(cols[7].trim()),
          longitude: double.parse(cols[8].trim()),
          image: cols.length > 9 ? cols[9].trim() : '',
          description: cols.length > 10 ? cols[10].trim() : '',
        ));
      } catch (e) {
        debugPrint('⚠️  Skip baris $i: $e → $line');
      }
    }

    return entries;
  }

  /// Split CSV line dengan batasan jumlah kolom.
  /// Kolom terakhir menyerap sisa teks (termasuk koma di dalam description).
  List<String> _splitCsvLine(String line, {required int maxCols}) {
    final result = <String>[];
    int start = 0;

    for (int col = 0; col < maxCols - 1; col++) {
      final idx = line.indexOf(',', start);
      if (idx == -1) break;
      result.add(line.substring(start, idx));
      start = idx + 1;
    }

    // Kolom terakhir = sisa string
    if (start <= line.length) {
      result.add(line.substring(start));
    }

    return result;
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  LOOKUP — Temukan entri terdekat dari koordinat
  // ══════════════════════════════════════════════════════════════════════════

  /// Mengembalikan [WisataEntry] terdekat dari [position].
  /// [maxDistanceKm] = jarak maksimum yang masih dianggap "cocok" (default 0.3 km = 300 m).
  /// Mengembalikan null jika tidak ada yang cukup dekat.
  WisataEntry? findNearest(LatLng position, {double maxDistanceKm = 0.3}) {
    if (_entries.isEmpty) return null;

    WisataEntry? nearest;
    double minDist = double.infinity;

    for (final entry in _entries) {
      final dist = _haversineKm(
        position.latitude, position.longitude,
        entry.latitude, entry.longitude,
      );
      if (dist < minDist) {
        minDist = dist;
        nearest = entry;
      }
    }

    if (nearest != null && minDist <= maxDistanceKm) {
      debugPrint(
        '📍 HTM match: "${nearest.nama}" | dist=${minDist.toStringAsFixed(3)} km '
        '| weekday=${nearest.htmWeekday} | weekend=${nearest.htmWeekend}',
      );
      return nearest;
    }

    debugPrint('🔍 Nearest: "${nearest?.nama}" dist=${minDist.toStringAsFixed(4)} km | max=$maxDistanceKm km');
return null;
  }

  /// Cari berdasarkan nama (fuzzy, case-insensitive)
  WisataEntry? findByName(String name) {
    final lower = name.toLowerCase();
    WisataEntry? best;
    int bestScore = 0;

    for (final entry in _entries) {
      final entryLower = entry.nama.toLowerCase();
      int score = 0;

      if (entryLower == lower) {
        score = 100; // exact match
      } else if (entryLower.contains(lower) || lower.contains(entryLower)) {
        score = 50;
      } else {
        // Hitung kata-kata yang cocok
        final nameWords = lower.split(' ');
        final entryWords = entryLower.split(' ');
        final common = nameWords.where((w) => entryWords.contains(w)).length;
        score = common * 10;
      }

      if (score > bestScore) {
        bestScore = score;
        best = entry;
      }
    }

    return bestScore >= 10 ? best : null;
  }

  // ── Haversine distance (km) ───────────────────────────────────────────────
  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0; // radius bumi km
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_deg2rad(lat1)) * cos(_deg2rad(lat2)) *
            sin(dLon / 2) * sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  double _deg2rad(double deg) => deg * pi / 180;

  // ── Getter utilitas ───────────────────────────────────────────────────────
  bool get isLoaded => _loaded;
  int get count => _entries.length;
  List<WisataEntry> get all => List.unmodifiable(_entries);
}