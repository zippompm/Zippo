const Order = require('../models/Order');
const Rider = require('../models/Rider');
const Feedback = require('../models/Feedback');
const StoreOrder = require('../models/StoreOrder');
const StoreShop = require('../models/StoreShop');
const AppSettings = require('../models/AppSettings');
const cacheManager = require('../utils/cacheManager');
const { calculateUserPrice } = require('../utils/pricingHelper');
const { signAdminToken, getAdminPassword } = require('../utils/adminAuth');
const { buildOrderTracking } = require('../utils/orderTrackingHelper');
const {
  V1_ACTIVE_STATUSES,
  V2_ACTIVE_STATUSES,
  getMaxActiveOrdersPerRider,
  getAllRidersActiveOrderCounts,
} = require('../utils/riderCapacityHelper');

const ADMIN_PASSWORD = getAdminPassword();

// 1. Admin Authentication
exports.loginAdmin = async (req, res) => {
  try {
    const { password } = req.body;

    if (!password) {
      return res.status(400).json({ success: false, message: 'Admin password is required' });
    }

    if (password.trim() !== ADMIN_PASSWORD) {
      return res.status(401).json({ success: false, message: 'Incorrect admin password' });
    }

    const token = signAdminToken({ role: 'SUPER_ADMIN' });
    return res.status(200).json({
      success: true,
      message: 'Admin authenticated successfully',
      token,
      admin: {
        role: 'SUPER_ADMIN',
        title: 'ZIPPO Head Administrator',
      },
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 2. Admin Dashboard High-Level Metrics
exports.getDashboardStats = async (req, res) => {
  try {
    const now = new Date();
    const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate());

    const [
      totalOrders,
      liveOrdersCount,
      deliveredOrdersCount,
      cancelledOrdersCount,
      totalRiders,
      onlineRidersCount,
      todayOrdersCount,
      todayDeliveredCount,
      revenueResult,
      todayRevenueResult,
      paymentSplitResult,
      todayPaymentSplitResult,
      riders,
    ] = await Promise.all([
      Order.countDocuments({}),
      Order.countDocuments({
        status: { $in: ['ORDER_PLACED', 'RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY'] },
      }),
      Order.countDocuments({ status: 'DELIVERED' }),
      Order.countDocuments({ status: 'CANCELLED' }),
      Rider.countDocuments({}),
      Rider.countDocuments({ isOnline: true }),
      Order.countDocuments({ createdAt: { $gte: startOfToday } }),
      Order.countDocuments({ status: 'DELIVERED', updatedAt: { $gte: startOfToday } }),
      Order.aggregate([
        { $match: { status: 'DELIVERED' } },
        { $group: { _id: null, totalFare: { $sum: '$fare' } } },
      ]),
      Order.aggregate([
        { $match: { status: 'DELIVERED', updatedAt: { $gte: startOfToday } } },
        { $group: { _id: null, totalFare: { $sum: '$fare' } } },
      ]),
      Order.aggregate([
        { $match: { status: 'DELIVERED' } },
        { $group: { _id: '$paymentMode', total: { $sum: '$fare' }, count: { $sum: 1 } } },
      ]),
      Order.aggregate([
        { $match: { status: 'DELIVERED', updatedAt: { $gte: startOfToday } } },
        { $group: { _id: '$paymentMode', total: { $sum: '$fare' }, count: { $sum: 1 } } },
      ]),
      Rider.find({}).sort({ isOnline: -1, totalDeliveries: -1 }).lean(),
    ]);

    const totalRevenue = revenueResult.length > 0 ? revenueResult[0].totalFare : 0;
    const todayRevenue = todayRevenueResult.length > 0 ? todayRevenueResult[0].totalFare : 0;

    let cashRevenue = 0;
    let upiRevenue = 0;
    for (const split of paymentSplitResult) {
      if ((split._id || '').toUpperCase() === 'UPI') {
        upiRevenue += split.total;
      } else {
        cashRevenue += split.total;
      }
    }

    let todayCashRevenue = 0;
    let todayUpiRevenue = 0;
    for (const split of todayPaymentSplitResult) {
      if ((split._id || '').toUpperCase() === 'UPI') {
        todayUpiRevenue += split.total;
      } else {
        todayCashRevenue += split.total;
      }
    }

    // Attach active trips & capacity info to each rider across both V1 & V2
    const [activeV1Orders, activeV2Orders, maxCap] = await Promise.all([
      Order.find({
        status: { $in: V1_ACTIVE_STATUSES },
        assignedRider: { $ne: null },
      }).lean(),
      StoreOrder.find({
        status: { $in: V2_ACTIVE_STATUSES },
        'rider.riderId': { $ne: null },
      }).lean(),
      getMaxActiveOrdersPerRider(),
    ]);

    const riderActiveTripsMap = {};
    for (const ord of activeV1Orders) {
      const rKey = ord.assignedRider?.toString();
      if (!rKey) continue;
      riderActiveTripsMap[rKey] = riderActiveTripsMap[rKey] || [];
      riderActiveTripsMap[rKey].push({
        source: 'ERRAND',
        orderId: ord._id,
        orderNumber: ord.orderNumber,
        status: ord.status,
        customerName: ord.customerName,
        dropAddress: ord.dropAddress,
        fare: ord.fare,
      });
    }
    for (const so of activeV2Orders) {
      const rKey = so.rider?.riderId?.toString();
      if (!rKey) continue;
      riderActiveTripsMap[rKey] = riderActiveTripsMap[rKey] || [];
      riderActiveTripsMap[rKey].push({
        source: 'STORE',
        orderId: so._id,
        orderNumber: so.orderNumber,
        status: so.status,
        customerName: so.customer?.name || '',
        dropAddress: so.customer?.address || '',
        fare: so.pricing?.grandTotal || 0,
      });
    }

    const enhancedRiders = riders.map((r) => {
      const trips = riderActiveTripsMap[r._id.toString()] || [];
      return {
        ...r,
        activeTrip: trips[0] || null,
        activeTrips: trips,
        activeOrdersCount: trips.length,
        maxActiveOrdersPerRider: maxCap,
        remainingCapacity: Math.max(0, maxCap - trips.length),
      };
    });

    // Customer Post-Order Feedback Metrics
    const recentFeedbacks = await Feedback.find({}).sort({ createdAt: -1 }).limit(10).lean();
    const feedbackTotal = await Feedback.countDocuments({});
    let averageRating = 5.0;
    if (feedbackTotal > 0) {
      const avgResult = await Feedback.aggregate([
        { $group: { _id: null, avgRating: { $avg: '$rating' } } }
      ]);
      if (avgResult.length > 0 && avgResult[0].avgRating) {
        averageRating = parseFloat(avgResult[0].avgRating.toFixed(1));
      }
    }

    return res.status(200).json({
      success: true,
      stats: {
        totalOrders,
        liveOrdersCount,
        deliveredOrdersCount,
        cancelledOrdersCount,
        totalRiders,
        onlineRidersCount,
        totalRevenue,
        cashRevenue,
        upiRevenue,
        todayOrdersCount,
        todayDeliveredCount,
        todayRevenue,
        todayCashRevenue,
        todayUpiRevenue,
        feedbackTotal,
        averageRating,
      },
      riders: enhancedRiders,
      feedbacks: recentFeedbacks,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 3. Admin Live Orders View (Unified V1 + V2 ongoing orders with full timestamps & delay flag)
exports.getLiveOrders = async (req, res) => {
  try {
    const [v1Orders, v2Orders] = await Promise.all([
      Order.find({
        status: { $in: ['ORDER_PLACED', 'RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY'] },
      })
        .populate('assignedRider', 'name phone isOnline totalDeliveries')
        .sort({ createdAt: -1 })
        .lean(),
      StoreOrder.find({
        status: { $in: ['PLACED', 'ASSIGNED', 'PICKED_UP'] },
      })
        .sort({ createdAt: -1 })
        .lean(),
    ]);

    const nowMs = Date.now();
    const DELAY_THRESHOLD_MS = 35 * 60 * 1000;

    const unifiedV1 = v1Orders.map((o) => {
      const placed = o.placedAt || o.createdAt;
      return {
        ...o,
        source: 'ERRAND',
        orderTypeLabel: o.orderType === 'BUY_FOR_ME' ? 'Buy for Me' : 'Pick and Deliver',
        placedAt: placed,
        isDelayed: placed ? (nowMs - new Date(placed).getTime()) > DELAY_THRESHOLD_MS : false,
      };
    });

    const unifiedV2 = v2Orders.map((so) => {
      const placed = so.placedAt || so.createdAt;
      return {
        ...so,
        source: 'STORE',
        orderTypeLabel: 'Buy for Me (Store)',
        customerName: so.customer?.name || '',
        customerPhone: so.customer?.phone || '',
        dropAddress: so.customer?.address || '',
        assignedRider: so.rider?.riderId ? { _id: so.rider.riderId, name: so.rider.name, phone: so.rider.phone } : null,
        assignedAt: so.rider?.assignedAt || null,
        placedAt: placed,
        isDelayed: placed ? (nowMs - new Date(placed).getTime()) > DELAY_THRESHOLD_MS : false,
      };
    });

    const combined = [...unifiedV1, ...unifiedV2].sort(
      (a, b) => new Date(b.createdAt) - new Date(a.createdAt)
    );

    return res.status(200).json({
      success: true,
      count: combined.length,
      orders: combined,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 4. Admin Rider History (Delivered & Cancelled closed orders with date/month filtering & collection analytics)
exports.getRiderHistory = async (req, res) => {
  try {
    const { riderId, status, timeRange, month, year } = req.query;

    const filter = {
      status: { $in: ['DELIVERED', 'CANCELLED'] },
    };

    if (riderId && riderId !== 'all') {
      filter.assignedRider = riderId;
    }

    if (status && status !== 'all') {
      filter.status = status;
    }

    const now = new Date();

    // Specific Month & Year filter (e.g. Month = 10, Year = 2026)
    if (month && year) {
      const m = parseInt(month, 10) - 1; // 0-indexed month
      const y = parseInt(year, 10);
      const startOfMonth = new Date(y, m, 1);
      const endOfMonth = new Date(y, m + 1, 0, 23, 59, 59, 999);
      filter.createdAt = { $gte: startOfMonth, $lte: endOfMonth };
    } else if (timeRange === 'today') {
      const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate());
      filter.createdAt = { $gte: startOfToday };
    } else if (timeRange === 'yesterday') {
      const startOfYesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
      const endOfYesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 0, 0, 0, -1);
      filter.createdAt = { $gte: startOfYesterday, $lte: endOfYesterday };
    } else if (timeRange === 'week') {
      const startOfWeek = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
      filter.createdAt = { $gte: startOfWeek };
    } else if (timeRange === 'month') {
      const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
      filter.createdAt = { $gte: startOfMonth };
    }

    const historyOrders = await Order.find(filter)
      .populate('assignedRider', 'name phone')
      .sort({ updatedAt: -1, createdAt: -1 });

    let totalRevenue = 0;
    let cashCollection = 0;
    let upiCollection = 0;
    let deliveredCount = 0;
    let cancelledCount = 0;

    for (const o of historyOrders) {
      if (o.status === 'DELIVERED') {
        deliveredCount++;
        totalRevenue += o.fare || 0;
        if ((o.paymentMode || '').toUpperCase() === 'UPI') {
          upiCollection += o.fare || 0;
        } else {
          cashCollection += o.fare || 0;
        }
      } else if (o.status === 'CANCELLED') {
        cancelledCount++;
      }
    }

    return res.status(200).json({
      success: true,
      count: historyOrders.length,
      orders: historyOrders,
      summary: {
        totalOrders: historyOrders.length,
        deliveredCount,
        cancelledCount,
        totalRevenue,
        cashCollection,
        upiCollection,
      },
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 5. Admin List of All Riders (including active order counts & remaining capacity)
exports.getAllRiders = async (req, res) => {
  try {
    const [riders, activeCounts, maxCap] = await Promise.all([
      Rider.find({}).sort({ isOnline: -1, totalDeliveries: -1 }).lean(),
      getAllRidersActiveOrderCounts(),
      getMaxActiveOrdersPerRider(),
    ]);
    const enhanced = riders.map((r) => {
      const activeOrdersCount = activeCounts[r._id.toString()] || 0;
      return {
        ...r,
        activeOrdersCount,
        maxActiveOrdersPerRider: maxCap,
        remainingCapacity: Math.max(0, maxCap - activeOrdersCount),
      };
    });
    return res.status(200).json({ success: true, riders: enhanced, maxActiveOrdersPerRider: maxCap });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 6. Admin Customer Feedback Records with Full Details
exports.getFeedbacks = async (req, res) => {
  try {
    const feedbacks = await Feedback.find({}).sort({ createdAt: -1 }).limit(100).lean();
    return res.status(200).json({
      success: true,
      count: feedbacks.length,
      feedbacks,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// Helper to parse YYYY-MM-DD in IST (+05:30)
function parseIstDateRange(startStr, endStr) {
  let start = null;
  let end = null;
  if (startStr) {
    start = new Date(`${startStr}T00:00:00.000+05:30`);
  }
  if (endStr) {
    end = new Date(`${endStr}T23:59:59.999+05:30`);
  } else if (startStr) {
    end = new Date(`${startStr}T23:59:59.999+05:30`);
  }
  return { start, end };
}

// 7. Laptop Web Dashboard Full Analytics & Live Monitoring
exports.getAdminAnalytics = async (req, res) => {
  try {
    const range = (req.query.range || 'all').toLowerCase();
    const { startDate: qStart, endDate: qEnd } = req.query;
    const cacheKey = `admin_analytics_${range}_${qStart || ''}_${qEnd || ''}`;
    const cached = cacheManager.get(cacheKey);
    if (cached) {
      res.set('X-Cache', 'HIT');
      return res.status(200).json(cached);
    }
    const now = new Date();
    let startDate = null;
    let endDate = null;

    if (qStart || qEnd) {
      const parsed = parseIstDateRange(qStart, qEnd);
      startDate = parsed.start;
      endDate = parsed.end;
    } else if (range === 'today') {
      const istNow = new Date(now.getTime() + 330 * 60 * 1000);
      const ymd = istNow.toISOString().slice(0, 10);
      const parsed = parseIstDateRange(ymd, ymd);
      startDate = parsed.start;
      endDate = parsed.end;
    } else if (range === '7d') {
      startDate = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
    } else if (range === '30d') {
      startDate = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);
    }

    const dateQuery = {};
    if (startDate || endDate) {
      dateQuery.createdAt = {};
      if (startDate) dateQuery.createdAt.$gte = startDate;
      if (endDate) dateQuery.createdAt.$lte = endDate;
    }

    // Auto-expire 1-month shop subscriptions before loading analytics
    await StoreShop.updateMany(
      {
        subscriptionPlan: { $in: ['STANDARD', 'TOP_PRIORITY', 'ANALYTICS', 'VIP'] },
        subscriptionExpiresAt: { $ne: null, $lte: new Date() },
      },
      {
        $set: {
          subscriptionPlan: 'NONE',
          priority: 999,
          subscriptionStartDate: null,
          subscriptionExpiresAt: null,
          offerPushQuota: 0,
          offerPushUsed: 0,
        },
      }
    ).catch(() => {});

    const [shops, storeOrders, legacyOrders, riders] = await Promise.all([
      StoreShop.find({}).select('shopId name category area openTime closeTime isManuallyClosed isDisabled priority subscriptionPlan subscriptionStartDate subscriptionExpiresAt offerPushQuota offerPushUsed').lean(),
      StoreOrder.find(dateQuery).sort({ createdAt: -1 }).lean(),
      Order.find(dateQuery).populate('assignedRider', 'name phone isOnline').sort({ createdAt: -1 }).lean(),
      Rider.find({}).select('name phone password isOnline isTemporarilyStopped totalDeliveries todayOrders totalEarnings').sort({ isOnline: -1, totalDeliveries: -1 }).lean(),
    ]);

    // Map shopId -> shop metadata
    const shopMetaMap = {};
    const shopPerfMap = {};
    for (const s of shops) {
      shopMetaMap[s.shopId] = s;
      shopPerfMap[s.shopId] = {
        shopId: s.shopId,
        shopName: s.name,
        category: s.category || 'Other',
        area: s.area || 'Melapalayam',
        isManuallyClosed: !!s.isManuallyClosed,
        isDisabled: !!s.isDisabled,
        priority: s.priority ?? 999,
        subscriptionPlan: s.subscriptionPlan || 'NONE',
        subscriptionExpiresAt: s.subscriptionExpiresAt || null,
        offerPushQuota: s.offerPushQuota || 0,
        offerPushUsed: s.offerPushUsed || 0,
        orderCount: 0,
        deliveredCount: 0,
        cancelledCount: 0,
        grossSales: 0,
        deliveryFees: 0,
      };
    }

    // Hourly buckets (IST +05:30)
    const hourlyCounts = Array.from({ length: 24 }, (_, h) => {
      const ampm = h >= 12 ? 'PM' : 'AM';
      const h12 = h % 12 === 0 ? 12 : h % 12;
      return { hour: h, label: `${h12} ${ampm}`, count: 0 };
    });

    const addHour = (dt) => {
      if (!dt) return;
      const d = new Date(dt);
      // Shift to IST (+330 mins) using UTC methods for consistency across servers
      const ist = new Date(d.getTime() + 330 * 60 * 1000);
      const hr = ist.getUTCHours();
      if (hourlyCounts[hr]) hourlyCounts[hr].count += 1;
    };

    const categoryMap = {};
    const addCategory = (cat) => {
      const key = cat || 'Other';
      categoryMap[key] = (categoryMap[key] || 0) + 1;
    };

    let liveOrdersCount = 0;
    let deliveredCount = 0;
    let cancelledCount = 0;
    const normalizedOrders = [];

    // Process V2 Store Orders
    for (const so of storeOrders) {
      addHour(so.createdAt);

      const isLive = ['PLACED', 'ASSIGNED', 'PICKED_UP'].includes(so.status);
      if (isLive) liveOrdersCount++;
      else if (so.status === 'DELIVERED') deliveredCount++;
      else if (so.status === 'CANCELLED') cancelledCount++;

      const meta = shopMetaMap[so.shopId];
      addCategory(meta ? meta.category : 'Store');

      if (!shopPerfMap[so.shopId]) {
        shopPerfMap[so.shopId] = {
          shopId: so.shopId,
          shopName: so.shopName || so.shopId,
          category: meta ? meta.category : 'Store',
          area: meta ? meta.area : 'Melapalayam',
          orderCount: 0,
          deliveredCount: 0,
          cancelledCount: 0,
          grossSales: 0,
          deliveryFees: 0,
        };
      }
      const sp = shopPerfMap[so.shopId];
      sp.orderCount += 1;
      if (so.status === 'DELIVERED') sp.deliveredCount += 1;
      if (so.status === 'CANCELLED') sp.cancelledCount += 1;
      if (so.status !== 'CANCELLED') {
        sp.grossSales += so.pricing?.grandTotal || 0;
        sp.deliveryFees += so.pricing?.totalDeliveryFee || 0;
      }

      const itemsSummary = (so.items || [])
        .slice(0, 3)
        .map((i) => {
          const w =
            i.weightKey && i.weightKey !== 'std'
              ? i.weightKey
              : i.unitLabel && i.unitLabel !== 'Standard'
                ? i.unitLabel
                : '';
          return `${i.qty}x ${i.name}${w ? ` (${w})` : ''}`;
        })
        .join(', ');

      normalizedOrders.push({
        id: so._id,
        orderNumber: so.orderNumber,
        source: 'STORE',
        shopId: so.shopId,
        shopName: so.shopName,
        category: meta ? meta.category : 'Store',
        customerName: so.customer?.name || 'Customer',
        customerPhone: so.customer?.phone || '',
        customerArea: so.customer?.area || '',
        customerLocality: so.customer?.locality || so.customer?.area || '',
        customerSubLocality: so.customer?.subLocality || '',
        customerAddress: so.customer?.address || so.customer?.area || 'Melapalayam',
        dropCoords: so.customer?.dropCoords || null,
        distanceKm: so.pricing?.distanceKm ?? null,
        riderName: so.rider?.name || 'Unassigned',
        riderPhone: so.rider?.phone || '',
        status: so.status,
        paymentMethod: so.paymentMethod || 'Cash on Delivery',
        isLive,
        amount: so.pricing?.grandTotal || 0,
        deliveryFee: so.pricing?.totalDeliveryFee || 0,
        items: (so.items || []).map((i) => ({
          name: i.name,
          qty: i.qty || 1,
          unitLabel: i.unitLabel || (i.weightKey && i.weightKey !== 'std' ? i.weightKey : ''),
          price: i.price || 0,
          total: i.total || (i.price || 0) * (i.qty || 1),
        })),
        itemsSummary: itemsSummary || 'Store Order',
        createdAt: so.createdAt,
        tracking: buildOrderTracking(so, 'STORE'),
      });
    }

    // Process V1 Legacy / Pick & Deliver Orders
    for (const lo of legacyOrders) {
      addHour(lo.createdAt);

      const isLive = ['ORDER_PLACED', 'RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY'].includes(lo.status);
      if (isLive) liveOrdersCount++;
      else if (lo.status === 'DELIVERED') deliveredCount++;
      else if (lo.status === 'CANCELLED') cancelledCount++;

      addCategory(lo.orderType === 'PICKUP_DROP' ? 'Pick & Deliver' : (lo.category || 'Buy For Me'));

      normalizedOrders.push({
        id: lo._id,
        orderNumber: lo.orderNumber,
        source: lo.orderType || 'PICKUP_DROP',
        shopId: null,
        shopName: lo.shopName || (lo.orderType === 'PICKUP_DROP' ? 'Pick & Deliver' : 'Custom Buy'),
        category: lo.category || 'Pick & Deliver',
        customerName: lo.customerName || 'Customer',
        customerPhone: lo.customerPhone || '',
        customerArea: '',
        customerAddress: lo.dropAddress || 'Melapalayam',
        pickupLocation: lo.pickupAddress || '',
        dropCoords: lo.dropCoords || null,
        distanceKm: lo.estimatedDistanceKm ?? null,
        riderName: lo.assignedRider ? lo.assignedRider.name : 'Unassigned',
        riderPhone: lo.assignedRider ? lo.assignedRider.phone : '',
        status: lo.status,
        paymentMethod: lo.paymentMode || 'CASH',
        isLive,
        amount: lo.fare || 0,
        deliveryFee: lo.fare || 0,
        items: (lo.itemsList || []).map((txt) => ({ name: txt, qty: 1, unitLabel: '', price: 0, total: 0 })),
        itemsSummary: (lo.itemsList && lo.itemsList.length > 0) ? lo.itemsList.slice(0, 3).join(', ') : (lo.pickupAddress || 'Parcel'),
        createdAt: lo.createdAt,
        tracking: buildOrderTracking(lo, lo.orderType || 'PICKUP_DROP'),
      });
    }

    normalizedOrders.sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));

    const shopPerformance = Object.values(shopPerfMap).sort(
      (a, b) => b.orderCount - a.orderCount || b.grossSales - a.grossSales
    );

    // Peak and low hours (only consider active daytime/operating hours 6 AM - 11 PM for low hour insight)
    let peakHour = hourlyCounts[0];
    let lowHour = hourlyCounts[6];
    for (const h of hourlyCounts) {
      if (h.count > peakHour.count) peakHour = h;
      if (h.hour >= 7 && h.hour <= 22 && h.count < lowHour.count) lowHour = h;
    }

    // Rider active map
    const activeByRiderName = {};
    for (const ord of normalizedOrders) {
      if (ord.isLive && ord.riderName && ord.riderName !== 'Unassigned') {
        activeByRiderName[ord.riderName] = ord.orderNumber;
      }
    }

    const riderPerformance = riders.map((r) => ({
      id: r._id,
      name: r.name,
      phone: r.phone,
      password: r.password || '',
      isOnline: !!r.isOnline,
      isTemporarilyStopped: !!r.isTemporarilyStopped,
      totalDeliveries: r.totalDeliveries || 0,
      todayOrders: r.todayOrders || 0,
      totalEarnings: r.totalEarnings || 0,
      activeOrderNumber: activeByRiderName[r.name] || null,
    }));

    // Product Demand, Area Usage & Repeat Customer Analytics
    const productDemandMap = {};
    const areaMap = {};
    const customerMap = {};

    const trackAreaAndCustomer = (areaName, custName, custPhone, status, amount) => {
      const areaKey = (areaName || 'Melapalayam').trim() || 'Melapalayam';
      if (!areaMap[areaKey]) {
        areaMap[areaKey] = {
          area: areaKey,
          orderCount: 0,
          deliveredCount: 0,
          revenue: 0,
          phones: new Set(),
        };
      }
      areaMap[areaKey].orderCount += 1;
      if (status === 'DELIVERED') areaMap[areaKey].deliveredCount += 1;
      if (status !== 'CANCELLED') areaMap[areaKey].revenue += Number(amount) || 0;
      if (custPhone) areaMap[areaKey].phones.add(String(custPhone).trim());

      const phoneKey = String(custPhone || '').replace(/\D/g, '').slice(-10);
      if (phoneKey) {
        if (!customerMap[phoneKey]) {
          customerMap[phoneKey] = {
            name: custName || 'Customer',
            phone: phoneKey,
            area: areaKey,
            orderCount: 0,
            totalSpent: 0,
          };
        }
        customerMap[phoneKey].orderCount += 1;
        if (status !== 'CANCELLED') customerMap[phoneKey].totalSpent += Number(amount) || 0;
        if (custName && custName !== 'Customer') customerMap[phoneKey].name = custName;
      }
    };

    for (const so of storeOrders) {
      const amt = so.pricing?.grandTotal || so.pricing?.itemsTotal || 0;
      trackAreaAndCustomer(so.customer?.area || 'Melapalayam', so.customer?.name, so.customer?.phone, so.status, amt);

      if (so.status !== 'CANCELLED') {
        for (const it of so.items || []) {
          const pKey = `${so.shopId}__${it.productId || it.name}`;
          if (!productDemandMap[pKey]) {
            productDemandMap[pKey] = {
              productId: it.productId || '',
              name: it.name || 'Item',
              shopName: so.shopName || so.shopId,
              subCategory: it.subCategory || 'General',
              totalQty: 0,
              orderCount: 0,
              revenue: 0,
            };
          }
          productDemandMap[pKey].totalQty += Number(it.qty) || 1;
          productDemandMap[pKey].orderCount += 1;
          productDemandMap[pKey].revenue += Number(it.total) || (Number(it.price || 0) * Number(it.qty || 1));
        }
      }
    }

    for (const lo of legacyOrders) {
      trackAreaAndCustomer(lo.dropAddress || 'Melapalayam', lo.customerName, lo.customerPhone, lo.status, lo.fare || 0);
    }

    const productDemand = Object.values(productDemandMap)
      .sort((a, b) => b.totalQty - a.totalQty || b.revenue - a.revenue)
      .slice(0, 30);

    const areaAnalytics = Object.values(areaMap)
      .map((a) => ({
        area: a.area,
        orderCount: a.orderCount,
        deliveredCount: a.deliveredCount,
        uniqueCustomers: a.phones.size,
        revenue: a.revenue,
      }))
      .sort((a, b) => b.orderCount - a.orderCount || b.revenue - a.revenue);

    const customerAnalytics = Object.values(customerMap)
      .sort((a, b) => b.orderCount - a.orderCount || b.totalSpent - a.totalSpent)
      .slice(0, 30);

    const appSettings = await AppSettings.getGlobal();

    // Real Revenue & Delivery Summary (no dummy data)
    let realGrossRevenue = 0;
    let realDeliveryCollected = 0;
    let realShopPayouts = 0;
    for (const so of storeOrders) {
      if (so.status !== 'CANCELLED') {
        realGrossRevenue += so.pricing?.grandTotal || 0;
        realDeliveryCollected += so.pricing?.totalDeliveryFee || 0;
        realShopPayouts += so.pricing?.shopItemsTotal ?? so.pricing?.itemsTotal ?? 0;
      }
    }
    for (const lo of legacyOrders) {
      if (lo.status !== 'CANCELLED') {
        realGrossRevenue += lo.fare || 0;
        realDeliveryCollected += lo.fare || 0;
      }
    }
    const profitPreview = {
      isDummy: false,
      grossRevenue: realGrossRevenue,
      totalExpenses: realShopPayouts,
      netProfit: realGrossRevenue - realShopPayouts,
      deliveryCollected: realDeliveryCollected,
      dailyTrend: [],
    };

    const payload = {
      success: true,
      range,
      generatedAt: new Date().toISOString(),
      summary: {
        totalStores: shops.length,
        totalOrders: storeOrders.length + legacyOrders.length,
        storeOrdersCount: storeOrders.length,
        pickupOrdersCount: legacyOrders.length,
        liveOrdersCount,
        deliveredCount,
        cancelledCount,
        totalRiders: riders.length,
        onlineRidersCount: riders.filter((r) => r.isOnline).length,
        peakHour,
        lowHour,
      },
      shopPerformance,
      topShops: shopPerformance.slice(0, 5),
      lowShops: [...shopPerformance].reverse().slice(0, 5),
      hourlyOrders: hourlyCounts,
      categoryBreakdown: Object.entries(categoryMap).map(([category, count]) => ({ category, count })),
      liveOrders: normalizedOrders.filter((o) => o.isLive),
      recentOrders: normalizedOrders.slice(0, 50),
      riderPerformance,
      productDemand,
      areaAnalytics,
      customerAnalytics,
      appSettings,
      profitPreview,
    };
    cacheManager.set(cacheKey, payload, 15);
    return res.status(200).json(payload);
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 8. Admin Update Shop Details Directly
exports.updateShopDetailsAdmin = async (req, res) => {
  try {
    const { shopId } = req.params;
    const allowed = [
      'name',
      'category',
      'area',
      'phone',
      'openTime',
      'closeTime',
      'distanceKm',
      'rating',
      'badge',
      'password',
      'isManuallyClosed',
      'isDisabled',
      'priority',
      'subscriptionPlan',
      'subscriptionExpiresAt',
      'offerPushQuota',
      'offerPushUsed',
      'subCategoryTimings',
    ];
    const updates = {};
    for (const key of allowed) {
      if (req.body[key] !== undefined) {
        if (key === 'priority' || key === 'offerPushQuota' || key === 'offerPushUsed') {
          updates[key] = Number(req.body[key]);
        } else if (key === 'isManuallyClosed' || key === 'isDisabled') {
          updates[key] = Boolean(req.body[key]);
        } else if (key === 'subscriptionExpiresAt') {
          updates[key] = req.body[key] ? new Date(req.body[key]) : null;
        } else {
          updates[key] = req.body[key];
        }
      }
    }

    if (updates.subscriptionPlan === 'NONE') {
      updates.subscriptionStartDate = null;
      updates.subscriptionExpiresAt = null;
      updates.offerPushQuota = 0;
      updates.offerPushUsed = 0;
      if (updates.priority === undefined) updates.priority = 999;
    } else if (
      updates.subscriptionPlan === 'TOP_PRIORITY' ||
      updates.subscriptionPlan === 'STANDARD' ||
      updates.subscriptionPlan === 'ANALYTICS' ||
      updates.subscriptionPlan === 'VIP'
    ) {
      updates.subscriptionStartDate = new Date();
      if (!updates.subscriptionExpiresAt) {
        const exp = new Date();
        exp.setDate(exp.getDate() + 30);
        updates.subscriptionExpiresAt = exp;
      }
      if (updates.subscriptionPlan === 'ANALYTICS') {
        if (updates.priority === undefined) updates.priority = 999;
        updates.offerPushQuota = 0;
        updates.offerPushUsed = 0;
      } else {
        // TOP_PRIORITY (₹299) or VIP (₹499): Search Top + Popular List + 3 Offer Pushes/month
        if (updates.offerPushQuota === undefined) updates.offerPushQuota = 3;
        if (updates.offerPushUsed === undefined) updates.offerPushUsed = 0;
        if (updates.priority === undefined || updates.priority >= 999) {
          updates.priority = updates.subscriptionPlan === 'VIP' ? 1 : 5;
        }
      }
    }
    const shop = await StoreShop.findOneAndUpdate({ shopId }, { $set: updates }, { new: true });
    if (!shop) return res.status(404).json({ success: false, message: 'Shop not found' });
    cacheManager.delPrefix('store_shop');
    return res.status(200).json({ success: true, shop });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 9. Admin Add Product to Shop
exports.addShopProductAdmin = async (req, res) => {
  try {
    const { shopId } = req.params;
    const { name, subCategory, desc, unitLabel, price, userPrice, weightSplit, isHeavy, inStock, imgUrl } = req.body;
    if (!name || price === undefined) {
      return res.status(400).json({ success: false, message: 'Product name and price are required' });
    }
    const shop = await StoreShop.findOne({ shopId });
    if (!shop) return res.status(404).json({ success: false, message: 'Shop not found' });

    const shopPrice = Number(price);
    const resolvedUserPrice = (userPrice !== undefined && userPrice !== '' && !isNaN(userPrice))
      ? Number(userPrice)
      : calculateUserPrice(shopPrice);

    const newProd = {
      id: `p-adm-${Date.now()}`,
      name: String(name).trim(),
      subCategory: String(subCategory || 'General').trim(),
      desc: String(desc || '').trim(),
      unitLabel: String(unitLabel || 'Standard').trim(),
      price: shopPrice,
      userPrice: resolvedUserPrice,
      weightSplit: !!weightSplit,
      isHeavy: !!isHeavy,
      inStock: inStock !== false,
      imgUrl: String(imgUrl || '').trim(),
    };
    if (newProd.subCategory && !shop.subCategories.includes(newProd.subCategory)) {
      shop.subCategories.push(newProd.subCategory);
    }
    shop.products.push(newProd);
    await shop.save();
    cacheManager.delPrefix('store_shop');
    return res.status(201).json({ success: true, product: newProd, shop });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 10. Admin Delete Product from Shop
exports.deleteShopProductAdmin = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const shop = await StoreShop.findOne({ shopId });
    if (!shop) return res.status(404).json({ success: false, message: 'Shop not found' });
    shop.products = shop.products.filter((p) => p.id !== productId);
    await shop.save();
    cacheManager.delPrefix('store_shop');
    return res.status(200).json({ success: true, shop });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 11. Admin Create Rider
exports.createRiderAdmin = async (req, res) => {
  try {
    const { name, phone, password, isOnline } = req.body;
    if (!name || !phone) {
      return res.status(400).json({ success: false, message: 'Rider name and phone are required' });
    }
    const existing = await Rider.findOne({ phone: String(phone).trim() });
    if (existing) {
      return res.status(400).json({ success: false, message: 'Rider with this phone already exists' });
    }
    const rider = await Rider.create({
      name: String(name).trim(),
      phone: String(phone).trim(),
      password: password ? String(password).trim() : null,
      isOnline: !!isOnline,
    });
    return res.status(201).json({ success: true, rider });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 12. Admin Update Rider Details
exports.updateRiderAdmin = async (req, res) => {
  try {
    const { riderId } = req.params;
    const allowed = ['name', 'phone', 'password', 'isOnline', 'isTemporarilyStopped', 'totalDeliveries', 'totalEarnings', 'todayOrders'];
    const updates = {};
    for (const key of allowed) {
      if (req.body[key] !== undefined) updates[key] = req.body[key];
    }
    if (updates.isTemporarilyStopped === true) {
      updates.isOnline = false;
    }
    const rider = await Rider.findByIdAndUpdate(riderId, { $set: updates }, { new: true });
    if (!rider) return res.status(404).json({ success: false, message: 'Rider not found' });
    return res.status(200).json({ success: true, rider });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 12b. Admin Global Delivery Settings (Rain Mode, Delivery Fees)
exports.getAppSettingsAdmin = async (req, res) => {
  try {
    const settings = await AppSettings.getGlobal();
    return res.status(200).json({ success: true, settings });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

exports.updateAppSettingsAdmin = async (req, res) => {
  try {
    const {
      rainMode,
      rainExtraFee,
      peakMode,
      peakExtraFee,
      lateNightExtraFee,
      standardDeliveryFee,
      below100DeliveryFee,
      maxActiveOrdersPerRider,
      delayThresholds,
      disabledCategories,
    } = req.body;
    const updates = {};
    if (rainMode !== undefined) updates.rainMode = Boolean(rainMode);
    if (rainExtraFee !== undefined && !isNaN(rainExtraFee)) updates.rainExtraFee = Number(rainExtraFee);
    if (peakMode !== undefined) updates.peakMode = Boolean(peakMode);
    if (peakExtraFee !== undefined && !isNaN(peakExtraFee)) updates.peakExtraFee = Number(peakExtraFee);
    if (lateNightExtraFee !== undefined && !isNaN(lateNightExtraFee)) updates.lateNightExtraFee = Number(lateNightExtraFee);
    if (standardDeliveryFee !== undefined && !isNaN(standardDeliveryFee)) updates.standardDeliveryFee = Number(standardDeliveryFee);
    if (below100DeliveryFee !== undefined && !isNaN(below100DeliveryFee)) updates.below100DeliveryFee = Number(below100DeliveryFee);
    if (maxActiveOrdersPerRider !== undefined && !isNaN(maxActiveOrdersPerRider)) {
      updates.maxActiveOrdersPerRider = Math.max(1, Math.min(20, Number(maxActiveOrdersPerRider)));
    }
    if (Array.isArray(disabledCategories)) {
      updates.disabledCategories = disabledCategories.map((c) => String(c).trim()).filter(Boolean);
    }
    if (delayThresholds && typeof delayThresholds === 'object') {
      if (delayThresholds.waitingMinutes !== undefined && !isNaN(delayThresholds.waitingMinutes)) {
        updates['delayThresholds.waitingMinutes'] = Math.max(1, Number(delayThresholds.waitingMinutes));
      }
      if (delayThresholds.pickupMinutes !== undefined && !isNaN(delayThresholds.pickupMinutes)) {
        updates['delayThresholds.pickupMinutes'] = Math.max(1, Number(delayThresholds.pickupMinutes));
      }
      if (delayThresholds.deliveryMinutes !== undefined && !isNaN(delayThresholds.deliveryMinutes)) {
        updates['delayThresholds.deliveryMinutes'] = Math.max(1, Number(delayThresholds.deliveryMinutes));
      }
      if (delayThresholds.totalMinutes !== undefined && !isNaN(delayThresholds.totalMinutes)) {
        updates['delayThresholds.totalMinutes'] = Math.max(1, Number(delayThresholds.totalMinutes));
      }
    }

    const doc = await AppSettings.findOneAndUpdate(
      { key: 'global' },
      { $set: updates },
      { new: true, upsert: true }
    ).lean();
    cacheManager.delPrefix('store_shop');
    return res.status(200).json({ success: true, settings: doc });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 13. Admin Order Operations (Assign Rider / Update Status)
exports.updateOrderAdmin = async (req, res) => {
  try {
    const { source, orderId } = req.params;
    const { status, riderId } = req.body;

    let riderObj = null;
    if (riderId) {
      riderObj = await Rider.findById(riderId).lean();
      if (!riderObj) return res.status(404).json({ success: false, message: 'Rider not found' });
    }

    const now = new Date();
    if (source === 'STORE') {
      const updates = {};
      const timelineEvents = [];
      if (status) {
        updates.status = status;
        if (status === 'PICKED_UP') {
          updates.pickedUpAt = now;
          updates['handover.isHandedOver'] = true;
          updates['handover.handoverTimestamp'] = now;
        } else if (status === 'DELIVERED') {
          updates.deliveredAt = now;
        } else if (status === 'CANCELLED') {
          updates.cancelledAt = now;
          updates.cancellationReason = req.body.cancellationReason || 'Cancelled by Admin';
        }
        timelineEvents.push({ event: status, status, timestamp: now, note: 'Updated by Admin' });
      }
      if (riderObj) {
        updates.rider = {
          riderId: riderObj._id,
          name: riderObj.name,
          phone: riderObj.phone,
          assignedAt: now,
        };
        if (!status) {
          updates.status = 'ASSIGNED';
          timelineEvents.push({ event: 'RIDER_ASSIGNED', status: 'ASSIGNED', timestamp: now, note: `Assigned to ${riderObj.name} by Admin` });
        }
      }
      const updateOp = { $set: updates };
      if (timelineEvents.length > 0) updateOp.$push = { timeline: { $each: timelineEvents } };
      const updated = await StoreOrder.findByIdAndUpdate(orderId, updateOp, { new: true });
      if (!updated) return res.status(404).json({ success: false, message: 'Store order not found' });
      return res.status(200).json({ success: true, order: updated });
    } else {
      const updates = {};
      const timelineEvents = [];
      if (status) {
        updates.status = status;
        if (status === 'ITEM_PURCHASED') updates.pickedUpAt = now;
        else if (status === 'ON_THE_WAY') updates.outForDeliveryAt = now;
        else if (status === 'DELIVERED') updates.completedAt = now;
        else if (status === 'CANCELLED') {
          updates.cancelledAt = now;
          updates.cancellationReason = req.body.cancellationReason || 'Cancelled by Admin';
        }
        timelineEvents.push({ event: status, status, timestamp: now, note: 'Updated by Admin' });
      }
      if (riderObj) {
        updates.assignedRider = riderObj._id;
        updates.assignedAt = now;
        if (!status) {
          updates.status = 'RIDER_ASSIGNED';
          timelineEvents.push({ event: 'RIDER_ASSIGNED', status: 'RIDER_ASSIGNED', timestamp: now, note: `Assigned to ${riderObj.name} by Admin` });
        }
      }
      const updateOp = { $set: updates };
      if (timelineEvents.length > 0) updateOp.$push = { timeline: { $each: timelineEvents } };
      const updated = await Order.findByIdAndUpdate(orderId, updateOp, { new: true });
      if (!updated) return res.status(404).json({ success: false, message: 'Order not found' });
      return res.status(200).json({ success: true, order: updated });
    }
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 15. Admin Single-Order Detailed Tracking & Stage Durations
exports.getOrderTrackingAdmin = async (req, res) => {
  try {
    const { source, orderId } = req.params;
    const settings = await AppSettings.getGlobal();
    const thresholds = settings.delayThresholds;

    let doc = null;
    const resolvedSource = String(source || '').toUpperCase();
    if (resolvedSource === 'STORE') {
      doc = await StoreOrder.findById(orderId).lean();
    } else {
      doc = await Order.findById(orderId).populate('assignedRider', 'name phone').lean();
    }

    if (!doc) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    const tracking = buildOrderTracking(doc, resolvedSource === 'STORE' ? 'STORE' : (doc.orderType || 'PICKUP_DROP'), thresholds);
    return res.status(200).json({
      success: true,
      tracking,
      order: doc,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};
exports.getOrderHistoryReport = async (req, res) => {
  try {
    const { startDate: qStart, endDate: qEnd, shopIds } = req.query;
    const { start, end } = parseIstDateRange(qStart, qEnd);

    const dateQuery = {};
    if (start || end) {
      dateQuery.createdAt = {};
      if (start) dateQuery.createdAt.$gte = start;
      if (end) dateQuery.createdAt.$lte = end;
    }

    const selectedShopIds = shopIds && shopIds !== 'all'
      ? shopIds.split(',').map((s) => s.trim()).filter(Boolean)
      : [];

    const storeQuery = { ...dateQuery };
    if (selectedShopIds.length > 0) {
      storeQuery.shopId = { $in: selectedShopIds };
    }

    const includeLegacy = selectedShopIds.length === 0 || selectedShopIds.includes('__PICKUP__');

    const [storeOrders, legacyOrders] = await Promise.all([
      StoreOrder.find(storeQuery).sort({ createdAt: -1 }).lean(),
      includeLegacy
        ? Order.find(dateQuery).populate('assignedRider', 'name phone').sort({ createdAt: -1 }).lean()
        : Promise.resolve([]),
    ]);

    const historyRows = [];
    const shopBreakdownMap = {};
    const riderBreakdownMap = {};

    const addRiderSummary = (riderName, riderPhone, itemsTotal, deliveryFee, grandTotal, ourProfit, status) => {
      const key = (riderName && riderName !== 'Unassigned') ? riderName : 'Unassigned';
      if (!riderBreakdownMap[key]) {
        riderBreakdownMap[key] = {
          riderName: key,
          riderPhone: riderPhone || '',
          orderCount: 0,
          deliveredCount: 0,
          itemsTotal: 0,
          deliveryFee: 0,
          ourProfit: 0,
          grandTotal: 0,
        };
      }
      const rb = riderBreakdownMap[key];
      rb.orderCount += 1;
      if (status === 'DELIVERED') rb.deliveredCount += 1;
      if (status !== 'CANCELLED') {
        rb.itemsTotal += itemsTotal;
        rb.deliveryFee += deliveryFee;
        rb.ourProfit += ourProfit;
        rb.grandTotal += grandTotal;
      }
    };

    const addShopSummary = (shopId, shopName, itemsTotal, deliveryFee, grandTotal, productMarkup, isCancelled) => {
      if (!shopBreakdownMap[shopId]) {
        shopBreakdownMap[shopId] = {
          shopId,
          shopName,
          orderCount: 0,
          deliveredCount: 0,
          itemsTotal: 0,
          deliveryFee: 0,
          productMarkup: 0,
          grandTotal: 0,
        };
      }
      const b = shopBreakdownMap[shopId];
      b.orderCount += 1;
      if (!isCancelled) {
        b.itemsTotal += itemsTotal;
        b.deliveryFee += deliveryFee;
        b.productMarkup += productMarkup;
        b.grandTotal += grandTotal;
      }
    };

    for (const so of storeOrders) {
      const itemsTotal = so.pricing?.shopItemsTotal ?? so.pricing?.itemsTotal ?? 0;
      const userItemsTotal = so.pricing?.itemsTotal ?? itemsTotal;
      const deliveryFee = so.pricing?.totalDeliveryFee || 0;
      const grandTotal = so.pricing?.grandTotal || (userItemsTotal + deliveryFee);
      const productMarkup = Math.max(0, grandTotal - deliveryFee - itemsTotal);
      const isCancelled = so.status === 'CANCELLED';

      addShopSummary(so.shopId, so.shopName, itemsTotal, deliveryFee, grandTotal, productMarkup, isCancelled);
      if (so.status === 'DELIVERED') shopBreakdownMap[so.shopId].deliveredCount += 1;
      addRiderSummary(so.rider?.name || 'Unassigned', so.rider?.phone || '', itemsTotal, deliveryFee, grandTotal, productMarkup, so.status);

      historyRows.push({
        id: so._id,
        orderNumber: so.orderNumber,
        source: 'STORE',
        shopId: so.shopId,
        shopName: so.shopName,
        customerName: so.customer?.name || 'Customer',
        customerPhone: so.customer?.phone || '',
        customerLocality: so.customer?.locality || so.customer?.area || '',
        customerSubLocality: so.customer?.subLocality || '',
        customerAddress: so.customer?.address || so.customer?.area || 'Melapalayam',
        dropCoords: so.customer?.dropCoords || null,
        distanceKm: so.pricing?.distanceKm ?? null,
        riderName: so.rider?.name || 'Unassigned',
        riderPhone: so.rider?.phone || '',
        status: so.status,
        paymentMethod: so.paymentMethod || 'Cash on Delivery',
        items: (so.items || []).map((i) => ({
          name: i.name,
          qty: i.qty || 1,
          unitLabel: (i.weightKey && i.weightKey !== 'std' ? i.weightKey : '') || (i.unitLabel && i.unitLabel !== 'Standard' ? i.unitLabel : ''),
          shopPrice: i.shopPrice ?? i.price ?? 0,
          shopTotal: i.shopTotal ?? ((i.shopPrice ?? i.price ?? 0) * (i.qty || 1)),
          price: i.price || 0,
          total: i.total || ((i.price || 0) * (i.qty || 1)),
        })),
        itemsSummary: (so.items || []).map((i) => {
          const w =
            i.weightKey && i.weightKey !== 'std'
              ? i.weightKey
              : i.unitLabel && i.unitLabel !== 'Standard'
                ? i.unitLabel
                : '';
          return `${i.qty}x ${i.name}${w ? ` (${w})` : ''}`;
        }).join(', '),
        itemsTotal,
        deliveryFee,
        productMarkup,
        grandTotal,
        createdAt: so.createdAt,
        tracking: buildOrderTracking(so, 'STORE'),
      });
    }

    for (const lo of legacyOrders) {
      const itemsTotal = 0; // Pick & Deliver has no partner shop counter payout
      const deliveryFee = lo.fare || 0;
      const grandTotal = lo.fare || 0;
      const isCancelled = lo.status === 'CANCELLED';
      const sName = lo.shopName || (lo.orderType === 'PICKUP_DROP' ? 'Pick & Deliver' : 'Custom Buy');

      addShopSummary('__PICKUP__', 'Pick & Deliver / Custom', itemsTotal, deliveryFee, grandTotal, 0, isCancelled);
      if (lo.status === 'DELIVERED') shopBreakdownMap['__PICKUP__'].deliveredCount += 1;
      addRiderSummary(lo.assignedRider ? lo.assignedRider.name : 'Unassigned', lo.assignedRider ? lo.assignedRider.phone : '', itemsTotal, deliveryFee, grandTotal, 0, lo.status);

      historyRows.push({
        id: lo._id,
        orderNumber: lo.orderNumber,
        source: lo.orderType || 'PICKUP_DROP',
        shopId: '__PICKUP__',
        shopName: sName,
        customerName: lo.customerName || 'Customer',
        customerPhone: lo.customerPhone || '',
        customerAddress: lo.dropAddress || 'Melapalayam',
        pickupLocation: lo.pickupAddress || '',
        dropCoords: lo.dropCoords || null,
        distanceKm: lo.estimatedDistanceKm ?? null,
        riderName: lo.assignedRider ? lo.assignedRider.name : 'Unassigned',
        riderPhone: lo.assignedRider ? lo.assignedRider.phone : '',
        status: lo.status,
        paymentMethod: lo.paymentMode || 'CASH',
        itemsSummary: (lo.itemsList && lo.itemsList.length > 0) ? lo.itemsList.join(', ') : (lo.pickupAddress || 'Parcel'),
        itemsTotal,
        deliveryFee,
        grandTotal,
        createdAt: lo.createdAt,
        tracking: buildOrderTracking(lo, lo.orderType || 'PICKUP_DROP'),
      });
    }

    historyRows.sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));

    return res.status(200).json({
      success: true,
      count: historyRows.length,
      orders: historyRows,
      shopBreakdown: Object.values(shopBreakdownMap).sort((a, b) => b.grandTotal - a.grandTotal),
      riderBreakdown: Object.values(riderBreakdownMap).sort((a, b) => b.grandTotal - a.grandTotal),
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// Get all shop & rider passwords grouped by category (Super Admin)
exports.getPasswordsAdmin = async (req, res) => {
  try {
    const [shops, riders] = await Promise.all([
      StoreShop.find({})
        .select('shopId name category username password')
        .sort({ category: 1, shopId: 1 })
        .lean(),
      Rider.find({}).select('_id name phone password isOnline').sort({ name: 1 }).lean(),
    ]);

    return res.status(200).json({
      success: true,
      shops,
      riders,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// Update a shop's password (Super Admin)
exports.updateShopPasswordAdmin = async (req, res) => {
  try {
    const { shopId } = req.params;
    const { password } = req.body;
    const cleanPwd = String(password || '').trim();
    if (!cleanPwd || cleanPwd.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Password must be at least 3 characters.',
      });
    }

    const shop = await StoreShop.findOneAndUpdate(
      { shopId },
      { $set: { password: cleanPwd } },
      { new: true }
    )
      .select('shopId name category username password')
      .lean();

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop not found.' });
    }

    cacheManager.delPrefix('store_shop');
    return res.status(200).json({
      success: true,
      message: `Password updated for ${shop.name}.`,
      shop,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};
