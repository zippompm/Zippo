const Rider = require('../models/Rider');
const Order = require('../models/Order');
const Device = require('../models/Device');
const { sendBroadcastNotification } = require('../services/fcmService');
const {
  V1_ACTIVE_STATUSES,
  getMaxActiveOrdersPerRider,
  getRiderActiveOrderCount,
  findEligibleAvailableRiders,
} = require('../utils/riderCapacityHelper');

let lastRiderOnlineBroadcast = 0;

// 1. Rider Login (Pre-seeded phone & password authentication)
exports.loginRider = async (req, res) => {
  try {
    const { phone, password, fcmToken } = req.body;

    if (!password) {
      return res.status(400).json({ success: false, message: 'Password is required' });
    }

    const cleanPass = password.toString().trim();
    let rider;

    // Special alias check for V Mani (supporting assigned passcode 83476 or legacy 82476)
    if (cleanPass === '83476' || cleanPass === '82476') {
      rider = await Rider.findOne({
        $or: [{ phone: '7639483476' }, { phone: '7639482476' }, { name: 'V Mani' }, { password: '83476' }],
      });
    }

    if (!rider) {
      if (phone && phone.trim()) {
        const cleanPhone = phone.trim();
        rider = await Rider.findOne({
          phone: cleanPhone,
          $or: [{ password: cleanPass }, { phone: { $regex: cleanPass + '$' } }],
        });
      } else {
        // Direct login by password (e.g. 5-digit rider pass)
        rider = await Rider.findOne({
          $or: [{ password: cleanPass }, { phone: { $regex: cleanPass + '$' } }],
        });
      }
    }

    if (!rider) {
      return res.status(401).json({
        success: false,
        message: 'Access Denied: Invalid rider password. Please check your assigned 5-digit code.',
      });
    }

    if (rider.isTemporarilyStopped) {
      return res.status(403).json({
        success: false,
        message: 'Account Temporarily Stopped: Admin has temporarily paused your rider account. Please contact support.',
      });
    }

    // Update FCM token if provided
    if (fcmToken) {
      rider.fcmToken = fcmToken;
      await rider.save();
    }

    return res.status(200).json({
      success: true,
      message: `Welcome back, ${rider.name}!`,
      rider,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 2. Toggle Online/Offline Status
exports.toggleOnlineStatus = async (req, res) => {
  try {
    const { riderId } = req.params;
    const { isOnline } = req.body;

    const existing = await Rider.findById(riderId);
    if (!existing) {
      return res.status(404).json({ success: false, message: 'Rider not found' });
    }
    if (existing.isTemporarilyStopped && Boolean(isOnline)) {
      return res.status(403).json({
        success: false,
        message: 'Your rider account is temporarily stopped by Admin. Cannot go online.',
      });
    }

    const rider = await Rider.findByIdAndUpdate(
      riderId,
      { isOnline: Boolean(isOnline) },
      { new: true }
    );

    return res.status(200).json({
      success: true,
      message: `Status updated: Rider is now ${rider.isOnline ? 'ONLINE 🟢' : 'OFFLINE 🔴'}`,
      isOnline: rider.isOnline,
      rider,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 3. Get Active Online Riders Count (with remaining capacity check for Customer Top Bar Counter)
exports.getActiveRidersCount = async (req, res) => {
  try {
    const { eligible, onlineCount, maxCap } = await findEligibleAvailableRiders();
    return res.status(200).json({
      success: true,
      activeRidersCount: eligible.length,
      onlineRidersCount: onlineCount,
      maxActiveOrdersPerRider: maxCap,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 4. Get Rider Dashboard Stats & Profile
exports.getRiderProfile = async (req, res) => {
  try {
    const { riderId } = req.params;
    const rider = await Rider.findById(riderId).lean();

    if (!rider) {
      return res.status(404).json({ success: false, message: 'Rider not found' });
    }

    const [activeOrdersCount, maxActiveOrdersPerRider] = await Promise.all([
      getRiderActiveOrderCount(riderId),
      getMaxActiveOrdersPerRider(),
    ]);

    return res.status(200).json({
      success: true,
      rider: {
        ...rider,
        activeOrdersCount,
        maxActiveOrdersPerRider,
        remainingCapacity: Math.max(0, maxActiveOrdersPerRider - activeOrdersCount),
      },
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 5. Get All Rider Current Active Orders (Multi-Order Support)
exports.getRiderActiveOrder = async (req, res) => {
  try {
    const { riderId } = req.params;
    const activeOrders = await Order.find({
      assignedRider: riderId,
      status: { $in: V1_ACTIVE_STATUSES },
    })
      .populate('assignedRider', 'name phone')
      .sort({ createdAt: -1 });

    return res.status(200).json({
      success: true,
      hasActiveOrder: activeOrders.length > 0,
      count: activeOrders.length,
      orders: activeOrders,
      order: activeOrders[0] || null,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 3b. Get Active Online Riders List (for Customer Direct Call / Confirmation)
exports.getOnlineRiders = async (req, res) => {
  try {
    // Only return riders who are genuinely online
    const riders = await Rider.find({ isOnline: true }, 'name phone vehicleNumber isOnline');

    return res.status(200).json({
      success: true,
      riders: riders || [],
      count: riders ? riders.length : 0,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};
