import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

/// Structured address returned by reverse geocoding or manual selection
class StructuredAddress {
  final String formattedAddress;
  final String doorNo;
  final String street;
  final String subLocality;
  final String locality;
  final String city;
  final String state;
  final String pincode;
  final double lat;
  final double lng;

  const StructuredAddress({
    required this.formattedAddress,
    this.doorNo = '',
    this.street = '',
    this.subLocality = '',
    this.locality = '',
    this.city = '',
    this.state = '',
    this.pincode = '',
    required this.lat,
    required this.lng,
  });
}

/// Represents a place suggestion for autocomplete and manual search
class PlaceSuggestion {
  final String displayName; // Short label for dropdown
  final String fullAddress; // Full address to fill the field
  final double lat;
  final double lng;

  const PlaceSuggestion({
    required this.displayName,
    required this.fullAddress,
    required this.lat,
    required this.lng,
  });
}

/// Handles reverse geocoding and place search
/// Focused primarily on Melapalayam and surrounding areas (within ~10 km:
/// Palayamkottai, Vannarpettai, Tirunelveli Town, New Bus Stand)
class LocationService {
  // Center of Melapalayam Hub, Tirunelveli (aligned with 3.3 km Kurukkuthurai route)
  static const double melapalayamLat = 8.7115;
  static const double melapalayamLng = 77.7025;

  // ~10 km radius in degrees (≈ 0.09°)
  static const double radiusDeg = 0.09;

  static const String _userAgent = 'MPM-Express-App/2.0 (zippo@melapalayam.local)';

  // Viewbox for biasing Nominatim search toward Melapalayam
  static final String _viewbox =
      '${(melapalayamLng - radiusDeg).toStringAsFixed(6)},'
      '${(melapalayamLat + radiusDeg).toStringAsFixed(6)},'
      '${(melapalayamLng + radiusDeg).toStringAsFixed(6)},'
      '${(melapalayamLat - radiusDeg).toStringAsFixed(6)}';

  // ─── Curated Local Places & Streets in Melapalayam & Surrounding Area (10 km) ───
  static const List<Map<String, dynamic>> _localPlacesDb = [
    // Melapalayam Core Streets & Areas
    // ── Newly Added Melapalayam Local Streets & Sub-Localities ──
    {
      'name': 'Kodimaram (கொடிமரம்)',
      'area': 'Melapalayam',
      'full': 'Kodimaram Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7230,
      'lng': 77.6912,
    },
 
    {
      'name': 'Anna Street (அண்ணா தெரு)',
      'area': 'Melapalayam',
      'full': 'Anna Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7240,
      'lng': 77.6925,
    },

    {
      'name': 'Jinnah Nagar (ஜின்னா நகர்)',
      'area': 'Melapalayam',
      'full': 'Jinnah Nagar, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7262,
      'lng': 77.6948,
    },
    {
      'name': 'Madina Nagar (மதீனா நகர்)',
      'area': 'Melapalayam',
      'full': 'Madina Nagar, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7275,
      'lng': 77.6955,
    },
    {
      'name': 'Poolathevan Street (பூலத்தேவன் தெரு)',
      'area': 'Melapalayam',
      'full': 'Poolathevan Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7215,
      'lng': 77.6902,
    },
    {
      'name': 'Kulumani Street (குளுமணி தெரு)',
      'area': 'Melapalayam',
      'full': 'Kulumani Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7224,
      'lng': 77.6896,
    },
    {
      'name': 'Mela Kottai Street (மேல கோட்டை தெரு)',
      'area': 'Melapalayam',
      'full': 'Mela Kottai Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7218,
      'lng': 77.6888,
    },
    {
      'name': 'Keela Kottai Street (கீழ கோட்டை தெரு)',
      'area': 'Melapalayam',
      'full': 'Keela Kottai Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7216,
      'lng': 77.6894,
    },
    {
      'name': 'Pattapathu (பட்டப்பத்து)',
      'area': 'Melapalayam',
      'full': 'Pattapathu Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7205,
      'lng': 77.6870,
    },
    {
      'name': 'Chidambaram Nagar (சிதம்பரம் நகர்)',
      'area': 'Melapalayam',
      'full': 'Chidambaram Nagar, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7285,
      'lng': 77.6960,
    },
    {
      'name': 'Thiru Vi Ka Street (திரு வி க தெரு)',
      'area': 'Melapalayam',
      'full': 'Thiru Vi Ka Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7238,
      'lng': 77.6922,
    },
    {
      'name': 'Kamaraj Street (காமராஜ் தெரு)',
      'area': 'Melapalayam',
      'full': 'Kamaraj Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7242,
      'lng': 77.6928,
    },
    {
      'name': 'Netaji Street (நேதாஜி தெரு)',
      'area': 'Melapalayam',
      'full': 'Netaji Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7246,
      'lng': 77.6934,
    },
    {
      'name': 'Bharathiyar Street (பாரதியார் தெரு)',
      'area': 'Melapalayam',
      'full': 'Bharathiyar Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7250,
      'lng': 77.6938,
    },
    {
      'name': 'New Colony (நியூ காலனி)',
      'area': 'Melapalayam',
      'full': 'New Colony, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7270,
      'lng': 77.6920,
    },
    {
      'name': 'Hameempuram Main Road',
      'area': 'Melapalayam',
      'full': 'Hameempuram Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7220,
      'lng': 77.6905,
    },
    {
      'name': 'Hameempuram 1st Street',
      'area': 'Melapalayam',
      'full': 'Hameempuram 1st Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7222,
      'lng': 77.6908,
    },
    {
      'name': 'Hameempuram 2nd Street',
      'area': 'Melapalayam',
      'full': 'Hameempuram 2nd Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7225,
      'lng': 77.6912,
    },
    {
      'name': 'Hameempuram 3rd Street',
      'area': 'Melapalayam',
      'full': 'Hameempuram 3rd Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7228,
      'lng': 77.6915,
    },
    {
      'name': 'Hameempuram 4th Street',
      'area': 'Melapalayam',
      'full': 'Hameempuram 4th Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7231,
      'lng': 77.6918,
    },
    {
      'name': 'Hameempuram 5th Street',
      'area': 'Melapalayam',
      'full': 'Hameempuram 5th Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7234,
      'lng': 77.6920,
    },
    {
      'name': 'Bazaar Main Road (பஜார் மெயின் ரோடு)',
      'area': 'Melapalayam',
      'full': 'Bazaar Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7235,
      'lng': 77.6910,
    },
    {
      'name': 'Melapalayam Uzhavar Sandhai (உழவர் சந்தை)',
      'area': 'Melapalayam',
      'full': 'Uzhavar Sandhai, Market Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7250,
      'lng': 77.6930,
    },
    {
      'name': 'Melapalayam Police Station',
      'area': 'Melapalayam',
      'full': 'Police Station Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7245,
      'lng': 77.6900,
    },
    {
      'name': 'Melapalayam Post Office',
      'area': 'Melapalayam',
      'full': 'Head Post Office Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7238,
      'lng': 77.6908,
    },
    {
      'name': 'Melapalayam Railway Station',
      'area': 'Melapalayam',
      'full': 'Station Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7210,
      'lng': 77.6880,
    },
    {
      'name': 'Shifa Hospital',
      'area': 'Melapalayam',
      'full': 'Shifa Hospital, Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7255,
      'lng': 77.6940,
    },
    {
      'name': 'Periya Theru (Big Street / பெரிய தெரு)',
      'area': 'Melapalayam',
      'full': 'Periya Theru (Big Street), Melapalayam, Tirunelveli - 627005',
      'lat': 8.7230,
      'lng': 77.6900,
    },
    {
      'name': 'Chinna Theru (Small Street / சின்ன தெரு)',
      'area': 'Melapalayam',
      'full': 'Chinna Theru, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7228,
      'lng': 77.6895,
    },
   
    {
      'name': 'Periya Thaikka Mosque',
      'area': 'Melapalayam',
      'full': 'Periya Thaikka Pallivasal, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7240,
      'lng': 77.6915,
    },
    {
      'name': 'Kattubawa Mosque',
      'area': 'Melapalayam',
      'full': 'Kattubawa Pallivasal Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7232,
      'lng': 77.6922,
    },
    {
      'name': 'VST Pallivasal Street',
      'area': 'Melapalayam',
      'full': 'VST Pallivasal Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7248,
      'lng': 77.6918,
    },
    {
      'name': 'Melapalayam Roundana / Junction',
      'area': 'Melapalayam',
      'full': 'Melapalayam Roundana, Main Road, Tirunelveli - 627005',
      'lat': 8.7252,
      'lng': 77.6950,
    },
    {
      'name': 'Kurichi (குறிச்சி)',
      'area': 'Melapalayam',
      'full': 'Kurichi Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7180,
      'lng': 77.6950,
    },
    {
      'name': 'Karivalam (கரிவலம்)',
      'area': 'Melapalayam',
      'full': 'Karivalam Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7195,
      'lng': 77.6890,
    },
    {
      'name': 'Al Ameen Nagar',
      'area': 'Melapalayam',
      'full': 'Al Ameen Nagar, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7270,
      'lng': 77.6890,
    },
    {
      'name': 'Rahmath Nagar',
      'area': 'Melapalayam',
      'full': 'Rahmath Nagar Main Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7280,
      'lng': 77.6935,
    },
    {
      'name': 'Azad Nagar',
      'area': 'Melapalayam',
      'full': 'Azad Nagar, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7265,
      'lng': 77.6945,
    },
    {
      'name': 'Muslim Higher Secondary School',
      'area': 'Melapalayam',
      'full': 'Muslim HSS Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7242,
      'lng': 77.6928,
    },
    {
      'name': 'Mount Zion School Road',
      'area': 'Melapalayam',
      'full': 'Mount Zion School Road, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7258,
      'lng': 77.6960,
    },
    {
      'name': 'Quaid-e-Millath Street',
      'area': 'Melapalayam',
      'full': 'Quaid-e-Millath Street, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7236,
      'lng': 77.6902,
    },
    {
      'name': 'Asura Mela Theru (அசுரா மேல தெரு)',
      'area': 'Melapalayam',
      'full': 'Asura Mela Theru, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7225,
      'lng': 77.6885,
    },
    {
      'name': 'Asura Keela Theru (அசுரா கீழ தெரு)',
      'area': 'Melapalayam',
      'full': 'Asura Keela Theru, Melapalayam, Tirunelveli - 627005',
      'lat': 8.7223,
      'lng': 77.6892,
    },

    // ── Surrounding Area: Palayamkottai (~3-5 km) ──
    {
      'name': 'Palayamkottai Market & Bus Stand',
      'area': 'Palayamkottai',
      'full': 'Market Road, Palayamkottai, Tirunelveli - 627002',
      'lat': 8.7180,
      'lng': 77.7280,
    },
    {
      'name': 'Palayamkottai High Ground',
      'area': 'Palayamkottai',
      'full': 'High Ground, Palayamkottai, Tirunelveli - 627011',
      'lat': 8.7120,
      'lng': 77.7420,
    },
    {
      'name': 'St. Xavier\'s College Road',
      'area': 'Palayamkottai',
      'full': 'St. Xavier\'s College Road, Palayamkottai, Tirunelveli - 627002',
      'lat': 8.7150,
      'lng': 77.7310,
    },
    {
      'name': 'Sarah Tucker College Road',
      'area': 'Palayamkottai',
      'full': 'Sarah Tucker College Road, Palayamkottai, Tirunelveli - 627007',
      'lat': 8.7200,
      'lng': 77.7350,
    },
    {
      'name': 'Palayamkottai Government Hospital (GH)',
      'area': 'Palayamkottai',
      'full': 'Tiruchendur Road, Palayamkottai, Tirunelveli - 627002',
      'lat': 8.7165,
      'lng': 77.7260,
    },

    // ── Surrounding Area: Vannarpettai (~5-6 km) ──
    {
      'name': 'Vannarpettai Chellapandian Circle',
      'area': 'Vannarpettai',
      'full': 'Chellapandian Circle, Vannarpettai, Tirunelveli - 627003',
      'lat': 8.7290,
      'lng': 77.7120,
    },
    {
      'name': 'South Bypass Road, Vannarpettai',
      'area': 'Vannarpettai',
      'full': 'South Bypass Road, Vannarpettai, Tirunelveli - 627003',
      'lat': 8.7275,
      'lng': 77.7160,
    },

    // ── Surrounding Area: Tirunelveli Town (~7-8 km) ──
    {
      'name': 'Tirunelveli Town Nellaiappar Temple',
      'area': 'Tirunelveli Town',
      'full': 'Car Street (ரத வீதி), Nellaiappar Temple, Tirunelveli Town - 627006',
      'lat': 8.7285,
      'lng': 77.6850,
    },
    {
      'name': 'Tirunelveli Town Railway Station Road',
      'area': 'Tirunelveli Town',
      'full': 'Station Road, Tirunelveli Town - 627006',
      'lat': 8.7300,
      'lng': 77.6820,
    },
    {
      'name': 'Tirunelveli Town Arch / Bazaar',
      'area': 'Tirunelveli Town',
      'full': 'Town Arch Bazaar Road, Tirunelveli Town - 627006',
      'lat': 8.7295,
      'lng': 77.6840,
    },

    // ── Surrounding Area: New Bus Stand (~8-10 km) ──
    {
      'name': 'New Bus Stand (MGR Bus Terminus)',
      'area': 'New Bus Stand',
      'full': 'MGR New Bus Terminus, Vepper Kulam, Tirunelveli - 627007',
      'lat': 8.7050,
      'lng': 77.7550,
    },
    {
      'name': 'Tirunelveli Railway Junction (Nellai Jn)',
      'area': 'Tirunelveli Junction',
      'full': 'Junction Main Road, Tirunelveli - 627001',
      'aliases': 'junction railway station nellai jn train station',
      'lat': 8.7346,
      'lng': 77.7093,
    },
    {
      'name': 'Kurukkuthurai (குறுக்குத்துறை)',
      'area': 'Kurukkuthurai',
      'full': 'Kurukkuthurai, Tirunelveli - 627001',
      'aliases': 'kurukudurai kurukuthurai kurukkuthurai kurukku thurai murugan temple',
      'lat': 8.7260,
      'lng': 77.7055,
    },
    // Zone 1 (0–3 km -> ₹24)
    {'name': 'Kurichi (குறிச்சி)', 'area': 'Kurichi', 'full': 'Kurichi, Melapalayam, Tirunelveli - 627005', 'aliases': 'kurichi kuruchi', 'lat': 8.7130, 'lng': 77.7110},
    {'name': 'Melanatham (மேலநத்தம்)', 'area': 'Melanatham', 'full': 'Melanatham, Melapalayam, Tirunelveli - 627005', 'aliases': 'melanatham', 'lat': 8.7025, 'lng': 77.6975},
    {'name': 'Karungulam (கருங்குளம்)', 'area': 'Karungulam', 'full': 'Karungulam, Melapalayam, Tirunelveli - 627005', 'aliases': 'karungulam', 'lat': 8.7030, 'lng': 77.7160},
    {'name': 'Hameempuram (ஹமீம்புரம்)', 'area': 'Hameempuram', 'full': 'Hameempuram, Melapalayam, Tirunelveli - 627005', 'aliases': 'hameempuram hammepuram', 'lat': 8.7085, 'lng': 77.7075},
    {'name': 'Raja Nagar (ராஜா நகர்)', 'area': 'Raja Nagar', 'full': 'Raja Nagar, Melapalayam, Tirunelveli - 627005', 'aliases': 'raja nagar rajanagar', 'lat': 8.7095, 'lng': 77.6980},
    {'name': 'Reliance Petrol Bunk, Melapalayam', 'area': 'Melapalayam', 'full': 'Reliance Petrol Bunk, Melapalayam, Tirunelveli - 627005', 'aliases': 'reliance petrol bunk petrol pump', 'lat': 8.7070, 'lng': 77.7090},
    // Zone 2 (3–6 km -> ₹34)
    {'name': 'New Bus Stand (புதிய பேருந்து நிலையம்)', 'area': 'New Bus Stand', 'full': 'New Bus Stand, Tirunelveli - 627007', 'aliases': 'new bus stand new bustand bustand mofussil', 'lat': 8.7050, 'lng': 77.7340},
    {'name': 'Palayamkottai (பாளையங்கோட்டை)', 'area': 'Palayamkottai', 'full': 'Palayamkottai, Tirunelveli - 627002', 'aliases': 'palayamkottai palai murugankurichi', 'lat': 8.7160, 'lng': 77.7330},
    {'name': 'Tirunelveli Town (டவுன்)', 'area': 'Tirunelveli Town', 'full': 'Tirunelveli Town, Tirunelveli - 627006', 'aliases': 'town nellaiappar car street', 'lat': 8.7285, 'lng': 77.6880},
    {'name': 'Vannarpettai (வண்ணார்பேட்டை)', 'area': 'Vannarpettai', 'full': 'Vannarpettai, Tirunelveli - 627003', 'aliases': 'vannarpettai vannar pettai vannarpet', 'lat': 8.7320, 'lng': 77.7215},
    {'name': 'Kokkirakulam (கொக்கிரகுளம்)', 'area': 'Kokkirakulam', 'full': 'Kokkirakulam, Tirunelveli - 627009', 'aliases': 'kokkirakulam', 'lat': 8.7305, 'lng': 77.7160},
    {'name': 'Perumalpuram (பெருமாள்புரம்)', 'area': 'Perumalpuram', 'full': 'Perumalpuram, Tirunelveli - 627007', 'aliases': 'perumalpuram perumal puram', 'lat': 8.6980, 'lng': 77.7360},
    {'name': 'Thakkalmalpuram (தக்கமால்புரம்)', 'area': 'Thakkalmalpuram', 'full': 'Thakkalmalpuram, Tirunelveli - 627007', 'aliases': 'takkalmalpuram thakkalmalpuram', 'lat': 8.7100, 'lng': 77.7420},
    {'name': 'NGO Colony (என்ஜிஓ காலனி)', 'area': 'NGO Colony', 'full': 'NGO Colony, Tirunelveli - 627007', 'aliases': 'ngo colony', 'lat': 8.6940, 'lng': 77.7340},
    {'name': 'Xavier Colony (சேவியர் காலனி)', 'area': 'Xavier Colony', 'full': 'Xavier Colony, Tirunelveli - 627005', 'aliases': 'xavier colony xevier colony', 'lat': 8.7075, 'lng': 77.7240},
    {'name': 'Kunnathur (குன்னத்தூர்)', 'area': 'Kunnathur', 'full': 'Kunnathur, Tirunelveli - 627006', 'aliases': 'kunnathur', 'lat': 8.7220, 'lng': 77.6780},
    {'name': 'Munnerpallam (முன்னீர்பள்ளம்)', 'area': 'Munnerpallam', 'full': 'Munnerpallam, Tirunelveli - 627356', 'aliases': 'munnerpalam munneerpallam', 'lat': 8.6850, 'lng': 77.7100},
    // Zone 3 (6–10 km -> ₹44)
    {'name': 'Reddiyarpatti (ரெட்டியார்பட்டி)', 'area': 'Reddiyarpatti', 'full': 'Reddiyarpatti, Tirunelveli - 627007', 'aliases': 'reddiyarpatti reddiarpatti', 'lat': 8.6860, 'lng': 77.7380},
    {'name': 'Pettai / Town Pettai (பேட்டை)', 'area': 'Pettai', 'full': 'Pettai, Tirunelveli - 627004', 'aliases': 'pettai town pettai town-pettai', 'lat': 8.7320, 'lng': 77.6650},
    {'name': 'Palayapettai (பாளையப்பேட்டை)', 'area': 'Palayapettai', 'full': 'Palayapettai, Tirunelveli - 627008', 'aliases': 'palaya pettai palayapettai', 'lat': 8.7380, 'lng': 77.6740},
    {'name': 'Gandhi Nagar (காந்தி நகர்)', 'area': 'Gandhi Nagar', 'full': 'Gandhi Nagar, Tirunelveli - 627008', 'aliases': 'gandhi nagar gandhinagar', 'lat': 8.7420, 'lng': 77.6980},
    {'name': 'Samathanapuram (சமாதானபுரம்)', 'area': 'Samathanapuram', 'full': 'Samathanapuram, Palayamkottai, Tirunelveli - 627002', 'aliases': 'samathana puram samathanapuram', 'lat': 8.7210, 'lng': 77.7420},
    {'name': "St. Xavier's College (சேவியர் கல்லூரி)", 'area': 'Palayamkottai', 'full': "St. Xavier's College, Palayamkottai, Tirunelveli - 627002", 'aliases': 'xaviers college xavier college', 'lat': 8.7195, 'lng': 77.7385},
    {'name': 'Anna Stadium (அண்ணா ஸ்டேடியம்)', 'area': 'Palayamkottai', 'full': 'Anna Stadium, Palayamkottai, Tirunelveli - 627002', 'aliases': 'anna stadium anna statium', 'lat': 8.7235, 'lng': 77.7395},
    {'name': 'High Ground / Medical College (ஹை கிரவுண்ட்)', 'area': 'High Ground', 'full': 'High Ground, Palayamkottai, Tirunelveli - 627011', 'aliases': 'high ground highground medical college tvsh', 'lat': 8.7110, 'lng': 77.7510},
    {'name': 'Tirunelveli District Court (நீதிமன்றம்)', 'area': 'Kokkirakulam', 'full': 'District Court, Kokkirakulam, Tirunelveli - 627009', 'aliases': 'court district court', 'lat': 8.7330, 'lng': 77.7180},
    {'name': 'NGO A Colony (என்ஜிஓ ஏ காலனி)', 'area': 'NGO A Colony', 'full': 'NGO A Colony, Tirunelveli - 627007', 'aliases': 'ngo a colony', 'lat': 8.6910, 'lng': 77.7410},
    {'name': 'NGO B Colony (என்ஜிஓ பி காலனி)', 'area': 'NGO B Colony', 'full': 'NGO B Colony, Tirunelveli - 627007', 'aliases': 'ngo b colony', 'lat': 8.6885, 'lng': 77.7435},
    {'name': 'Tharuvai (தருவை)', 'area': 'Tharuvai', 'full': 'Tharuvai, Tirunelveli - 627356', 'aliases': 'tharuvai', 'lat': 8.6720, 'lng': 77.7120},
    {'name': 'Araikulam (அரைகுளம்)', 'area': 'Araikulam', 'full': 'Araikulam, Tirunelveli - 627356', 'aliases': 'araikulam', 'lat': 8.6740, 'lng': 77.6940},
    {'name': 'Udaiyarpatti (உடையார்பட்டி)', 'area': 'Udaiyarpatti', 'full': 'Udaiyarpatti, Tirunelveli - 627001', 'aliases': 'udaiyarppati udaiyarpatti', 'lat': 8.7520, 'lng': 77.7160},
    {'name': 'Thachanallur (தச்சநல்லூர்)', 'area': 'Thachanallur', 'full': 'Thachanallur, Tirunelveli - 627358', 'aliases': 'thachanallur', 'lat': 8.7560, 'lng': 77.7120},
    // Requested Melapalayam & Surrounding Main Localities
    {'name': 'Kulavanigarpuram / Gulavanikapuram (குலவணிகர்புரம்)', 'area': 'Kulavanigarpuram', 'full': 'Kulavanigarpuram, Melapalayam, Tirunelveli - 627005', 'aliases': 'gulavanikapuram gulavanigarpuram kulavanigarpuram kulavanikapuram', 'lat': 8.7042, 'lng': 77.7058},
    {'name': 'Veeramanikapuram (வீரமாணிக்கபுரம்)', 'area': 'Veeramanikapuram', 'full': 'Veeramanikapuram, Melapalayam, Tirunelveli - 627005', 'aliases': 'veeramanikapuram veeramanickapuram', 'lat': 8.7068, 'lng': 77.6945},
    {'name': 'Palayamkottai Railway Gate (ரயில்வே கேட்)', 'area': 'Palayamkottai', 'full': 'Palayamkottai Railway Gate, Tirunelveli - 627002', 'aliases': 'palayamkottai railway gate railway gate palai gate', 'lat': 8.7172, 'lng': 77.7232},
    {'name': 'Santhai Roundana (சந்தை ரவுண்டானா)', 'area': 'Melapalayam', 'full': 'Santhai Roundana, Melapalayam, Tirunelveli - 627005', 'aliases': 'santhai roundana sandhai roundana bazaar roundana', 'lat': 8.7098, 'lng': 77.7020},
    {'name': 'Sivarajapuram (சிவராஜபுரம்)', 'area': 'Melapalayam', 'full': 'Sivarajapuram, Melapalayam, Tirunelveli - 627005', 'aliases': 'sivarajapuram', 'lat': 8.7055, 'lng': 77.7010},
    {'name': 'Al-Ameen Nagar (அல்-அமீன் நகர்)', 'area': 'Melapalayam', 'full': 'Al-Ameen Nagar, Melapalayam, Tirunelveli - 627005', 'aliases': 'al ameen nagar alameen nagar', 'lat': 8.7072, 'lng': 77.6992},
    {'name': 'Rahmath Nagar (ரஹ்மத் நகர்)', 'area': 'Palayamkottai', 'full': 'Rahmath Nagar, Palayamkottai, Tirunelveli - 627011', 'aliases': 'rahmath nagar', 'lat': 8.7040, 'lng': 77.7430},
    {'name': 'Shanthi Nagar (சாந்தி நகர்)', 'area': 'Palayamkottai', 'full': 'Shanthi Nagar, Palayamkottai, Tirunelveli - 627002', 'aliases': 'shanthi nagar shanti nagar', 'lat': 8.7125, 'lng': 77.7380},
    {'name': 'Maharaja Nagar (மகாராஜா நகர்)', 'area': 'Palayamkottai', 'full': 'Maharaja Nagar, Tirunelveli - 627011', 'aliases': 'maharaja nagar', 'lat': 8.7080, 'lng': 77.7485},
    {'name': 'KTC Nagar (கேடிசி நகர்)', 'area': 'KTC Nagar', 'full': 'KTC Nagar, Tirunelveli - 627011', 'aliases': 'ktc nagar', 'lat': 8.7165, 'lng': 77.7610},
    {'name': 'Murugankurichi (முருகன்குறிச்சி)', 'area': 'Palayamkottai', 'full': 'Murugankurichi, Palayamkottai, Tirunelveli - 627002', 'aliases': 'murugankurichi', 'lat': 8.7205, 'lng': 77.7275},
  ];

  /// Detailed reverse geocoding preserving exact coordinates and structured locality components.
  static Future<StructuredAddress> reverseGeocodeDetailed(double lat, double lng) async {
    final distFromHub = calculateRoadDistanceKm(melapalayamLat, melapalayamLng, lat, lng);
    final isInMelapalayamCore = distFromHub <= 3.0;

    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&lat=$lat&lon=$lng&zoom=18&addressdetails=1',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 7));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final address = data['address'] as Map<String, dynamic>?;
        final placeName = (data['name'] ?? '').toString().trim();
        if (address != null) {
          final doorNo = (address['house_number'] ?? '').toString().trim();
          final street = (address['road'] ??
                  address['street'] ??
                  address['pedestrian'] ??
                  address['footway'] ??
                  address['path'] ??
                  '')
              .toString()
              .trim();
          final landmark = (address['amenity'] ??
                  address['shop'] ??
                  address['building'] ??
                  address['place_of_worship'] ??
                  address['historic'] ??
                  address['tourism'] ??
                  address['office'] ??
                  placeName)
              .toString()
              .trim();
          String subLocality = (address['neighbourhood'] ??
                  address['quarter'] ??
                  address['hamlet'] ??
                  address['residential'] ??
                  address['city_district'] ??
                  '')
              .toString()
              .trim();
          if (subLocality.isEmpty &&
              landmark.isNotEmpty &&
              landmark.toLowerCase() != street.toLowerCase()) {
            subLocality = landmark;
          }
          String locality = (address['suburb'] ?? address['village'] ?? address['town'] ?? '').toString().trim();
          if (locality.isEmpty && isInMelapalayamCore) locality = 'Melapalayam';
          final city = (address['city'] ?? address['state_district'] ?? 'Tirunelveli').toString().trim();
          final state = (address['state'] ?? 'Tamil Nadu').toString().trim();
          final pincode = (address['postcode'] ?? '').toString().trim();

          final formatted = _buildFullAddress(
            address,
            data['display_name'] as String? ?? '',
            placeName: placeName,
            fallbackLocality: isInMelapalayamCore ? 'Melapalayam' : '',
          );
          return StructuredAddress(
            formattedAddress: formatted.isNotEmpty ? formatted : _getClosestLocalAddressFallback(lat, lng),
            doorNo: doorNo,
            street: street,
            subLocality: subLocality,
            locality: locality,
            city: city,
            state: state,
            pincode: pincode,
            lat: lat,
            lng: lng,
          );
        }
      }
    } catch (_) {}

    // Backup fast reverse geocoder (BigDataCloud)
    try {
      final bdcUri = Uri.parse(
        'https://api.bigdatacloud.net/data/reverse-geocode-client'
        '?latitude=$lat&longitude=$lng&localityLanguage=en',
      );
      final bdcRes = await http.get(bdcUri).timeout(const Duration(seconds: 6));
      if (bdcRes.statusCode == 200) {
        final bdc = jsonDecode(bdcRes.body) as Map<String, dynamic>;
        final bdcLoc = (bdc['locality'] ?? '').toString().trim();
        final city = (bdc['city'] ?? 'Tirunelveli').toString().trim();
        final subdiv = (bdc['principalSubdivision'] ?? 'Tamil Nadu').toString().trim();
        final locality = (bdcLoc.isNotEmpty && bdcLoc.toLowerCase() != city.toLowerCase())
            ? bdcLoc
            : (isInMelapalayamCore ? 'Melapalayam' : bdcLoc);
        final parts = <String>[];
        if (locality.isNotEmpty) parts.add(locality);
        if (city.isNotEmpty && !parts.contains(city)) parts.add(city);
        if (subdiv.isNotEmpty && !parts.contains(subdiv)) parts.add(subdiv);
        if (parts.isNotEmpty) {
          return StructuredAddress(
            formattedAddress: parts.join(', '),
            locality: locality,
            city: city,
            state: subdiv,
            lat: lat,
            lng: lng,
          );
        }
      }
    } catch (_) {}

    final fallback = _getClosestLocalAddressFallback(lat, lng);
    return StructuredAddress(
      formattedAddress: fallback,
      locality: isInMelapalayamCore ? 'Melapalayam' : '',
      city: 'Tirunelveli',
      state: 'Tamil Nadu',
      lat: lat,
      lng: lng,
    );
  }

  /// Reverse geocode a GPS position to a clean, readable text format.
  /// If Nominatim API fails or gives raw coordinates, finds closest Melapalayam
  /// landmark so riders and customers always have a human-readable address.
  static Future<String> reverseGeocode(double lat, double lng) async {
    final detailed = await reverseGeocodeDetailed(lat, lng);
    return detailed.formattedAddress;
  }

  /// Search for places matching [query], prioritizing Melapalayam and ~10 km surroundings.
  static String _fuzzyNormalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '')
        .replaceAll('th', 'd')
        .replaceAll(RegExp(r'(.)\1+'), r'$1');
  }

  /// Matches local database instantly (with spelling-alias & fuzzy matching) and merges with Nominatim search.
  static Future<List<PlaceSuggestion>> searchPlaces(String query) async {
    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.length < 2) return [];
    final fuzzyQ = _fuzzyNormalize(cleanQuery);

    final suggestions = <PlaceSuggestion>[];
    final seenAddresses = <String>{};

    // 1. Instant Match from Local Melapalayam & 10km Surrounding Database
    for (final place in _localPlacesDb) {
      final name = (place['name'] as String).toLowerCase();
      final area = (place['area'] as String).toLowerCase();
      final full = (place['full'] as String).toLowerCase();
      final aliases = (place['aliases'] as String? ?? '').toLowerCase();

      final directMatch = name.contains(cleanQuery) ||
          area.contains(cleanQuery) ||
          full.contains(cleanQuery) ||
          aliases.contains(cleanQuery);
      final fuzzyMatch = fuzzyQ.length >= 4 &&
          (_fuzzyNormalize(name).contains(fuzzyQ) ||
              _fuzzyNormalize(area).contains(fuzzyQ) ||
              _fuzzyNormalize(aliases).contains(fuzzyQ));

      if (directMatch || fuzzyMatch) {
        final fullAddr = place['full'] as String;
        if (!seenAddresses.contains(fullAddr)) {
          seenAddresses.add(fullAddr);
          suggestions.add(PlaceSuggestion(
            displayName: '${place['name']} (${place['area']})',
            fullAddress: fullAddr,
            lat: place['lat'] as double,
            lng: place['lng'] as double,
          ));
        }
      }
    }

    // 2. Fetch live OpenStreetMap Nominatim results across Tirunelveli (biased to Melapalayam via viewbox)
    try {
      final encoded = Uri.encodeQueryComponent('$cleanQuery, Tirunelveli');
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?q=$encoded'
        '&format=jsonv2'
        '&addressdetails=1'
        '&limit=8'
        '&countrycodes=in'
        '&viewbox=$_viewbox'
        '&bounded=0',
      );

      final response = await http
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final List<dynamic> results = jsonDecode(response.body) as List<dynamic>;

        for (final item in results) {
          final double itemLat = double.tryParse(item['lat'].toString()) ?? 0.0;
          final double itemLng = double.tryParse(item['lon'].toString()) ?? 0.0;

          // Distance filter: strictly limit to 11 km around Melapalayam
          final distKm = _haversineKm(itemLat, itemLng, melapalayamLat, melapalayamLng);
          if (distKm > 11.0) continue;

          final address = item['address'] as Map<String, dynamic>?;
          final rawDisplay = item['display_name'] as String? ?? '';
          final fullFormatted = _buildFullAddress(address, rawDisplay);
          final shortDisplay = _buildShortDisplay(address, rawDisplay);

          if (!seenAddresses.contains(fullFormatted) && fullFormatted.isNotEmpty) {
            seenAddresses.add(fullFormatted);
            suggestions.add(PlaceSuggestion(
              displayName: shortDisplay,
              fullAddress: fullFormatted,
              lat: itemLat,
              lng: itemLng,
            ));
          }
        }
      }
    } catch (_) {
      // Local suggestions already populated
    }

    // Prioritize Melapalayam results first, then surrounding areas
    suggestions.sort((a, b) {
      final aMpm = a.fullAddress.contains('Melapalayam');
      final bMpm = b.fullAddress.contains('Melapalayam');
      if (aMpm && !bMpm) return -1;
      if (!aMpm && bMpm) return 1;
      return 0;
    });

    return suggestions;
  }

  // ─── Address formatting helpers ───────────────────────────────────────────

  static String _buildShortDisplay(Map<String, dynamic>? address, String rawDisplay) {
    if (address == null) {
      return _cleanDisplayName(rawDisplay);
    }

    final parts = <String>[];
    final landmark = address['amenity'] as String? ??
        address['shop'] as String? ??
        address['building'] as String? ??
        address['leisure'] as String? ??
        address['road'] as String?;
    if (landmark != null && landmark.isNotEmpty) parts.add(landmark);

    final area = address['suburb'] as String? ??
        address['neighbourhood'] as String? ??
        address['residential'] as String? ??
        address['quarter'] as String?;
    if (area != null && area.isNotEmpty && !parts.contains(area)) parts.add(area);

    final city = address['town'] as String? ?? address['city'] as String?;
    if (city != null && city.isNotEmpty && !parts.contains(city)) parts.add(city);

    if (parts.isEmpty) {
      return _cleanDisplayName(rawDisplay);
    }
    return parts.join(', ');
  }

  static String _buildFullAddress(
    Map<String, dynamic>? address,
    String rawDisplay, {
    String placeName = '',
    String fallbackLocality = '',
  }) {
    if (address == null) return _cleanDisplayName(rawDisplay);

    final parts = <String>[];
    void addUnique(String? val) {
      final v = (val ?? '').trim();
      if (v.isEmpty) return;
      final lower = v.toLowerCase();
      if (!parts.any((p) => p.toLowerCase() == lower)) {
        parts.add(v);
      }
    }

    // 1. Landmark / Shop / Building / POI Name
    final landmark = (address['amenity'] as String? ??
            address['shop'] as String? ??
            address['building'] as String? ??
            address['place_of_worship'] as String? ??
            address['historic'] as String? ??
            address['tourism'] as String? ??
            address['office'] as String? ??
            placeName)
        .trim();

    // 2. House number & Street/Road
    final houseNumber = (address['house_number'] as String? ?? '').trim();
    final road = (address['road'] as String? ??
            address['street'] as String? ??
            address['pedestrian'] as String? ??
            address['footway'] as String? ??
            address['path'] as String? ??
            '')
        .trim();
    if (houseNumber.isNotEmpty && road.isNotEmpty) {
      addUnique('$houseNumber, $road');
    } else if (road.isNotEmpty) {
      addUnique(road);
    }

    // Include landmark if distinct from street
    if (landmark.isNotEmpty && landmark.toLowerCase() != road.toLowerCase()) {
      addUnique(landmark);
    }

    // 3. Sub-locality / Neighbourhood / Quarter (e.g. Kodimaram, Anna Nagar)
    final subLocality = (address['neighbourhood'] as String? ??
            address['quarter'] as String? ??
            address['hamlet'] as String? ??
            address['residential'] as String? ??
            address['city_district'] as String? ??
            '')
        .trim();
    addUnique(subLocality);

    // 4. Locality / Suburb / Village / Town (e.g. Melapalayam, Palayamkottai)
    final locality = (address['suburb'] as String? ??
            address['village'] as String? ??
            address['town'] as String? ??
            fallbackLocality)
        .trim();
    addUnique(locality);

    // 5. City / District
    final city = (address['city'] as String? ??
            address['state_district'] as String? ??
            'Tirunelveli')
        .trim();
    addUnique(city);

    // 6. Postcode
    final postcode = (address['postcode'] as String? ?? '').trim();
    if (postcode.isNotEmpty) {
      return '${parts.join(', ')} - $postcode';
    }

    if (parts.isEmpty) return _cleanDisplayName(rawDisplay);
    return parts.join(', ');
  }

  static String _cleanDisplayName(String rawDisplay) {
    final segments = rawDisplay.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (segments.length <= 4) return segments.join(', ');
    return segments.take(4).join(', ');
  }

  static String _getClosestLocalAddressFallback(double lat, double lng) {
    double minDistance = double.infinity;
    Map<String, dynamic> closest = _localPlacesDb.first;

    for (final p in _localPlacesDb) {
      final d = _haversineKm(lat, lng, p['lat'] as double, p['lng'] as double);
      if (d < minDistance) {
        minDistance = d;
        closest = p;
      }
    }

    if (minDistance <= 2.5) {
      return 'Near ${closest['name']}, ${closest['full']}';
    } else if (minDistance <= 15.0) {
      return '${closest['area']}, Tirunelveli - 627005';
    }
    return 'Melapalayam, Tirunelveli - 627005';
  }

  // ─── Distance & Slab Helpers (Matching Backend distanceFeeHelper.js) ───────

  static final Map<String, double> _osrmCache = {};

  /// Queries OSRM public routing API for real road distance (km), falling back to Haversine * 1.25.
  static Future<double> fetchOsrmRoadDistanceKm(double lat1, double lng1, double lat2, double lng2) async {
    final fallback = calculateRoadDistanceKm(lat1, lng1, lat2, lng2);
    if (fallback < 0.05) return fallback;
    final key = '${lat1.toStringAsFixed(4)},${lng1.toStringAsFixed(4)}_${lat2.toStringAsFixed(4)},${lng2.toStringAsFixed(4)}';
    if (_osrmCache.containsKey(key)) return _osrmCache[key]!;

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${lng1.toStringAsFixed(6)},${lat1.toStringAsFixed(6)};'
        '${lng2.toStringAsFixed(6)},${lat2.toStringAsFixed(6)}?overview=false',
      );
      final res = await http.get(uri, headers: {'User-Agent': _userAgent}).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final meters = data?['routes']?[0]?['distance'];
        if (meters is num && meters > 0) {
          final km = ((meters.toDouble() / 1000.0) * 100).round() / 100.0;
          _osrmCache[key] = km;
          return km;
        }
      }
    } catch (_) {}
    return fallback;
  }

  /// Road-adjusted distance (1.25x Haversine), rounded to 2 decimal places.
  static double calculateRoadDistanceKm(double lat1, double lng1, double lat2, double lng2) {
    final straight = _haversineKm(lat1, lng1, lat2, lng2);
    final road = straight * 1.25;
    return (road * 100).round() / 100.0;
  }

  /// Returns base delivery fee for distance slabs, or null if > 10.00 km (unserviceable).
  static int? resolveDeliveryFeeForDistance(double distanceKm) {
    final d = (distanceKm * 100).round() / 100.0;
    if (d > 10.0) return null;
    if (d <= 3.0) return 24;
    if (d <= 6.0) return 34;
    return 44;
  }

  /// Resolves fixed zone base delivery fee (₹24 / ₹34 / ₹44) by area name, or null if unknown.
  static int? resolveZoneFeeByAddress(String addressText) {
    final txt = addressText.toLowerCase().replaceAll(RegExp(r'[-_]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (txt.isEmpty) return null;
    const zone3 = [
      'ngo a colony', 'ngo b colony', 'palaya pettai', 'palayapettai',
      'town pettai', 'pettai', 'reddiyarpatti', 'reddiarpatti',
      'gandhi nagar', 'gandhinagar', 'samathana puram', 'samathanapuram',
      'xaviers college', 'xavier college', 'st xavier', 'anna stadium', 'anna statium',
      'high ground', 'highground', 'court', 'tharuvai', 'araikulam',
      'udaiyarppati', 'udaiyarpatti', 'thachanallur', 'ktc nagar', 'maharaja nagar',
    ];
    const zone1 = [
      'melapalayam', 'kurichi', 'kuruchi', 'melanatham', 'karungulam',
      'hameempuram', 'hammepuram', 'raja nagar', 'rajanagar',
      'reliance petrol', 'petrol bunk',
      'gulavanikapuram', 'kulavanigarpuram', 'veeramanikapuram', 'veeramanickapuram',
      'santhai roundana', 'sandhai roundana', 'sivarajapuram', 'al ameen nagar',
    ];
    const zone2 = [
      'new bus stand', 'new bustand', 'bustand', 'junction', 'railway station', 'nellai jn',
      'kurukkuthurai', 'kurukudurai', 'kurukuthurai', 'palayamkottai', 'palai',
      'palayamkottai railway gate', 'railway gate', 'murugankurichi', 'shanthi nagar', 'rahmath nagar',
      'tirunelveli town', 'town', 'vannarpettai', 'vannar pettai', 'vannarpet',
      'kokkirakulam', 'perumalpuram', 'perumal puram', 'takkalmalpuram', 'thakkalmalpuram',
      'ngo colony', 'xavier colony', 'xevier colony', 'kunnathur', 'munnerpalam', 'munneerpallam',
    ];
    if (zone3.any((k) => txt.contains(k))) return 44;
    if (zone1.any((k) => txt.contains(k))) return 24;
    if (zone2.any((k) => txt.contains(k))) return 34;
    return null;
  }

  static double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.pow(math.sin(dLng / 2), 2) * math.cos(_toRad(lat1)) * math.cos(_toRad(lat2));
    final c = 2 * math.asin(math.sqrt(a));
    return r * c;
  }

  static double _toRad(double deg) => deg * math.pi / 180;
}
