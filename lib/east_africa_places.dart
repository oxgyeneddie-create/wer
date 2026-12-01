import 'dart:math' as math;

// ─────────────────────────────────────────────────────────────
// EAST AFRICA PLACES — used by the registration "based now" step
// and by "Artists near you".
// Coordinates are rough town centres. They are only used to match
// an artist to a town; they are never shown to anyone.
// ─────────────────────────────────────────────────────────────
class WerPlace {
  final String name;
  final String district;
  final String country;
  final double? lat;
  final double? lng;
  const WerPlace(this.name, this.district, this.country, [this.lat, this.lng]);

  String get key => '$name|$country';

  /// e.g. "Masaka, Uganda" or "Ntinda, Kampala, Uganda"
  String get label => (district.isEmpty || district == name)
      ? '$name, $country'
      : '$name, $district, $country';
}

const List<WerPlace> kWerPlaces = [
  // ── Uganda ──────────────────────────────────────────────
  WerPlace('Kampala', 'Kampala', 'Uganda', 0.3476, 32.5825),
  WerPlace('Ntinda', 'Kampala', 'Uganda', 0.3600, 32.6170),
  WerPlace('Nakawa', 'Kampala', 'Uganda', 0.3330, 32.6150),
  WerPlace('Kawempe', 'Kampala', 'Uganda', 0.3800, 32.5600),
  WerPlace('Rubaga', 'Kampala', 'Uganda', 0.3000, 32.5550),
  WerPlace('Makindye', 'Kampala', 'Uganda', 0.2600, 32.6000),
  WerPlace('Entebbe', 'Wakiso', 'Uganda', 0.0512, 32.4637),
  WerPlace('Wakiso', 'Wakiso', 'Uganda', 0.4000, 32.4594),
  WerPlace('Nansana', 'Wakiso', 'Uganda', 0.3640, 32.5287),
  WerPlace('Kira', 'Wakiso', 'Uganda', 0.3978, 32.6417),
  WerPlace('Mukono', 'Mukono', 'Uganda', 0.3533, 32.7554),
  WerPlace('Lugazi', 'Buikwe', 'Uganda', 0.3764, 32.9228),
  WerPlace('Njeru', 'Buikwe', 'Uganda', 0.4167, 33.1833),
  WerPlace('Jinja', 'Jinja', 'Uganda', 0.4244, 33.2041),
  WerPlace('Iganga', 'Iganga', 'Uganda', 0.6092, 33.4686),
  WerPlace('Kamuli', 'Kamuli', 'Uganda', 0.9472, 33.1228),
  WerPlace('Bugiri', 'Bugiri', 'Uganda', 0.5714, 33.7500),
  WerPlace('Busia', 'Busia', 'Uganda', 0.4608, 34.0908),
  WerPlace('Tororo', 'Tororo', 'Uganda', 0.6928, 34.1810),
  WerPlace('Mbale', 'Mbale', 'Uganda', 1.0821, 34.1751),
  WerPlace('Pallisa', 'Pallisa', 'Uganda', 1.1450, 33.7099),
  WerPlace('Kumi', 'Kumi', 'Uganda', 1.4600, 33.9400),
  WerPlace('Soroti', 'Soroti', 'Uganda', 1.7150, 33.6111),
  WerPlace('Moroto', 'Moroto', 'Uganda', 2.5340, 34.6666),
  WerPlace('Lira', 'Lira', 'Uganda', 2.2499, 32.8998),
  WerPlace('Apac', 'Apac', 'Uganda', 1.9833, 32.5333),
  WerPlace('Gulu', 'Gulu', 'Uganda', 2.7746, 32.2990),
  WerPlace('Kitgum', 'Kitgum', 'Uganda', 3.2783, 32.8867),
  WerPlace('Arua', 'Arua', 'Uganda', 3.0200, 30.9110),
  WerPlace('Nebbi', 'Nebbi', 'Uganda', 2.4778, 31.0889),
  WerPlace('Adjumani', 'Adjumani', 'Uganda', 3.3833, 31.7833),
  WerPlace('Moyo', 'Moyo', 'Uganda', 3.6500, 31.7167),
  WerPlace('Luweero', 'Luweero', 'Uganda', 0.8500, 32.4833),
  WerPlace('Kayunga', 'Kayunga', 'Uganda', 0.7000, 32.9000),
  WerPlace('Masindi', 'Masindi', 'Uganda', 1.6744, 31.7150),
  WerPlace('Hoima', 'Hoima', 'Uganda', 1.4331, 31.3524),
  WerPlace('Mityana', 'Mityana', 'Uganda', 0.4167, 32.0333),
  WerPlace('Mubende', 'Mubende', 'Uganda', 0.5833, 31.3667),
  WerPlace('Mpigi', 'Mpigi', 'Uganda', 0.2267, 32.3133),
  WerPlace('Masaka', 'Masaka', 'Uganda', -0.3136, 31.7409),
  WerPlace('Kyotera', 'Kyotera', 'Uganda', -0.6333, 31.5167),
  WerPlace('Rakai', 'Rakai', 'Uganda', -0.7167, 31.4000),
  WerPlace('Lyantonde', 'Lyantonde', 'Uganda', -0.4000, 31.1667),
  WerPlace('Mbarara', 'Mbarara', 'Uganda', -0.6072, 30.6545),
  WerPlace('Bushenyi', 'Bushenyi', 'Uganda', -0.5333, 30.1833),
  WerPlace('Ntungamo', 'Ntungamo', 'Uganda', -0.8794, 30.2653),
  WerPlace('Rukungiri', 'Rukungiri', 'Uganda', -0.8333, 29.9333),
  WerPlace('Kabale', 'Kabale', 'Uganda', -1.2490, 29.9899),
  WerPlace('Kisoro', 'Kisoro', 'Uganda', -1.2850, 29.6850),
  WerPlace('Kasese', 'Kasese', 'Uganda', 0.1833, 30.0833),
  WerPlace('Fort Portal', 'Kabarole', 'Uganda', 0.6710, 30.2750),

  // ── Kenya ───────────────────────────────────────────────
  WerPlace('Nairobi', 'Nairobi', 'Kenya', -1.2864, 36.8172),
  WerPlace('Mombasa', 'Mombasa', 'Kenya', -4.0435, 39.6682),
  WerPlace('Kisumu', 'Kisumu', 'Kenya', -0.0917, 34.7680),
  WerPlace('Nakuru', 'Nakuru', 'Kenya', -0.3031, 36.0800),
  WerPlace('Eldoret', 'Uasin Gishu', 'Kenya', 0.5143, 35.2698),

  // ── Tanzania ────────────────────────────────────────────
  WerPlace('Dar es Salaam', 'Dar es Salaam', 'Tanzania', -6.7924, 39.2083),
  WerPlace('Dodoma', 'Dodoma', 'Tanzania', -6.1630, 35.7516),
  WerPlace('Arusha', 'Arusha', 'Tanzania', -3.3869, 36.6830),
  WerPlace('Mwanza', 'Mwanza', 'Tanzania', -2.5164, 32.9175),

  // ── Rwanda / Burundi ────────────────────────────────────
  WerPlace('Kigali', 'Kigali', 'Rwanda', -1.9441, 30.0619),
  WerPlace('Bujumbura', 'Bujumbura', 'Burundi', -3.3614, 29.3599),

  // ── South Sudan / Ethiopia / Somalia ────────────────────
  WerPlace('Juba', 'Central Equatoria', 'South Sudan', 4.8594, 31.5713),
  WerPlace('Addis Ababa', 'Addis Ababa', 'Ethiopia', 9.0300, 38.7400),
  WerPlace('Mogadishu', 'Banadir', 'Somalia', 2.0469, 45.3182),

  // ── DR Congo ────────────────────────────────────────────
  WerPlace('Goma', 'North Kivu', 'DR Congo', -1.6585, 29.2205),
  WerPlace('Kinshasa', 'Kinshasa', 'DR Congo', -4.4419, 15.2663),
];

/// Search by town, district or country (case ignored).
List<WerPlace> searchPlaces(String query, {int limit = 25}) {
  final q = query.trim().toLowerCase();
  final list = q.isEmpty
      ? kWerPlaces
      : kWerPlaces.where((p) {
          return p.name.toLowerCase().contains(q) ||
              p.district.toLowerCase().contains(q) ||
              p.country.toLowerCase().contains(q);
        }).toList();
  return list.take(limit).toList();
}

double _rad(double d) => d * math.pi / 180.0;

double _km(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// The closest listed town within [maxKm], or null if none is close.
WerPlace? nearestPlace(double lat, double lng, {double maxKm = 80}) {
  WerPlace? best;
  double bestKm = maxKm;
  for (final p in kWerPlaces) {
    if (p.lat == null || p.lng == null) continue;
    final d = _km(lat, lng, p.lat!, p.lng!);
    if (d < bestKm) {
      bestKm = d;
      best = p;
    }
  }
  return best;
}