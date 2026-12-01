const Order = require('../models/Order');
const StoreOrder = require('../models/StoreOrder');
const Rider = require('../models/Rider');
const AppSettings = require('../models/AppSettings');

const V1_ACTIVE_STATUSES = ['RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY'];
const V2_ACTIVE_STATUSES = ['ASSIGNED', 'PICKED_UP'];

/**
 * Returns the configured max active orders per rider (default 3).
 */
async function getMaxActiveOrdersPerRider() {
  try {
    const settings = await AppSettings.getGlobal();
    const limit = Number(settings.maxActiveOrdersPerRider);
    return Number.isFinite(limit) && limit >= 1 ? limit : 3;
  } catch (_) {
    return 3;
  }
}

/**
 * Counts active orders across both V1 (Order) and V2 (StoreOrder) for a rider.
 */
async function getRiderActiveOrderCount(riderId) {
  if (!riderId) return 0;
  const [v1Count, v2Count] = await Promise.all([
    Order.countDocuments({
      assignedRider: riderId,
      status: { $in: V1_ACTIVE_STATUSES },
    }),
    StoreOrder.countDocuments({
      'rider.riderId': riderId,
      status: { $in: V2_ACTIVE_STATUSES },
    }),
  ]);
  return v1Count + v2Count;
}

/**
 * Returns a map of riderId -> activeOrderCount for all currently active riders.
 */
async function getAllRidersActiveOrderCounts() {
  const [v1Agg, v2Agg] = await Promise.all([
    Order.aggregate([
      { $match: { assignedRider: { $ne: null }, status: { $in: V1_ACTIVE_STATUSES } } },
      { $group: { _id: '$assignedRider', count: { $sum: 1 } } },
    ]),
    StoreOrder.aggregate([
      { $match: { 'rider.riderId': { $ne: null }, status: { $in: V2_ACTIVE_STATUSES } } },
      { $group: { _id: '$rider.riderId', count: { $sum: 1 } } },
    ]),
  ]);

  const counts = {};
  for (const row of v1Agg) {
    if (row._id) counts[row._id.toString()] = (counts[row._id.toString()] || 0) + row.count;
  }
  for (const row of v2Agg) {
    if (row._id) counts[row._id.toString()] = (counts[row._id.toString()] || 0) + row.count;
  }
  return counts;
}

/**
 * Checks whether at least one online, non-stopped rider has remaining capacity.
 */
async function findEligibleAvailableRiders() {
  const [onlineRiders, activeCounts, maxCap] = await Promise.all([
    Rider.find({ isOnline: true, isTemporarilyStopped: { $ne: true } }).lean(),
    getAllRidersActiveOrderCounts(),
    getMaxActiveOrdersPerRider(),
  ]);

  const eligible = onlineRiders.filter((r) => {
    const active = activeCounts[r._id.toString()] || 0;
    return active < maxCap;
  });

  return { eligible, maxCap, onlineCount: onlineRiders.length };
}

module.exports = {
  V1_ACTIVE_STATUSES,
  V2_ACTIVE_STATUSES,
  getMaxActiveOrdersPerRider,
  getRiderActiveOrderCount,
  getAllRidersActiveOrderCounts,
  findEligibleAvailableRiders,
};
