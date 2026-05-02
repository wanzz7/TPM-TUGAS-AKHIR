import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:geocoding/geocoding.dart';
import 'dart:async';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class MapPage extends StatefulWidget {
  final LatLng? destination;
  final String? placeName;

  const MapPage({super.key, this.destination, this.placeName});

  @override
  _MapPageState createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  GoogleMapController? _mapController;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  final Color primaryColor = const Color(0xFF800000);
  final Color accentColor = const Color(0xFFC0A080);
  final LatLng _center = const LatLng(-7.8052, 110.3642);

  StreamSubscription<CompassEvent>? _compassSubscription;
  StreamSubscription<Position>? _positionStream;

  double _direction = 0;
  double _lastBearing = 0;
  bool _isAutoRotate = true;

  LatLng? _currentPosition;
  Set<Polyline> _polylines = {};
  Set<Marker> _displayedMarkers = {};
  Marker? _customMarker;

  // State search
  List<Map<String, dynamic>> _geocodeResults = [];
  bool _isSearching = false;
  bool _showResults = false;
  String _searchError = '';

  late List<Marker> _allMarkers;

  @override
  void initState() {
    super.initState();
    _initializeMarkers();
    _initSensors();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.destination != null) {
        Future.delayed(const Duration(seconds: 2), () {
          _getRouteTo(widget.destination!, label: widget.placeName);
        });
      }
    });
  }

  void _initializeMarkers() {
    _allMarkers = [
      _buildMarker('sonobudoyo', const LatLng(-7.8025, 110.3638), 'Museum Sonobudoyo'),
      _buildMarker('kraton', const LatLng(-7.8052, 110.3642), 'Kraton Yogyakarta'),
      _buildMarker('taman_sari', const LatLng(-7.8098, 110.3592), 'Taman Sari'),
      _buildMarker('vredeburg', const LatLng(-7.8001, 110.3663), 'Museum Benteng Vredeburg'),
      _buildMarker('affandi', const LatLng(-7.7827, 110.3962), 'Museum Affandi'),
    ];
    _displayedMarkers = _allMarkers.toSet();
  }

  Marker _buildMarker(String id, LatLng pos, String title) {
    return Marker(
      markerId: MarkerId(id),
      position: pos,
      infoWindow: InfoWindow(title: title, snippet: 'Ketuk untuk rute'),
      onTap: () => _getRouteTo(pos, label: title),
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
        setState(() {
          _currentPosition = LatLng(initialPos.latitude, initialPos.longitude);
        });
      }
    } catch (_) {}

    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((pos) {
      if (!mounted) return;
      setState(() => _currentPosition = LatLng(pos.latitude, pos.longitude));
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
    if (_mapController == null || _currentPosition == null || !_isAutoRotate) return;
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

  // ── TAP PETA → Marker + Rute ──────────────────────────────
  void _onMapTap(LatLng tapped) {
    _searchFocus.unfocus();
    setState(() => _showResults = false);
    _placeCustomMarkerAndRoute(tapped, label: 'Lokasi yang dipilih');
  }

  // ── SEARCH dengan package geocoding (tanpa API tambahan) ──
  Future<void> _searchPlace() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    _searchFocus.unfocus();
    setState(() {
      _isSearching = true;
      _showResults = false;
      _searchError = '';
      _geocodeResults = [];
    });

    try {
      // Package geocoding pakai device geocoder bawaan (Android/iOS)
      // Tambah "Yogyakarta" agar hasil lebih relevan
      final fullQuery = query.length < 20 ? '$query, Yogyakarta' : query;
      final locations = await locationFromAddress(fullQuery);

      if (locations.isEmpty) {
        setState(() {
          _searchError = 'Lokasi "$query" tidak ditemukan. Coba kata kunci lain.';
          _isSearching = false;
        });
        return;
      }

      // Ambil max 4 hasil, lalu reverse geocode untuk dapat nama lengkap
      final parsed = <Map<String, dynamic>>[];
      for (final loc in locations.take(4)) {
        try {
          final placemarks = await placemarkFromCoordinates(
            loc.latitude,
            loc.longitude,
          );
          final p = placemarks.first;
          // Susun nama alamat dari komponen yang tersedia
          final parts = [
            p.name,
            p.subLocality,
            p.locality,
            p.administrativeArea,
          ].where((s) => s != null && s.isNotEmpty).toList();
          final displayName = parts.isNotEmpty ? parts.join(', ') : fullQuery;
          parsed.add({
            'name': displayName,
            'lat': loc.latitude,
            'lng': loc.longitude,
          });
        } catch (_) {
          // Jika reverse geocode gagal, pakai query asli sebagai nama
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
      debugPrint('Geocoding error: $e');
      setState(() {
        _searchError = 'Lokasi tidak ditemukan. Coba kata kunci yang lebih spesifik.';
        _isSearching = false;
      });
    }
  }

  void _selectResult(Map<String, dynamic> result) {
    setState(() => _showResults = false);
    _searchController.text = result['name'];
    final dest = LatLng(result['lat'] as double, result['lng'] as double);
    _placeCustomMarkerAndRoute(dest, label: result['name']);
  }

  // ── Taruh marker custom & buat rute ──────────────────────
  void _placeCustomMarkerAndRoute(LatLng dest, {String? label}) {
    final marker = Marker(
      markerId: const MarkerId('custom_destination'),
      position: dest,
      infoWindow: InfoWindow(
        title: label ?? 'Tujuan',
        snippet: 'Ketuk untuk rute ulang',
      ),
      icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      onTap: () => _getRouteTo(dest, label: label),
    );

    setState(() {
      _customMarker = marker;
      _displayedMarkers = {..._allMarkers.toSet(), marker};
    });

    _getRouteTo(dest, label: label);
  }

  // ── RUTE ─────────────────────────────────────────────────
  Future<void> _getRouteTo(LatLng destination, {String? label}) async {
    if (_currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Mencari lokasi Anda... mohon tunggu.")),
      );
      return;
    }

    try {
      final apiKey = dotenv.get("MAPS_API_KEY");
      final result = await PolylinePoints().getRouteBetweenCoordinates(
        googleApiKey: apiKey,
        request: PolylineRequest(
          origin: PointLatLng(
            _currentPosition!.latitude,
            _currentPosition!.longitude,
          ),
          destination: PointLatLng(destination.latitude, destination.longitude),
          mode: TravelMode.driving,
        ),
      );

      if (result.status == 'OK' && result.points.isNotEmpty) {
        final coords =
            result.points.map((p) => LatLng(p.latitude, p.longitude)).toList();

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

        final bounds = _buildBounds(_currentPosition!, destination);
        _mapController?.animateCamera(
          CameraUpdate.newLatLngBounds(bounds, 100),
        );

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
              content: Text("Rute tidak tersedia: ${result.errorMessage}"),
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

  void _clearAll() {
    setState(() {
      _polylines.clear();
      _customMarker = null;
      _displayedMarkers = _allMarkers.toSet();
      _searchController.clear();
      _geocodeResults = [];
      _showResults = false;
      _searchError = '';
    });
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(_center, 14));
  }

  @override
  void dispose() {
    _compassSubscription?.cancel();
    _positionStream?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          if (_polylines.isNotEmpty || _customMarker != null)
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: 'Hapus rute & marker',
              onPressed: _clearAll,
            ),
        ],
      ),
      body: Stack(
        children: [
          // ── PETA ─────────────────────────────────────────
          GoogleMap(
            onMapCreated: (c) => _mapController = c,
            initialCameraPosition: CameraPosition(target: _center, zoom: 14),
            markers: _displayedMarkers,
            polylines: _polylines,
            myLocationEnabled: true,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
            onTap: _onMapTap,
          ),

          // ── SEARCH BAR + HASIL ────────────────────────────
          Positioned(
            top: 15,
            left: 15,
            right: 15,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Search field
                Material(
                  elevation: 5,
                  borderRadius: BorderRadius.circular(30),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchPlace(),
                    decoration: InputDecoration(
                      hintText: "Ketik nama tempat lalu tekan ↵",
                      hintStyle: const TextStyle(fontSize: 13),
                      prefixIcon: Icon(Icons.search, color: primaryColor),
                      suffixIcon: _isSearching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: _clearAll,
                                )
                              : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 0,
                        horizontal: 20,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 6),

                // Pesan error
                if (_searchError.isNotEmpty)
                  Material(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.red.shade50,
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline,
                              color: Colors.red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _searchError,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Daftar hasil
                if (_showResults && _geocodeResults.isNotEmpty)
                  Material(
                    borderRadius: BorderRadius.circular(16),
                    elevation: 4,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 6),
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
                          title: Text(
                            r['name'],
                            style: const TextStyle(fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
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

          // ── HINT ─────────────────────────────────────────
          if (_polylines.isEmpty && _customMarker == null && !_isSearching)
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
                    "💡 Cari tempat atau tap langsung di peta",
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),

          // ── FAB ───────────────────────────────────────────
          Positioned(
            bottom: 30,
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
                  backgroundColor: _isAutoRotate ? primaryColor : Colors.grey,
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
}