import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:geocoding/geocoding.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:warisanbudaya/services/csv_service.dart';
import 'package:warisanbudaya/services/setting_service.dart';
import 'package:intl/intl.dart';

// ══════════════════════════════════════════════════════════════════════════════
//  MODEL
// ══════════════════════════════════════════════════════════════════════════════

class PlaceInfo {
  final String name;
  final String address;
  final double? rating;
  final int? userRatingsTotal;
  final String? phoneNumber;
  final String? website;
  final List<OpeningHoursDay> openingHours;
  final bool? isOpenNow;
  final String? photoName;
  final String? ticketPrice;
  final String? category;
  final String? description;
  final LatLng? position;
  final String? priceLevel;
  final List<String> types;

  const PlaceInfo({
    required this.name,
    required this.address,
    this.rating,
    this.userRatingsTotal,
    this.phoneNumber,
    this.website,
    this.openingHours = const [],
    this.isOpenNow,
    this.photoName,
    this.ticketPrice,
    this.category,
    this.description,
    this.position,
    this.priceLevel,
    this.types = const [],
  });
}

class OpeningHoursDay {
  final String day;
  final String hours;
  OpeningHoursDay(this.day, this.hours);
}

class _MarkerData {
  final String id;
  final LatLng position;
  final String name;
  _MarkerData(this.id, this.position, this.name);
}

// ══════════════════════════════════════════════════════════════════════════════
//  DATA LOKAL
// ══════════════════════════════════════════════════════════════════════════════

class LocalPlaceData {
  static const Map<String, Map<String, String>> _data = {
    'sonobudoyo': {
      'ticketPrice': 'Rp 10.000 (dewasa)\nRp 5.000 (anak-anak)',
      'category': 'Museum',
      'description':
          'Museum budaya Jawa terlengkap di Yogyakarta dengan koleksi wayang, keris, batik, dan artefak budaya Jawa lainnya.',
    },
    'kraton': {
      'ticketPrice': 'Rp 15.000 (wisatawan lokal)\nRp 25.000 (wisatawan asing)',
      'category': 'Keraton & Budaya',
      'description':
          'Istana resmi Kesultanan Ngayogyakarta Hadiningrat, pusat kebudayaan Jawa yang masih aktif hingga kini.',
    },
    'taman_sari': {
      'ticketPrice': 'Rp 15.000 (wisatawan lokal)\nRp 25.000 (wisatawan asing)',
      'category': 'Situs Bersejarah',
      'description':
          'Bekas taman kerajaan Kesultanan Yogyakarta, dikenal sebagai "Istana Air" dengan arsitektur indah.',
    },
    'vredeburg': {
      'ticketPrice': 'Rp 3.000 (umum)\nGratis (pelajar)',
      'category': 'Museum',
      'description':
          'Benteng peninggalan Belanda yang kini menjadi museum perjuangan kemerdekaan Indonesia.',
    },
    'affandi': {
      'ticketPrice': 'Rp 50.000 (umum)',
      'category': 'Museum Seni',
      'description':
          'Museum karya pelukis maestro Indonesia, Affandi. Menampilkan ratusan lukisan ekspresionisme ikoniknya.',
    },
  };

  static Map<String, String>? get(String id) => _data[id];

  static Map<String, String>? findByName(String name) {
    const nameMap = {
      'sonobudoyo': ['sonobudoyo'],
      'kraton': ['kraton', 'keraton'],
      'taman_sari': ['taman sari', 'tamansari'],
      'vredeburg': ['vredeburg'],
      'affandi': ['affandi'],
    };
    final nameLower = name.toLowerCase();
    for (final entry in nameMap.entries) {
      if (entry.value.any((kw) => nameLower.contains(kw))) {
        return _data[entry.key];
      }
    }
    return null;
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  MAP PAGE
// ══════════════════════════════════════════════════════════════════════════════

class MapPage extends StatefulWidget {
  final LatLng? destination;
  final String? placeName;

  const MapPage({super.key, this.destination, this.placeName});

  @override
  _MapPageState createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> with TickerProviderStateMixin {
  final _settings = SettingsService.instance;

  // ── Controllers & focus ──────────────────────────────────────────────────
  GoogleMapController? _mapController;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  // ── Tema ─────────────────────────────────────────────────────────────────
  final Color primaryColor = const Color(0xFF800000);
  final Color accentColor = const Color(0xFFC0A080);
  final LatLng _center = const LatLng(-7.8052, 110.3642);

  // ── Sensor streams ───────────────────────────────────────────────────────
  StreamSubscription<CompassEvent>? _compassSubscription;
  StreamSubscription<Position>? _positionStream;
  double _direction = 0;
  double _lastBearing = 0;
  bool _isAutoRotate = true;

  // ── Peta state ───────────────────────────────────────────────────────────
  LatLng? _currentPosition;
  Set<Polyline> _polylines = {};
  Set<Marker> _displayedMarkers = {};
  Marker? _customMarker;

  // ── Search state ─────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _geocodeResults = [];
  bool _isSearching = false;
  bool _showResults = false;
  String _searchError = '';

  // ── Info panel state ─────────────────────────────────────────────────────
  PlaceInfo? _selectedPlaceInfo;
  bool _isLoadingPlaceInfo = false;
  LatLng? _selectedPosition;

  // ── Marker data ──────────────────────────────────────────────────────────
  late List<_MarkerData> _markerDataList;

  // ── Settings listener (named so it can be removed) ───────────────────────
  late VoidCallback _settingsListener;

  // ══════════════════════════════════════════════════════════════════════════
  //  HELPERS — Ticket price & time conversion
  // ══════════════════════════════════════════════════════════════════════════

  Future<String?> _resolveTicketPrice(
      LatLng? position, String? localFallback) async {
    await WisataDataService.instance.load();

    String? rawPrice;

    if (position != null) {
      final entry = WisataDataService.instance.findNearest(position);
      if (entry != null) rawPrice = entry.formattedTicketPrice;
    }

    rawPrice ??= localFallback;

    return SettingsService.instance.convertTicketPriceText(rawPrice);
  }

  // ✅ FIX: parseTime lebih defensif — buang label teks, handle format beragam
  TimeOfDay? _parseTime(String input) {
    try {
      // Buang label seperti "WIB", "WITA", dan spasi ekstra
      final clean = input
          .replaceAll(RegExp(r'[A-Za-z]'), '')
          .replaceAll('.', ':')
          .trim();
      final parts = clean.split(':');
      if (parts.length < 2) return null;
      final hour = int.tryParse(parts[0].trim());
      final minute = int.tryParse(parts[1].trim());
      if (hour == null || minute == null) return null;
      return TimeOfDay(hour: hour, minute: minute);
    } catch (_) {
      return null;
    }
  }

  // ✅ FIX: _convertHours lebih defensif — handle en-dash, format "Tutup", dll
  String _convertHours(String hours) {
    try {
      // Handle format non-rentang seperti "Tutup" atau "24 Jam"
      if (!hours.contains('–') && !hours.contains('-')) return hours;

      // Normalize berbagai jenis dash ke '-'
      final normalized = hours.replaceAll('–', '-');
      final parts = normalized.split('-');
      if (parts.length != 2) return hours;

      final open = _parseTime(parts[0].trim());
      final close = _parseTime(parts[1].trim());

      if (open == null || close == null) return hours;

      final now = DateTime.now();

      final openWib =
          DateTime(now.year, now.month, now.day, open.hour, open.minute);
      final closeWib =
          DateTime(now.year, now.month, now.day, close.hour, close.minute);

      final tz = _settings.timezone;

      final openConverted = tz.convertFromUtc(openWib.toUtc());
      final closeConverted = tz.convertFromUtc(closeWib.toUtc());

      return '${DateFormat('HH.mm').format(openConverted)}–${DateFormat('HH.mm').format(closeConverted)}';
    } catch (_) {
      return hours;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  INIT
  // ══════════════════════════════════════════════════════════════════════════

  @override
  void initState() {
    super.initState();
    _initializeMarkers();
    _initSensors();
    WisataDataService.instance.load();

    // ✅ FIX: Simpan listener sebagai named method agar bisa di-remove di dispose
    _settingsListener = () {
      if (mounted) setState(() {});
    };
    SettingsService.instance.addListener(_settingsListener);

    // Init settings (async) — tidak blocking, widget sudah punya default value
    SettingsService.instance.init();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.destination != null) {
        Future.delayed(const Duration(seconds: 2), () {
          _getRouteTo(widget.destination!, label: widget.placeName);
        });
      }
    });
  }

  void _initializeMarkers() {
    _markerDataList = [
      _MarkerData(
          'sonobudoyo', const LatLng(-7.8025, 110.3638), 'Museum Sonobudoyo'),
      _MarkerData(
          'kraton', const LatLng(-7.8052, 110.3642), 'Kraton Yogyakarta'),
      _MarkerData(
          'taman_sari', const LatLng(-7.8098, 110.3592), 'Taman Sari'),
      _MarkerData('vredeburg', const LatLng(-7.8001, 110.3663),
          'Museum Benteng Vredeburg'),
      _MarkerData(
          'affandi', const LatLng(-7.7827, 110.3962), 'Museum Affandi'),
    ];
    _displayedMarkers = _markerDataList.map(_buildMarker).toSet();
  }

  Marker _buildMarker(_MarkerData data) {
    return Marker(
      markerId: MarkerId(data.id),
      position: data.position,
      infoWindow: InfoWindow.noText,
      onTap: () => _onPredefinedMarkerTap(data),
    );
  }

  void _initSensors() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    try {
      final initialPos = await Geolocator.getCurrentPosition();
      if (mounted) {
        setState(
            () => _currentPosition = LatLng(initialPos.latitude, initialPos.longitude));
      }
    } catch (_) {}

    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((pos) {
      if (!mounted) return;
      setState(
          () => _currentPosition = LatLng(pos.latitude, pos.longitude));
      _updateMapRotation();
    });

    if (FlutterCompass.events != null) {
      _compassSubscription = FlutterCompass.events!.listen((event) {
        if (!mounted || event.heading == null) return;
        setState(() => _direction = event.heading!);
        _updateMapRotation();
      });
    }
  }

  void _updateMapRotation() {
    if (_mapController == null ||
        _currentPosition == null ||
        !_isAutoRotate) return;
    if ((_direction - _lastBearing).abs() < 5) return;
    _lastBearing = _direction;
    _mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _currentPosition!,
          zoom: 17,
          bearing: _direction,
          tilt: 45,
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  TAP HANDLER
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _onPredefinedMarkerTap(_MarkerData data) async {
    _searchFocus.unfocus();
    setState(() {
      _showResults = false;
      _selectedPlaceInfo = null;
      _selectedPosition = data.position;
      _isLoadingPlaceInfo = true;
    });

    final localData = LocalPlaceData.get(data.id);
    final info = await _fetchPlaceInfoByName(
      name: data.name,
      position: data.position,
      localData: localData,
    );

    if (mounted) {
      setState(() {
        _selectedPlaceInfo = info;
        _isLoadingPlaceInfo = false;
      });
    }

    _getRouteTo(data.position, label: data.name);
  }

  void _onMapTap(LatLng tapped) {
    _searchFocus.unfocus();
    setState(() {
      _showResults = false;
      _selectedPlaceInfo = null;
      _selectedPosition = tapped;
      _isLoadingPlaceInfo = true;
    });

    final tempMarker = Marker(
      markerId: const MarkerId('custom_destination'),
      position: tapped,
      icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      infoWindow: InfoWindow.noText,
    );
    setState(() {
      _customMarker = tempMarker;
      _displayedMarkers = {
        ..._markerDataList.map(_buildMarker).toSet(),
        tempMarker
      };
    });

    _fetchPlaceInfoFromLatLng(tapped);
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FETCH — TAP BEBAS (nearbySearch Legacy)
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _fetchPlaceInfoFromLatLng(LatLng position) async {
    final apiKey = dotenv.get("MAPS_API_KEY");

    try {
      final nearbyUri = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/nearbysearch/json'
        '?location=${position.latitude},${position.longitude}'
        '&rankby=distance'
        '&type=establishment'
        '&language=id'
        '&key=$apiKey',
      );

      debugPrint('🔍 nearbySearch: $nearbyUri');
      final nearbyRes = await http.get(nearbyUri);
      final nearbyJson =
          json.decode(nearbyRes.body) as Map<String, dynamic>;
      debugPrint('📍 nearbySearch status: ${nearbyJson['status']}');

      String? placeId;
      String fallbackName = 'Tempat ini';

      if (nearbyJson['status'] == 'OK') {
        final results = nearbyJson['results'] as List;
        if (results.isNotEmpty) {
          placeId = results[0]['place_id'] as String?;
          fallbackName =
              results[0]['name'] as String? ?? fallbackName;
          debugPrint('✅ Found place: $fallbackName ($placeId)');
        }
      } else {
        debugPrint(
            '⚠️ nearbySearch error: ${nearbyJson['error_message']}');
      }

      if (placeId != null) {
        final info = await _fetchPlaceDetailLegacy(
          placeId: placeId,
          fallbackName: fallbackName,
          position: position,
        );
        if (mounted) {
          setState(() {
            _selectedPlaceInfo = info;
            _isLoadingPlaceInfo = false;
          });
          _updateCustomMarker(position, info.name);
        }
      } else {
        await _fallbackReverseGeocode(position);
      }
    } catch (e) {
      debugPrint('❌ fetchPlaceInfoFromLatLng error: $e');
      await _fallbackReverseGeocode(position);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FETCH — Place Details Legacy
  // ══════════════════════════════════════════════════════════════════════════

  Future<PlaceInfo> _fetchPlaceDetailLegacy({
    required String placeId,
    required String fallbackName,
    required LatLng position,
    Map<String, String>? localData,
  }) async {
    final apiKey = dotenv.get("MAPS_API_KEY");

    try {
      final detailUri = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=$placeId'
        '&fields=name,formatted_address,rating,user_ratings_total,'
        'opening_hours,formatted_phone_number,website,photos,types,price_level'
        '&language=id'
        '&key=$apiKey',
      );

      debugPrint('🔍 placeDetails: $detailUri');
      final detailRes = await http.get(detailUri);
      final detailJson =
          json.decode(detailRes.body) as Map<String, dynamic>;
      debugPrint('📋 placeDetails status: ${detailJson['status']}');

      if (detailJson['status'] != 'OK') {
        debugPrint(
            '⚠️ detail error: ${detailJson['error_message']}');
        return _buildFallbackInfo(fallbackName, position, localData);
      }

      final r = detailJson['result'] as Map<String, dynamic>;

      // ── Jam buka ────────────────────────────────────────────────────────
      final List<OpeningHoursDay> openHours = [];
      final oh = r['opening_hours'] as Map<String, dynamic>?;
      if (oh?['weekday_text'] != null) {
        for (final dayText in oh!['weekday_text'] as List) {
          final parts = (dayText as String).split(': ');
          openHours.add(OpeningHoursDay(
            parts[0],
            parts.length > 1 ? parts[1] : 'Tidak tersedia',
          ));
        }
      }

      // ── Foto ─────────────────────────────────────────────────────────────
      String? photoRef;
      final photos = r['photos'] as List?;
      if (photos != null && photos.isNotEmpty) {
        photoRef = photos[0]['photo_reference'] as String?;
      }

      // ── Kategori ─────────────────────────────────────────────────────────
      final rawTypes =
          (r['types'] as List?)?.cast<String>() ?? [];
      final resolvedName =
          r['name'] as String? ?? fallbackName;
      final matched =
          localData ?? LocalPlaceData.findByName(resolvedName);
      String? category = matched?['category'];
      if (category == null && rawTypes.isNotEmpty) {
        category = _mapGoogleTypeToLabel(rawTypes.first);
      }

      // ── Price level ───────────────────────────────────────────────────────
      final priceNum = r['price_level'] as int?;
      final priceLevel = priceNum != null
          ? [
              'Gratis',
              'Murah (Rp)',
              'Sedang (Rp Rp)',
              'Mahal (Rp Rp Rp)',
              'Sangat Mahal (Rp Rp Rp Rp)'
            ][priceNum.clamp(0, 4)]
          : null;

      debugPrint(
          '✅ Detail lengkap: $resolvedName | rating=${r['rating']} | jam=${openHours.length} hari');

      return PlaceInfo(
        name: resolvedName,
        address: r['formatted_address'] as String? ?? '',
        rating: (r['rating'] as num?)?.toDouble(),
        userRatingsTotal: r['user_ratings_total'] as int?,
        phoneNumber: r['formatted_phone_number'] as String?,
        website: r['website'] as String?,
        openingHours: openHours,
        isOpenNow: oh?['open_now'] as bool?,
        photoName: photoRef,
        ticketPrice:
            await _resolveTicketPrice(position, matched?['ticketPrice']),
        category: category,
        description: matched?['description'],
        position: position,
        priceLevel: priceLevel,
        types: rawTypes,
      );
    } catch (e) {
      debugPrint('❌ placeDetailLegacy error: $e');
      return _buildFallbackInfo(fallbackName, position, localData);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FETCH — FindPlace + Detail (marker terdaftar & search)
  // ══════════════════════════════════════════════════════════════════════════

  Future<PlaceInfo> _fetchPlaceInfoByName({
    required String name,
    required LatLng position,
    Map<String, String>? localData,
  }) async {
    final apiKey = dotenv.get("MAPS_API_KEY");

    try {
      final findUri = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/findplacefromtext/json'
        '?input=${Uri.encodeComponent(name)}'
        '&inputtype=textquery'
        '&locationbias=circle:500@${position.latitude},${position.longitude}'
        '&fields=place_id'
        '&key=$apiKey',
      );

      debugPrint('🔍 findPlace: $name');
      final findRes = await http.get(findUri);
      final findJson =
          json.decode(findRes.body) as Map<String, dynamic>;
      debugPrint('📌 findPlace status: ${findJson['status']}');

      final candidates = findJson['candidates'] as List?;
      if (findJson['status'] != 'OK' ||
          candidates == null ||
          candidates.isEmpty) {
        return _buildFallbackInfo(name, position, localData);
      }

      final placeId = candidates[0]['place_id'] as String;
      return await _fetchPlaceDetailLegacy(
        placeId: placeId,
        fallbackName: name,
        position: position,
        localData: localData,
      );
    } catch (e) {
      debugPrint('❌ fetchPlaceInfoByName error: $e');
      return _buildFallbackInfo(name, position, localData);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  FALLBACK — reverse geocode
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _fallbackReverseGeocode(LatLng position) async {
    try {
      final placemarks = await placemarkFromCoordinates(
          position.latitude, position.longitude);
      final p = placemarks.first;
      final nameParts = [p.name, p.subLocality, p.locality]
          .where((s) => s != null && s.isNotEmpty)
          .toList();
      final name =
          nameParts.isNotEmpty ? nameParts.join(', ') : 'Lokasi ini';
      final address = [p.subAdministrativeArea, p.administrativeArea]
          .where((s) => s != null && s.isNotEmpty)
          .join(', ');
      if (mounted) {
        setState(() {
          _selectedPlaceInfo =
              PlaceInfo(name: name, address: address, position: position);
          _isLoadingPlaceInfo = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _selectedPlaceInfo = PlaceInfo(
            name: 'Lokasi yang dipilih',
            address:
                '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}',
            position: position,
          );
          _isLoadingPlaceInfo = false;
        });
      }
    }
  }

  PlaceInfo _buildFallbackInfo(
      String name, LatLng position, Map<String, String>? localData) {
    return PlaceInfo(
      name: name,
      address: 'Yogyakarta',
      ticketPrice: localData?['ticketPrice'],
      category: localData?['category'],
      description: localData?['description'],
      position: position,
    );
  }

  void _updateCustomMarker(LatLng position, String label) {
    final marker = Marker(
      markerId: const MarkerId('custom_destination'),
      position: position,
      icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      infoWindow: InfoWindow.noText,
      onTap: () => _getRouteTo(position, label: label),
    );
    setState(() {
      _customMarker = marker;
      _displayedMarkers = {
        ..._markerDataList.map(_buildMarker).toSet(),
        marker
      };
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  URL FOTO
  // ══════════════════════════════════════════════════════════════════════════

  String _photoUrl(String photoRef) {
    final apiKey = dotenv.get("MAPS_API_KEY");
    if (photoRef.contains('/')) {
      return 'https://places.googleapis.com/v1/$photoRef/media'
          '?maxWidthPx=600&key=$apiKey';
    }
    return 'https://maps.googleapis.com/maps/api/place/photo'
        '?maxwidth=600&photoreference=$photoRef&key=$apiKey';
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  String _mapGoogleTypeToLabel(String type) {
    const map = {
      'museum': 'Museum',
      'tourist_attraction': 'Wisata',
      'restaurant': 'Restoran',
      'cafe': 'Kafe',
      'lodging': 'Hotel',
      'shopping_mall': 'Mall',
      'place_of_worship': 'Tempat Ibadah',
      'park': 'Taman',
      'hospital': 'Rumah Sakit',
      'school': 'Sekolah',
      'store': 'Toko',
      'bank': 'Bank',
      'atm': 'ATM',
      'gas_station': 'SPBU',
      'pharmacy': 'Apotek',
      'supermarket': 'Supermarket',
      'university': 'Universitas',
      'art_gallery': 'Galeri Seni',
      'library': 'Perpustakaan',
      'stadium': 'Stadion',
      'amusement_park': 'Taman Hiburan',
      'zoo': 'Kebun Binatang',
      'aquarium': 'Akuarium',
      'hindu_temple': 'Candi',
      'mosque': 'Masjid',
      'church': 'Gereja',
    };
    return map[type] ?? 'Tempat';
  }

  String _formatCount(int count) {
    if (count >= 1000000)
      return '${(count / 1000000).toStringAsFixed(1)}jt';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}rb';
    return count.toString();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  SEARCH
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _searchPlace() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    _searchFocus.unfocus();
    setState(() {
      _isSearching = true;
      _showResults = false;
      _searchError = '';
      _geocodeResults = [];
      _selectedPlaceInfo = null;
    });

    try {
      final fullQuery =
          query.length < 20 ? '$query, Yogyakarta' : query;
      final locations = await locationFromAddress(fullQuery);

      if (locations.isEmpty) {
        setState(() {
          _searchError =
              'Lokasi "$query" tidak ditemukan. Coba kata kunci lain.';
          _isSearching = false;
        });
        return;
      }

      final parsed = <Map<String, dynamic>>[];
      for (final loc in locations.take(4)) {
        try {
          final placemarks = await placemarkFromCoordinates(
              loc.latitude, loc.longitude);
          final p = placemarks.first;
          final parts = [
            p.name,
            p.subLocality,
            p.locality,
            p.administrativeArea
          ].where((s) => s != null && s.isNotEmpty).toList();
          parsed.add({
            'name': parts.isNotEmpty ? parts.join(', ') : fullQuery,
            'lat': loc.latitude,
            'lng': loc.longitude,
          });
        } catch (_) {
          parsed.add({
            'name': fullQuery,
            'lat': loc.latitude,
            'lng': loc.longitude,
          });
        }
      }

      setState(() {
        _geocodeResults = parsed;
        _isSearching = false;
      });

      if (parsed.length == 1) {
        _selectResult(parsed[0]);
      } else {
        setState(() => _showResults = true);
      }
    } catch (e) {
      setState(() {
        _searchError =
            'Lokasi tidak ditemukan. Coba kata kunci lebih spesifik.';
        _isSearching = false;
      });
    }
  }

  Future<void> _selectResult(Map<String, dynamic> result) async {
    setState(() => _showResults = false);
    _searchController.text = result['name'];

    final dest =
        LatLng(result['lat'] as double, result['lng'] as double);

    setState(() {
      _isLoadingPlaceInfo = true;
      _selectedPlaceInfo = null;
      _selectedPosition = dest;
    });

    _updateCustomMarker(dest, result['name']);

    final info = await _fetchPlaceInfoByName(
      name: result['name'],
      position: dest,
    );

    if (mounted) {
      setState(() {
        _selectedPlaceInfo = info;
        _isLoadingPlaceInfo = false;
      });
    }

    _getRouteTo(dest, label: result['name']);
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  RUTE
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _getRouteTo(LatLng destination, {String? label}) async {
    if (_currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Mencari lokasi Anda... mohon tunggu.")),
      );
      return;
    }

    try {
      final apiKey = dotenv.get("MAPS_API_KEY");
      final result = await PolylinePoints().getRouteBetweenCoordinates(
        googleApiKey: apiKey,
        request: PolylineRequest(
          origin: PointLatLng(
              _currentPosition!.latitude, _currentPosition!.longitude),
          destination:
              PointLatLng(destination.latitude, destination.longitude),
          mode: TravelMode.driving,
        ),
      );

      if (result.status == 'OK' && result.points.isNotEmpty) {
        final coords = result.points
            .map((p) => LatLng(p.latitude, p.longitude))
            .toList();

        setState(() {
          _polylines = {
            Polyline(
              polylineId: const PolylineId("route"),
              points: coords,
              color: primaryColor,
              width: 6,
              jointType: JointType.round,
              startCap: Cap.roundCap,
              endCap: Cap.roundCap,
            ),
          };
        });

        final bounds =
            _buildBounds(_currentPosition!, destination);
        _mapController?.animateCamera(
            CameraUpdate.newLatLngBounds(bounds, 100));

        if (label != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("Rute ke $label ditampilkan"),
              backgroundColor: primaryColor,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text("Rute tidak tersedia: ${result.errorMessage}"),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint("Route error: $e");
    }
  }

  LatLngBounds _buildBounds(LatLng a, LatLng b) {
    return LatLngBounds(
      southwest: LatLng(
        a.latitude < b.latitude ? a.latitude : b.latitude,
        a.longitude < b.longitude ? a.longitude : b.longitude,
      ),
      northeast: LatLng(
        a.latitude > b.latitude ? a.latitude : b.latitude,
        a.longitude > b.longitude ? a.longitude : b.longitude,
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  RESET
  // ══════════════════════════════════════════════════════════════════════════

  void _clearAll() {
    setState(() {
      _polylines.clear();
      _customMarker = null;
      _displayedMarkers = _markerDataList.map(_buildMarker).toSet();
      _searchController.clear();
      _geocodeResults = [];
      _showResults = false;
      _searchError = '';
      _selectedPlaceInfo = null;
      _selectedPosition = null;
      _isLoadingPlaceInfo = false;
    });
    _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(_center, 14));
  }

  @override
  void dispose() {
    _compassSubscription?.cancel();
    _positionStream?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    // ✅ FIX: Pakai named listener agar bisa di-remove dengan benar
    SettingsService.instance.removeListener(_settingsListener);
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    final bool panelVisible =
        _isLoadingPlaceInfo || _selectedPlaceInfo != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.placeName != null
              ? 'Rute ke ${widget.placeName}'
              : 'Eksplor Budaya',
        ),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        actions: [
          if (_polylines.isNotEmpty ||
              _customMarker != null ||
              _selectedPlaceInfo != null)
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: 'Hapus rute & info',
              onPressed: _clearAll,
            ),
        ],
      ),
      body: Stack(
        children: [
          // ── PETA ──────────────────────────────────────────────────────────
          GoogleMap(
            onMapCreated: (c) => _mapController = c,
            initialCameraPosition:
                CameraPosition(target: _center, zoom: 14),
            markers: _displayedMarkers,
            polylines: _polylines,
            myLocationEnabled: true,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
            onTap: _onMapTap,
          ),

          // ── SEARCH BAR ────────────────────────────────────────────────────
          Positioned(
            top: 15,
            left: 15,
            right: 15,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Material(
                  elevation: 5,
                  borderRadius: BorderRadius.circular(30),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchPlace(),
                    decoration: InputDecoration(
                      hintText: "Cari tempat, alamat, atau area…",
                      hintStyle: const TextStyle(fontSize: 13),
                      prefixIcon:
                          Icon(Icons.search, color: primaryColor),
                      suffixIcon: _isSearching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              ),
                            )
                          : _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close,
                                      size: 18),
                                  onPressed: _clearAll,
                                )
                              : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 0, horizontal: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),

                // Error
                if (_searchError.isNotEmpty)
                  Material(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.red.shade50,
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.error_outline,
                            color: Colors.red, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_searchError,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12)),
                        ),
                      ]),
                    ),
                  ),

                // Daftar hasil search
                if (_showResults && _geocodeResults.isNotEmpty)
                  Material(
                    borderRadius: BorderRadius.circular(16),
                    elevation: 4,
                    child: ListView.separated(
                      padding:
                          const EdgeInsets.symmetric(vertical: 6),
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _geocodeResults.length,
                      separatorBuilder: (_, __) => const Divider(
                          height: 1, indent: 16, endIndent: 16),
                      itemBuilder: (context, i) {
                        final r = _geocodeResults[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(Icons.place_outlined,
                              color: primaryColor, size: 20),
                          title: Text(r['name'],
                              style: const TextStyle(fontSize: 12),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                          trailing: Icon(Icons.directions,
                              color: accentColor, size: 18),
                          onTap: () => _selectResult(r),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // ── HINT ──────────────────────────────────────────────────────────
          if (!panelVisible && _polylines.isEmpty && !_isSearching)
            Positioned(
              bottom: 100,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    "💡 Tap di mana saja untuk info tempat",
                    style:
                        TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),

          // ── INFO PANEL ─────────────────────────────────────────────────────
          if (panelVisible)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _isLoadingPlaceInfo
                  ? _buildLoadingPanel()
                  : _buildPlaceInfoPanel(_selectedPlaceInfo!),
            ),

          // ── FAB ────────────────────────────────────────────────────────────
          Positioned(
            bottom: panelVisible ? 310 : 30,
            right: 15,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: "compass",
                  backgroundColor: Colors.white,
                  foregroundColor: primaryColor,
                  onPressed: _updateMapRotation,
                  child: const Icon(Icons.explore),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: "rotate",
                  backgroundColor:
                      _isAutoRotate ? primaryColor : Colors.grey,
                  foregroundColor: Colors.white,
                  onPressed: () =>
                      setState(() => _isAutoRotate = !_isAutoRotate),
                  child: const Icon(Icons.screen_rotation),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  WIDGET — Loading Panel
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildLoadingPanel() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
              color: Colors.black26,
              blurRadius: 12,
              offset: Offset(0, -4))
        ],
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 20),
          Row(children: [
            CircularProgressIndicator(
                color: primaryColor, strokeWidth: 3),
            const SizedBox(width: 16),
            const Text('Memuat informasi tempat…',
                style: TextStyle(fontSize: 14, color: Colors.grey)),
          ]),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  WIDGET — Info Panel
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildPlaceInfoPanel(PlaceInfo info) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 420),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
              color: Colors.black26,
              blurRadius: 12,
              offset: Offset(0, -4))
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Handle bar + tutup ───────────────────────────────────────────
          Padding(
            padding:
                const EdgeInsets.only(top: 12, left: 12, right: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(width: 36),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2)),
                ),
                GestureDetector(
                  onTap: () => setState(() {
                    _selectedPlaceInfo = null;
                    _selectedPosition = null;
                  }),
                  child: const Icon(Icons.close,
                      size: 20, color: Colors.grey),
                ),
              ],
            ),
          ),

          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Foto ────────────────────────────────────────────────
                  if (info.photoName != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _photoUrl(info.photoName!),
                        height: 150,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        loadingBuilder: (ctx, child, progress) {
                          if (progress == null) return child;
                          return Container(
                            height: 150,
                            decoration: BoxDecoration(
                              color: Colors.grey[200],
                              borderRadius:
                                  BorderRadius.circular(12),
                            ),
                            child: Center(
                              child: CircularProgressIndicator(
                                  color: primaryColor,
                                  strokeWidth: 2),
                            ),
                          );
                        },
                        errorBuilder: (_, __, ___) =>
                            const SizedBox.shrink(),
                      ),
                    ),

                  if (info.photoName != null)
                    const SizedBox(height: 12),

                  // ── Nama & badge kategori ────────────────────────────────
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          info.name,
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87),
                        ),
                      ),
                      if (info.category != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: primaryColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            info.category!,
                            style: TextStyle(
                                fontSize: 10,
                                color: primaryColor,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(height: 6),

                  // ── Rating + status buka + price level ───────────────────
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (info.rating != null) ...[
                        Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded,
                                  color: Colors.amber, size: 18),
                              const SizedBox(width: 2),
                              Text(
                                info.rating!.toStringAsFixed(1),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13),
                              ),
                              if (info.userRatingsTotal != null)
                                Text(
                                  ' (${_formatCount(info.userRatingsTotal!)} ulasan)',
                                  style: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 12),
                                ),
                            ]),
                      ],
                      if (info.isOpenNow != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.public,
                                  size: 13,
                                  color: Colors.grey.shade400),
                              const SizedBox(width: 4),
                              Text(
                                'Waktu lokal: ${_settings.currentTimeFormatted}',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade500),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: info.isOpenNow!
                                ? Colors.green.shade50
                                : Colors.red.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            info.isOpenNow!
                                ? '● Buka Sekarang'
                                : '● Tutup',
                            style: TextStyle(
                              color: info.isOpenNow!
                                  ? Colors.green.shade700
                                  : Colors.red.shade700,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      if (info.priceLevel != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            info.priceLevel!,
                            style: TextStyle(
                                color: Colors.blue.shade700,
                                fontSize: 11,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // ── Alamat ───────────────────────────────────────────────
                  if (info.address.isNotEmpty)
                    _infoRow(Icons.location_on_outlined,
                        info.address, Colors.grey.shade700),

                  // ── Harga tiket ──────────────────────────────────────────
                  if (info.ticketPrice != null) ...[
                    const SizedBox(height: 6),
                    _infoRow(
                      Icons.confirmation_number_outlined,
                      info.ticketPrice!,
                      primaryColor,
                    ),
                  ],

                  // ── Jam buka ─────────────────────────────────────────────
                  if (info.openingHours.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _buildOpeningHoursSection(info.openingHours),
                  ],

                  // ── Telepon ──────────────────────────────────────────────
                  if (info.phoneNumber != null) ...[
                    const SizedBox(height: 6),
                    _infoRow(Icons.phone_outlined, info.phoneNumber!,
                        Colors.grey.shade700),
                  ],

                  // ── Website ──────────────────────────────────────────────
                  if (info.website != null) ...[
                    const SizedBox(height: 6),
                    _infoRow(
                      Icons.language_outlined,
                      info.website!,
                      Colors.blue.shade600,
                    ),
                  ],

                  // ── Deskripsi ────────────────────────────────────────────
                  if (info.description != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      info.description!,
                      style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                          height: 1.5),
                    ),
                  ],

                  const SizedBox(height: 14),

                  // ── Tombol rute ──────────────────────────────────────────
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        final pos =
                            info.position ?? _selectedPosition;
                        if (pos != null) {
                          _getRouteTo(pos, label: info.name);
                        }
                      },
                      icon:
                          const Icon(Icons.directions, size: 18),
                      label: const Text('Petunjuk Arah'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(
                            vertical: 12),
                      ),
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

  // ══════════════════════════════════════════════════════════════════════════
  //  WIDGET — Info row
  // ══════════════════════════════════════════════════════════════════════════

  Widget _infoRow(IconData icon, String text, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style:
                  TextStyle(fontSize: 12, color: color, height: 1.4)),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  WIDGET — Jam Buka
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildOpeningHoursSection(List<OpeningHoursDay> hours) {
    final tz = _settings.timezone;

    final nowInTz = tz.convertFromUtc(DateTime.now().toUtc());
    final dayIndex = nowInTz.weekday;

    final dayNames = [
      'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'
    ];
    final todayName = dayNames[dayIndex - 1];

    // ✅ FIX UTAMA: Ganti firstWhere (tanpa orElse) → loop manual
    // firstWhere tanpa orElse akan throw StateError jika tidak ketemu
    OpeningHoursDay? todayHours;
    for (final h in hours) {
      if (h.day.toLowerCase().contains(todayName.toLowerCase())) {
        todayHours = h;
        break;
      }
    }
    // Fallback ke hari pertama jika hari ini tidak ditemukan
    todayHours ??= hours.isNotEmpty ? hours.first : null;

    final converted =
        todayHours != null ? _convertHours(todayHours.hours) : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.access_time, size: 16, color: Colors.grey),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (todayHours != null) ...[
                Text(
                  '${todayHours.hours} (WIB)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Waktu Anda: $converted (${tz.shortLabel})',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.grey,
                  ),
                ),
              ],

              const SizedBox(height: 4),

              // Hari lain (selain hari ini)
              ...hours
                  .where((h) => h != todayHours)
                  .map((h) => Text(
                        '${h.day}: ${h.hours}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      )),
            ],
          ),
        ),
      ],
    );
  }
}