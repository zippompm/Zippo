// Melapalayam North / Hub reference coordinates (aligned with 3.3 km Kurukkuthurai route)
const MELAPALAYAM_HUB_COORDS = {
  lat: 8.7115,
  lng: 77.7025,
};

const DEFAULT_MAX_SERVICE_RADIUS_KM = 10;

const DEFAULT_DISTANCE_SLABS = [
  { maxKm: 3, fee: 24 },
  { maxKm: 6, fee: 34 },
  { maxKm: 10, fee: 44 },
];

const ZONE_1_KEYWORDS = [
  'melapalayam', 'kurichi', 'kuruchi', 'melanatham', 'karungulam',
  'hameempuram', 'hammepuram', 'raja nagar', 'rajanagar',
  'reliance petrol', 'petrol bunk',
];

const ZONE_3_KEYWORDS = [
  'ngo a colony', 'ngo b colony', 'palaya pettai', 'palayapettai',
  'town pettai', 'town-pettai', 'pettai', 'reddiyarpatti', 'reddiarpatti',
  'gandhi nagar', 'gandhinagar', 'samathana puram', 'samathanapuram',
  'xaviers college', 'xavier college', 'st xavier', 'anna stadium', 'anna statium',
  'high ground', 'highground', 'court', 'tharuvai', 'araikulam',
  'udaiyarppati', 'udaiyarpatti', 'thachanallur',
];

const ZONE_2_KEYWORDS = [
  'new bus stand', 'new bustand', 'bustand', 'junction', 'railway station', 'nellai jn',
  'kurukkuthurai', 'kurukudurai', 'kurukuthurai', 'palayamkottai', 'palai',
  'tirunelveli town', 'town', 'vannarpettai', 'vannar pettai', 'vannarpet',
  'kokkirakulam', 'perumalpuram', 'perumal puram', 'takkalmalpuram', 'thakkalmalpuram',
  'ngo colony', 'xavier colony', 'xevier colony', 'kunnathur', 'munnerpalam', 'munneerpallam',
];

function resolveZoneFeeByAddress(addressText) {
  const txt = String(addressText || '').toLowerCase().replace(/[-_]/g, ' ').replace(/\s+/g, ' ').trim();
  if (!txt) return null;
  if (ZONE_3_KEYWORDS.some((k) => txt.includes(k))) return 44;
  if (ZONE_1_KEYWORDS.some((k) => txt.includes(k))) return 24;
  if (ZONE_2_KEYWORDS.some((k) => txt.includes(k))) return 34;
  return null;
}

function toRad(deg) {
  return (deg * Math.PI) / 180;
}

/**
 * Haversine straight-line distance in km * 1.25 road factor, rounded to 2 decimals.
 */
function calculateDistanceKm(lat1, lng1, lat2, lng2) {
  const nLat1 = Number(lat1);
  const nLng1 = Number(lng1);
  const nLat2 = Number(lat2);
  const nLng2 = Number(lng2);

  if (
    !Number.isFinite(nLat1) ||
    !Number.isFinite(nLng1) ||
    !Number.isFinite(nLat2) ||
    !Number.isFinite(nLng2)
  ) {
    return null;
  }

  const R = 6371.0;
  const dLat = toRad(nLat2 - nLat1);
  const dLng = toRad(nLng2 - nLng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(nLat1)) *
      Math.cos(toRad(nLat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  const c = 2 * Math.asin(Math.min(1, Math.sqrt(a)));
  const straightKm = R * c;
  const roadKm = straightKm * 1.25;
  return Math.round(roadKm * 100) / 100;
}

/**
 * Queries OSRM public routing API for real road distance (km) with 3s timeout,
 * falling back cleanly to Haversine * 1.25 if offline/unreachable.
 */
async function getRoadDistanceKm(lat1, lng1, lat2, lng2) {
  const fallback = calculateDistanceKm(lat1, lng1, lat2, lng2);
  if (fallback === null) return null;
  if (fallback < 0.05) return fallback;

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 3000);
    const url = `https://router.project-osrm.org/route/v1/driving/${Number(lng1)},${Number(lat1)};${Number(lng2)},${Number(lat2)}?overview=false`;
    const res = await fetch(url, { signal: controller.signal });
    clearTimeout(timer);
    if (res.ok) {
      const data = await res.json();
      const meters = data?.routes?.[0]?.distance;
      if (typeof meters === 'number' && Number.isFinite(meters) && meters > 0) {
        return Math.round((meters / 1000) * 100) / 100;
      }
    }
  } catch (_) {}

  return fallback;
}

/**
 * Resolves exact delivery fee slab for a given distance (km).
 * Boundary values:
 *  0–3.00 km -> ₹24
 *  3.01–5.00 km -> ₹34
 *  5.01–7.00 km -> ₹44
 *  7.01–10.00 km -> ₹55
 *  > 10.00 km -> serviceable: false
 */
function calculateDeliveryFeeForDistance(distanceKm, slabs = DEFAULT_DISTANCE_SLABS, maxRadiusKm = DEFAULT_MAX_SERVICE_RADIUS_KM) {
  const dist = Math.round(Math.max(0, Number(distanceKm) || 0) * 100) / 100;
  const maxKm = Number(maxRadiusKm) > 0 ? Number(maxRadiusKm) : DEFAULT_MAX_SERVICE_RADIUS_KM;

  if (dist > maxKm) {
    return {
      serviceable: false,
      distanceKm: dist,
      fee: null,
      maxRadiusKm: maxKm,
      message: `Delivery unavailable: location is ${dist.toFixed(2)} km away (maximum supported radius is ${maxKm} km from Melapalayam).`,
    };
  }

  const sortedSlabs = (Array.isArray(slabs) && slabs.length ? slabs : DEFAULT_DISTANCE_SLABS)
    .slice()
    .sort((a, b) => Number(a.maxKm) - Number(b.maxKm));

  for (const slab of sortedSlabs) {
    if (dist <= Number(slab.maxKm)) {
      return {
        serviceable: true,
        distanceKm: dist,
        fee: Number(slab.fee),
        maxRadiusKm: maxKm,
      };
    }
  }

  return {
    serviceable: false,
    distanceKm: dist,
    fee: null,
    maxRadiusKm: maxKm,
    message: `Delivery unavailable beyond ${maxKm} km.`,
  };
}

module.exports = {
  MELAPALAYAM_HUB_COORDS,
  DEFAULT_MAX_SERVICE_RADIUS_KM,
  DEFAULT_DISTANCE_SLABS,
  calculateDistanceKm,
  getRoadDistanceKm,
  calculateDeliveryFeeForDistance,
  resolveZoneFeeByAddress,
};
