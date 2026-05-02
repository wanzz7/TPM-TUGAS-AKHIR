import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'chat_page.dart';
import 'culturedetail_page.dart';
import 'angklung_page.dart';
import 'profile_page.dart';
import 'package:warisanbudaya/database.dart';
import 'package:warisanbudaya/services/notification_services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'map_page.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final NotificationService _notificationService = NotificationService();

  final Color primaryColor = const Color(0xFF800000);
  final Color accentColor = const Color(0xFFC0A080);
  final Color bgColor = const Color(0xFFFDF5E6);
  final Color cardWhite = Colors.white;

  String _fullName = "Pengguna";
  String _greeting = "Selamat Datang";
  String _selectedCategory = "Semua";
  String? _profileImagePath;

  // Data dari SQLite
  List<String> _categories = [];
  List<Map<String, dynamic>> _collections = [];
  // Simpan semua koleksi (tanpa filter kategori) untuk keperluan search
  List<Map<String, dynamic>> _allCollections = [];

  bool _isLoadingCategories = true;
  bool _isLoadingCollections = true;

  // ── Search ────────────────────────────────────────────────
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  // Hasil filter search dari _allCollections
  List<Map<String, dynamic>> _searchResults = [];

  // ── Pilihan Hari Ini ──────────────────────────────────────
  Map<String, dynamic>? _featuredItem;

  // ── Rekomendasi Tempat Terdekat ───────────────────────────
  final List<Map<String, dynamic>> _allPlaces = [
    {
      'name': 'Museum Sonobudoyo',
      'sub': 'Museum Budaya Jawa',
      'icon': Icons.museum,
      'lat': -7.8025,
      'lng': 110.3638,
    },
    {
      'name': 'Keraton Yogyakarta',
      'sub': 'Istana Sejarah',
      'icon': Icons.fort,
      'lat': -7.8052,
      'lng': 110.3642,
    },
    {
      'name': 'Candi Prambanan',
      'sub': 'Candi Hindu',
      'icon': Icons.temple_hindu,
      'lat': -7.7520,
      'lng': 110.4914,
    },
    {
      'name': 'Candi Borobudur',
      'sub': 'Candi Buddha',
      'icon': Icons.account_balance,
      'lat': -7.6079,
      'lng': 110.2038,
    },
    {
      'name': 'Taman Sari',
      'sub': 'Situs Bersejarah',
      'icon': Icons.park,
      'lat': -7.8100,
      'lng': 110.3593,
    },
    {
      'name': 'Museum Affandi',
      'sub': 'Museum Seni',
      'icon': Icons.palette,
      'lat': -7.7836,
      'lng': 110.3968,
    },
  ];

  List<Map<String, dynamic>> _nearbyPlaces = [];
  bool _isLoadingLocation = true;
  String _locationError = '';
  Position? _userPosition;

  @override
  void initState() {
    super.initState();
    _initNotification();
    _refreshData();
    _updateGreeting();
    _fetchCategories();
    _fetchCollections();
    _loadNearbyPlaces();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _initNotification() async {
    await _notificationService.initNotification();
  }

  // ── Logika Search ─────────────────────────────────────────
  void _onSearchChanged(String query) {
    final q = query.trim().toLowerCase();
    setState(() {
      _searchQuery = q;
      if (q.isEmpty) {
        _searchResults = [];
      } else {
        _searchResults = _allCollections.where((item) {
          final name = (item['name'] ?? '').toString().toLowerCase();
          final category = (item['category'] ?? '').toString().toLowerCase();
          final location = (item['location'] ?? '').toString().toLowerCase();
          final description = (item['description'] ?? '').toString().toLowerCase();
          return name.contains(q) ||
              category.contains(q) ||
              location.contains(q) ||
              description.contains(q);
        }).toList();
      }
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _searchFocus.unfocus();
    setState(() {
      _searchQuery = '';
      _searchResults = [];
    });
  }

  // ── Pilihan Hari Ini ──────────────────────────────────────
  void _pickFeaturedItem(List<Map<String, dynamic>> collections) {
    if (collections.isEmpty) return;
    final dayOfYear = DateTime.now()
        .difference(DateTime(DateTime.now().year, 1, 1))
        .inDays;
    setState(() => _featuredItem = collections[dayOfYear % collections.length]);
  }

  // ── Lokasi Terdekat ───────────────────────────────────────
  Future<void> _loadNearbyPlaces() async {
    setState(() {
      _isLoadingLocation = true;
      _locationError = '';
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _isLoadingLocation = false;
          _locationError = 'Aktifkan layanan lokasi perangkat';
          _nearbyPlaces = _allPlaces;
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _isLoadingLocation = false;
            _locationError = 'Izin lokasi ditolak';
            _nearbyPlaces = _allPlaces;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _isLoadingLocation = false;
          _locationError = 'Izin lokasi diblokir';
          _nearbyPlaces = _allPlaces;
        });
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
      );

      final placesWithDistance = _allPlaces.map((place) {
        final distanceInMeters = Geolocator.distanceBetween(
          position.latitude,
          position.longitude,
          place['lat'] as double,
          place['lng'] as double,
        );
        return {
          ...place,
          'distance': distanceInMeters,
          'distanceLabel': _formatDistance(distanceInMeters),
        };
      }).toList();

      placesWithDistance.sort(
        (a, b) => (a['distance'] as double).compareTo(b['distance'] as double),
      );

      setState(() {
        _userPosition = position;
        _nearbyPlaces = placesWithDistance;
        _isLoadingLocation = false;
      });
    } catch (e) {
      setState(() {
        _isLoadingLocation = false;
        _locationError = 'Gagal mendapatkan lokasi';
        _nearbyPlaces = _allPlaces;
      });
    }
  }

  String _formatDistance(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '${meters.round()} m';
  }

  Future<void> _openMap(double lat, double lng, String label) async {
    final Uri googleMapsUrl = Uri.parse(
      "https://www.google.com/maps/search/?api=1&query=$lat,$lng($label)",
    );
    if (await canLaunchUrl(googleMapsUrl)) {
      await launchUrl(googleMapsUrl, mode: LaunchMode.externalApplication);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Tidak bisa membuka Google Maps")),
      );
    }
  }

  Future<void> _refreshData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _fullName = prefs.getString('fullName') ?? "Pengguna";
      _profileImagePath = prefs.getString('profile_image');
    });
  }

  void _updateGreeting() {
    final hour = DateTime.now().hour;
    setState(() {
      if (hour >= 5 && hour < 11) {
        _greeting = "Selamat pagi";
      } else if (hour >= 11 && hour < 15) {
        _greeting = "Selamat siang";
      } else if (hour >= 15 && hour < 18) {
        _greeting = "Selamat sore";
      } else {
        _greeting = "Selamat malam";
      }
    });
  }

  Future<void> _fetchCategories() async {
    setState(() => _isLoadingCategories = true);
    final cats = await DbHelper().getCategories();
    setState(() {
      _categories = cats;
      _isLoadingCategories = false;
    });
  }

  Future<void> _fetchCollections({String category = 'Semua'}) async {
    setState(() => _isLoadingCollections = true);
    final data = await DbHelper().getCollections(category: category);
    setState(() {
      _collections = data;
      _isLoadingCollections = false;
    });
    // Selalu ambil semua koleksi untuk search (tanpa filter kategori)
    if (category == 'Semua') {
      _allCollections = data;
      _pickFeaturedItem(data);
    }
  }

  void _onCategorySelected(String category) {
    _clearSearch(); // reset search saat ganti kategori
    setState(() => _selectedCategory = category);
    _fetchCollections(category: category);
  }

  Future<void> _showNotification() async {
    final facts = [
      "Candi Borobudur memiliki 2.672 panel relief 🏛️",
      "Batik diakui UNESCO sejak 2009 🎨",
      "Angklung diakui UNESCO sejak 2010 🎶",
    ];
    facts.shuffle();
    await _notificationService.showNotification(
      id: 1,
      title: "Wawasan Budaya 🇮🇩",
      body: facts.first,
      payload: "detail_budaya",
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text("Notifikasi berhasil dikirim!"),
        backgroundColor: primaryColor,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Jika sedang search, tampilkan halaman hasil search
    final bool isSearching = _searchQuery.isNotEmpty;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await _refreshData();
            await _loadNearbyPlaces();
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                _buildSearchBar(),
                // Jika sedang search, tampilkan hasil search
                // Jika tidak, tampilkan konten normal
                if (isSearching)
                  _buildSearchResults()
                else ...[
                  _buildCategories(),
                  _buildFeaturedSection(),
                  _buildCollections(),
                  _buildAngklungBanner(),
                  _buildLocationSection(),
                  _buildAIChatBar(),
                  const SizedBox(height: 30),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Widget Components ─────────────────────────────────────

  Widget _buildHeader() {
    String initial = _fullName.isNotEmpty ? _fullName[0].toUpperCase() : "U";
    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "$_greeting, $_fullName",
                style: TextStyle(
                  color: primaryColor,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text(
                "Jelajahi warisan budaya hari ini",
                style: TextStyle(color: Colors.black54, fontSize: 13),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.notifications_active_outlined,
                  color: primaryColor,
                  size: 28,
                ),
                onPressed: _showNotification,
              ),
              GestureDetector(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ProfilePage(),
                    ),
                  ).then((_) => _refreshData());
                },
                child: CircleAvatar(
                  backgroundColor: accentColor,
                  radius: 18,
                  backgroundImage: (_profileImagePath != null &&
                          _profileImagePath!.isNotEmpty)
                      ? FileImage(File(_profileImagePath!))
                      : null,
                  child: (_profileImagePath == null ||
                          _profileImagePath!.isEmpty)
                      ? Text(
                          initial,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Search Bar (AKTIF) ────────────────────────────────────
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocus,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: "Cari batik, tari, kuliner...",
          hintStyle: const TextStyle(fontSize: 14),
          prefixIcon: Icon(Icons.search, color: accentColor),
          // Tombol X muncul saat ada teks
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(Icons.close, color: accentColor, size: 18),
                  onPressed: _clearSearch,
                )
              : null,
          filled: true,
          fillColor: cardWhite,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: accentColor.withOpacity(0.3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: primaryColor, width: 1.5),
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  // ── Hasil Search ──────────────────────────────────────────
  Widget _buildSearchResults() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          child: Row(
            children: [
              Text(
                _searchResults.isEmpty
                    ? 'Tidak ada hasil'
                    : '${_searchResults.length} hasil untuk',
                style: TextStyle(color: Colors.grey[600], fontSize: 13),
              ),
              const SizedBox(width: 6),
              if (_searchResults.isNotEmpty)
                Text(
                  '"$_searchQuery"',
                  style: TextStyle(
                    color: primaryColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),

        // Kosong
        if (_searchResults.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Column(
                children: [
                  Icon(Icons.search_off, size: 48, color: Colors.grey[300]),
                  const SizedBox(height: 10),
                  Text(
                    'Koleksi "$_searchQuery" tidak ditemukan',
                    style: TextStyle(color: Colors.grey[500], fontSize: 13),
                  ),
                ],
              ),
            ),
          )
        else
          // Grid hasil search
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.85,
            ),
            itemCount: _searchResults.length,
            itemBuilder: (context, i) {
              final item = _searchResults[i];
              final color = Color(
                int.parse('FF${item['color_hex'] ?? 'C0A080'}', radix: 16),
              );
              return _searchResultCard(item, color);
            },
          ),

        const SizedBox(height: 30),
      ],
    );
  }

  Widget _searchResultCard(Map<String, dynamic> item, Color headerColor) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CultureDetailPage(
            itemName: item['name'],
            category: item['category'],
            location: item['location'],
            description: item['description'] ?? '',
            imagePath: item['image_path'] ?? '',
            colorHex: item['color_hex'] ?? 'FFF5E1',
          ),
        ),
      ),
      borderRadius: BorderRadius.circular(15),
      child: Container(
        decoration: BoxDecoration(
          color: cardWhite,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: accentColor.withOpacity(0.15)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 6,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Gambar
            Expanded(
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(15)),
                child: (item['image_path'] != null &&
                        (item['image_path'] as String).isNotEmpty)
                    ? Image.asset(
                        item['image_path'] as String,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            _cardColorFallback(headerColor, item['category']),
                      )
                    : _cardColorFallback(headerColor, item['category']),
              ),
            ),
            // Info
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Badge kategori
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: accentColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item['category'] ?? '',
                      style: TextStyle(
                        color: primaryColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item['name'] ?? '',
                    style: TextStyle(
                      color: primaryColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    item['location'] ?? '',
                    style: const TextStyle(color: Colors.grey, fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategories() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          child: Text(
            "Kategori Budaya",
            style: TextStyle(
              color: primaryColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: _isLoadingCategories
              ? ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  itemCount: 5,
                  itemBuilder: (_, __) => Container(
                    width: 80,
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                )
              : ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  itemCount: _categories.length,
                  itemBuilder: (context, i) {
                    final cat = _categories[i];
                    final bool isSelected = cat == _selectedCategory;
                    return GestureDetector(
                      onTap: () => _onCategorySelected(cat),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: isSelected ? primaryColor : cardWhite,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected
                                ? primaryColor
                                : accentColor.withOpacity(0.3),
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: primaryColor.withOpacity(0.3),
                                    blurRadius: 6,
                                    offset: const Offset(0, 3),
                                  ),
                                ]
                              : [],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          cat,
                          style: TextStyle(
                            color: isSelected ? Colors.white : primaryColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFeaturedSection() {
    if (_isLoadingCollections && _featuredItem == null) {
      return Container(
        margin: const EdgeInsets.all(20),
        height: 90,
        decoration: BoxDecoration(
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(15),
        ),
      );
    }
    if (_featuredItem == null) return const SizedBox.shrink();

    final item = _featuredItem!;
    final Color headerColor = Color(
      int.parse('FF${item['color_hex'] ?? 'C0A080'}', radix: 16),
    );

    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CultureDetailPage(
            itemName: item['name'],
            category: item['category'],
            location: item['location'],
            description: item['description'] ?? '',
            imagePath: item['image_path'] ?? '',
            colorHex: item['color_hex'] ?? 'FFF5E1',
          ),
        ),
      ),
      child: Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: cardWhite,
          borderRadius: BorderRadius.circular(15),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 70,
                height: 70,
                child: (item['image_path'] != null &&
                        (item['image_path'] as String).isNotEmpty)
                    ? Image.asset(
                        item['image_path'] as String,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            _cardColorFallback(headerColor, item['category']),
                      )
                    : _cardColorFallback(headerColor, item['category']),
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Text(
                      "Pilihan Hari Ini",
                      style: TextStyle(color: Colors.white, fontSize: 10),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    item['name'] ?? '-',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    item['location'] ?? '',
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, size: 14, color: accentColor),
          ],
        ),
      ),
    );
  }

  Widget _buildCollections() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          _selectedCategory == "Semua"
              ? "Jelajahi Koleksi"
              : "Koleksi $_selectedCategory",
        ),
        if (_isLoadingCollections)
          SizedBox(
            height: 160,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 15),
              itemCount: 3,
              itemBuilder: (_, __) => Container(
                width: 130,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
            ),
          )
        else if (_collections.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Center(
              child: Text(
                "Belum ada koleksi untuk kategori ini.",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ),
          )
        else
          SizedBox(
            height: 160,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 15),
              itemCount: _collections.length,
              itemBuilder: (context, i) {
                final item = _collections[i];
                final color = Color(
                  int.parse('FF${item['color_hex']}', radix: 16),
                );
                return _collectionCard(
                  item['category'],
                  item['name'],
                  item['location'],
                  color,
                  item['image_path'] ?? '',
                  item['color_hex'] ?? 'FFF5E1',
                  item['description'] ?? '',
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _collectionCard(
    String cat,
    String name,
    String loc,
    Color headerColor,
    String imagePath,
    String colorHex,
    String description,
  ) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CultureDetailPage(
            itemName: name,
            category: cat,
            location: loc,
            description: description,
            imagePath: imagePath,
            colorHex: colorHex,
          ),
        ),
      ),
      child: Container(
        width: 130,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: cardWhite,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: accentColor.withOpacity(0.1)),
        ),
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(15)),
                child: imagePath.isNotEmpty
                    ? Image.asset(
                        imagePath,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            _cardColorFallback(headerColor, cat),
                      )
                    : _cardColorFallback(headerColor, cat),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: primaryColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    loc,
                    style: const TextStyle(color: Colors.grey, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardColorFallback(Color color, String label) {
    return Container(
      width: double.infinity,
      color: color,
      child: Center(
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.black54,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildAngklungBanner() {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AngklungPage()),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFE0F2F1),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: const Color(0xFF1D9E75).withOpacity(0.4),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF1D9E75),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.music_note, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 15),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Main Angklung Digital",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  Text(
                    "Guncang HP-mu untuk nada angklung!",
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios,
                size: 14, color: Color(0xFF1D9E75)),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationSection() {
    return Column(
      children: [
        _sectionHeader(
          "Rekomendasi Museum",
          hasAction: true,
          onAction: _loadNearbyPlaces,
        ),
        if (_isLoadingLocation)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: primaryColor),
                ),
                const SizedBox(width: 8),
                const Text("Mendeteksi lokasi...",
                    style: TextStyle(color: Colors.grey, fontSize: 12)),
              ],
            ),
          )
        else if (_locationError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              children: [
                Icon(Icons.location_off, size: 14, color: Colors.orange[700]),
                const SizedBox(width: 6),
                Text(_locationError,
                    style: TextStyle(
                        color: Colors.orange[700], fontSize: 12)),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: _loadNearbyPlaces,
                  child: Text("Coba lagi",
                      style: TextStyle(
                          color: primaryColor,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          )
        else if (_userPosition != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              children: [
                Icon(Icons.my_location, size: 13, color: Colors.green[600]),
                const SizedBox(width: 5),
                Text(
                  "Diurutkan berdasarkan jarak dari lokasimu",
                  style: TextStyle(color: Colors.green[700], fontSize: 11),
                ),
              ],
            ),
          ),
        ...(_nearbyPlaces.take(4).map((place) => _locationItem(
              place['name'] as String,
              _buildSubtitle(place),
              place['icon'] as IconData,
              place['lat'] as double,
              place['lng'] as double,
            ))),
      ],
    );
  }

  String _buildSubtitle(Map<String, dynamic> place) {
    final sub = place['sub'] as String;
    if (place.containsKey('distanceLabel')) {
      return '$sub • ${place['distanceLabel']}';
    }
    return sub;
  }

  Widget _locationItem(
      String title, String sub, IconData icon, double lat, double lng) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: cardWhite,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: primaryColor),
      ),
      title: Text(
        title,
        style: TextStyle(
            color: primaryColor, fontWeight: FontWeight.bold, fontSize: 14),
      ),
      subtitle: Text(sub,
          style: const TextStyle(color: Colors.black54, fontSize: 12)),
      trailing: const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MapPage(destination: LatLng(lat, lng), placeName: title),
        ),
      ),
    );
  }

  Widget _buildAIChatBar() {
    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ChatPage()),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          decoration: BoxDecoration(
            color: cardWhite,
            borderRadius: BorderRadius.circular(25),
            border: Border.all(color: accentColor.withOpacity(0.5)),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withOpacity(0.03), blurRadius: 5),
            ],
          ),
          child: Row(
            children: [
              Icon(Icons.auto_awesome, color: accentColor, size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  "Tanya pakar AI tentang budaya...",
                  style: TextStyle(color: Colors.grey, fontSize: 14),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: primaryColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  "TANYA AI",
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(
    String title, {
    bool hasAction = false,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
                color: primaryColor,
                fontWeight: FontWeight.bold,
                fontSize: 16),
          ),
          if (hasAction)
            GestureDetector(
              onTap: onAction ?? () {},
              child: Text(
                "Perbarui",
                style: TextStyle(
                    color: accentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}