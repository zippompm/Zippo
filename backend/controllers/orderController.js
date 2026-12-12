const Order = require('../models/Order');
const StoreOrder = require('../models/StoreOrder');
const Rider = require('../models/Rider');
const Device = require('../models/Device');
const Feedback = require('../models/Feedback');
const Counter = require('../models/Counter');
const AppSettings = require('../models/AppSettings');
const {
  MELAPALAYAM_HUB_COORDS,
  getRoadDistanceKm,
  calculateDeliveryFeeForDistance,
  resolveZoneFeeByAddress,
} = require('../utils/distanceFeeHelper');
const {
  V1_ACTIVE_STATUSES,
  getMaxActiveOrdersPerRider,
  getRiderActiveOrderCount,
  findEligibleAvailableRiders,
} = require('../utils/riderCapacityHelper');
const { sendMilestoneNotification, sendBroadcastNotification, sendAdminSupervisorAlert } = require('../services/fcmService');

/**
 * Helper to resolve customer FCM token from order or Device collection
 */
const resolveCustomerToken = async (order) => {
  if (order.customerFcmToken && typeof order.customerFcmToken === 'string' && order.customerFcmToken.trim().length > 10) {
    return order.customerFcmToken.trim();
  }
  if (order.customerPhone) {
    try {
      const cleanPhone = order.customerPhone.replace(/\D/g, '').slice(-10);
      const device = await Device.findOne({
        $or: [
          { phone: order.customerPhone },
          { phone: { $regex: cleanPhone + '$' } },
        ],
        notificationsEnabled: true,
      }).sort({ updatedAt: -1 });
      if (device && device.fcmToken) return device.fcmToken;
    } catch (_) {}
  }
  return null;
};

/**
 * Helper to broadcast instant push notification ONLY to eligible online riders (with remaining capacity)
 */
const notifyOnlineRiders = async ({ title, body, orderId, orderNumber, eligibleRiders = null }) => {
  try {
    const targetRiders = Array.isArray(eligibleRiders)
      ? eligibleRiders
      : await Rider.find({ isOnline: true, isTemporarilyStopped: { $ne: true } }).select('fcmToken phone');
    if (targetRiders.length === 0) return;

    const onlinePhones = targetRiders.map((r) => r.phone).filter(Boolean);
    const cleanPhones = onlinePhones.map((p) => p.replace(/\D/g, '').slice(-10)).filter(Boolean);

    const riderDevices = await Device.find({
      role: 'RIDER',
      notificationsEnabled: true,
      $or: [
        ...(onlinePhones.length > 0 ? [{ phone: { $in: onlinePhones } }] : []),
        ...(cleanPhones.length > 0 ? [{ phone: { $regex: new RegExp(`(${cleanPhones.join('|')})$`) } }] : []),
      ],
    }).select('fcmToken phone');

    const tokenSet = new Set();
    targetRiders.forEach((r) => { if (r.fcmToken && r.fcmToken.trim().length > 10) tokenSet.add(r.fcmToken.trim()); });
    riderDevices.forEach((d) => { if (d.fcmToken && d.fcmToken.trim().length > 10) tokenSet.add(d.fcmToken.trim()); });

    const tokens = Array.from(tokenSet);
    if (tokens.length > 0) {
      await sendBroadcastNotification({
        tokens,
        title,
        body,
        data: {
          orderId: orderId.toString(),
          orderNumber: orderNumber ? orderNumber.toString() : '',
          status: 'ORDER_PLACED',
          isRider: 'true',
        },
      });
    }
  } catch (err) {
    console.error('[Rider Notification Broadcast Error]:', err.message);
  }
};

/**
 * Generates atomic sequential order number: ORD-0001, ORD-0002, ...
 */
const generateOrderNumber = async () => {
  return Counter.getNextOrderNumber();
};

/**
 * Calculates fare according to the Melapalayam fare engine:
 * Base: ₹30 (first 2 km)
 * Incremental: ₹10/km beyond 2 km
 * Urgent surcharge: +₹15
 */
const calculateFare = (distanceKm = 2.0, isUrgent = false) => {
  const baseFare = 30;
  const extraKm = Math.max(0, distanceKm - 2.0);
  const distanceFare = Math.round(extraKm * 10);
  const urgentSurcharge = isUrgent ? 15 : 0;
  return baseFare + distanceFare + urgentSurcharge;
};

/**
 * Creates formatted WhatsApp Dispatch Ticket for sharing via native WhatsApp group
 */
const formatWhatsAppTicket = (order) => {
  const isPickup = order.orderType === 'PICKUP_DROP';
  const categoryIcon = isPickup ? '📦' : '🛒';
  const urgentTag = order.isUrgent ? '⚡ *URGENT ORDER* ⚡\n' : '';

  let body = '';
  if (isPickup) {
    body = `📍 *Pickup Landmark:* ${order.pickupAddress}
📞 *Sender Contact:* ${order.pickupPhone || order.customerPhone}
🏁 *Drop Landmark:* ${order.dropAddress}
📞 *Receiver Contact:* ${order.dropPhone || order.customerPhone}
📋 *Items / Note:* ${order.itemsList.join(', ') || 'N/A'}`;
  } else {
    body = `🏬 *Shop / Market:* ${order.shopName || 'Melapalayam Bazar'}
📝 *Items Checklist:*
${order.itemsList.map((item, idx) => `   ${idx + 1}. ${item}`).join('\n')}
💵 *Estimated Budget:* ₹${order.budget}
🏁 *Delivery Address:* ${order.dropAddress}
📞 *Customer Contact:* ${order.customerPhone}`;
  }

  return `🛵 *ZIPPO DISPATCH ALERT* 🛵
${urgentTag}*Order ID:* ${order.orderNumber}
*Type:* ${categoryIcon} ${order.orderType === 'PICKUP_DROP' ? `Pickup & Drop (${order.category})` : 'Buy For Me'}
*Fare:* ₹${order.fare} (${order.estimatedDistanceKm} km est.)

${body}

*Customer:* ${order.customerName} (${order.customerPhone})
*Status:* 🟢 ORDER PLACED (Open for Riders)
_Tap below or open Rider APK to accept!_`;
};

// 1. Create Order (Guest Customer)
exports.createOrder = async (req, res) => {
  try {
    const {
      customerName,
      customerPhone,
      pickupPhone,
      dropPhone,
      orderType,
      category,
      itemsList,
      shopName,
      budget,
      isUrgent,
      pickupAddress,
      pickupCoords,
      dropAddress,
      dropCoords,
      estimatedDistanceKm,
      customerFcmToken,
    } = req.body;

    if (!customerName || !customerName.toString().trim()) {
      return res.status(400).json({ success: false, message: 'Customer name is required', field: 'customerName' });
    }
    const cleanPhone = String(customerPhone || '').replace(/\D/g, '');
    if (cleanPhone.length < 10) {
      return res.status(400).json({ success: false, message: 'Valid 10-digit customer phone number is required', field: 'customerPhone' });
    }
    if (!dropAddress || !dropAddress.toString().trim()) {
      return res.status(400).json({ success: false, message: 'Delivery drop address is required', field: 'dropAddress' });
    }
    if (orderType === 'PICKUP_DROP' && (!pickupAddress || pickupAddress.toString().trim().length === 0)) {
      return res.status(400).json({ success: false, message: 'Pickup address is required for Pick and Deliver', field: 'pickupAddress' });
    }
    const parsedItems = Array.isArray(itemsList) ? itemsList.filter((i) => String(i || '').trim()) : [itemsList].filter((i) => String(i || '').trim());
    if (orderType === 'BUY_FOR_ME' && parsedItems.length === 0) {
      return res.status(400).json({ success: false, message: 'Please enter at least one item to buy', field: 'itemsList' });
    }

    // Recheck eligible rider availability at submission time
    const { eligible: eligibleRiders } = await findEligibleAvailableRiders();
    if (eligibleRiders.length === 0) {
      return res.status(400).json({
        success: false,
        code: 'NO_RIDER_AVAILABLE',
        message: 'No rider is currently available. Please wait until a rider becomes available before placing your order.',
      });
    }

    const now = new Date();
    const serviceLabel = orderType === 'BUY_FOR_ME' ? 'Buy for Me' : 'Pick and Deliver';
    const appSettings = await AppSettings.getGlobal();
    let distance = estimatedDistanceKm ? Number(estimatedDistanceKm) : 2.0;
    if (dropCoords && dropCoords.lat != null && dropCoords.lng != null) {
      const originLat = pickupCoords?.lat ?? MELAPALAYAM_HUB_COORDS.lat;
      const originLng = pickupCoords?.lng ?? MELAPALAYAM_HUB_COORDS.lng;
      const computedDist = await getRoadDistanceKm(originLat, originLng, dropCoords.lat, dropCoords.lng);
      if (computedDist !== null) {
        distance = computedDist;
      }
    }

    const slabRes = calculateDeliveryFeeForDistance(
      distance,
      appSettings.distanceSlabs,
      appSettings.maxServiceRadiusKm
    );
    if (!slabRes.serviceable) {
      return res.status(400).json({
        success: false,
        code: 'OUT_OF_SERVICE_AREA',
        distanceKm: slabRes.distanceKm,
        message: slabRes.message,
      });
    }

    const computedFare = slabRes.fee + (isUrgent ? 15 : 0);
    const orderNumber = await generateOrderNumber();

    const order = new Order({
      orderNumber,
      customerName: customerName.toString().trim(),
      customerPhone: customerPhone.toString().trim(),
      pickupPhone: (pickupPhone || customerPhone).toString().trim(),
      dropPhone: (dropPhone || customerPhone).toString().trim(),
      orderType,
      category: category || (orderType === 'BUY_FOR_ME' ? 'BuyForMe' : 'Custom'),
      itemsList: parsedItems,
      shopName: shopName || '',
      budget: budget ? Number(budget) : 0,
      isUrgent: Boolean(isUrgent),
      pickupAddress: (pickupAddress && pickupAddress.trim().length > 0) ? pickupAddress.trim() : ((shopName && shopName.trim().length > 0) ? shopName.trim() : 'Melapalayam Center'),
      pickupCoords: pickupCoords || { lat: null, lng: null },
      dropAddress: dropAddress.toString().trim(),
      dropCoords: dropCoords || { lat: null, lng: null },
      fare: computedFare,
      estimatedDistanceKm: distance,
      customerFcmToken: customerFcmToken || null,
      status: 'ORDER_PLACED',
      placedAt: now,
      timeline: [
        {
          event: 'ORDER_PLACED',
          status: 'ORDER_PLACED',
          timestamp: now,
          note: `${serviceLabel} order placed`,
        },
      ],
    });

    await order.save();

    // Notify ONLY eligible online riders (after DB commit succeeds)
    notifyOnlineRiders({
      title: order.isUrgent
        ? `⚡ URGENT ${serviceLabel} #${order.orderNumber}!`
        : `🛵 New ${serviceLabel} #${order.orderNumber}!`,
      body: `Order #${order.orderNumber} (${serviceLabel}) - ₹${order.fare}. Tap to accept!`,
      orderId: order._id,
      orderNumber: order.orderNumber,
      eligibleRiders,
    });

    // Notify Admin Supervisor
    sendAdminSupervisorAlert({
      title: `Order Placed #${order.orderNumber}`,
      body: `Order #${order.orderNumber} (${serviceLabel}) placed by ${order.customerName} - ₹${order.fare}`,
      data: {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_PLACED',
        eventTimestamp: now.toISOString(),
        status: 'ORDER_PLACED',
      },
    }).catch((e) => console.error('[Admin Alert Error]:', e.message));

    const whatsappTicket = formatWhatsAppTicket(order);

    return res.status(201).json({
      success: true,
      message: 'Order placed successfully',
      order,
      whatsappTicket,
    });
  } catch (error) {
    console.error('[Create Order Error]:', error);
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 2. Get Order by ID
exports.getOrderById = async (req, res) => {
  try {
    const order = await Order.findById(req.params.id).populate('assignedRider', 'name phone isOnline');
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }
    return res.status(200).json({ success: true, order });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 3. Get Orders for Customer Phone (Includes both Pick & Deliver/BuyForMe + Store Orders)
exports.getCustomerOrders = async (req, res) => {
  try {
    const { phone } = req.params;
    const cleanPhone = String(phone || '').replace(/\D/g, '').slice(-10);
    const queryPhone = cleanPhone ? { $regex: cleanPhone + '$' } : phone;

    const [v1Orders, storeOrders] = await Promise.all([
      Order.find({ customerPhone: queryPhone })
        .populate('assignedRider', 'name phone')
        .sort({ createdAt: -1 })
        .lean(),
      StoreOrder.find({ 'customer.phone': queryPhone })
        .sort({ createdAt: -1 })
        .lean(),
    ]);

    const mappedStoreOrders = storeOrders.map((so) => {
      const stRaw = String(so.status || 'PLACED');
      let mappedStatus = 'ORDER_PLACED';
      if (stRaw === 'ASSIGNED') mappedStatus = 'RIDER_ASSIGNED';
      else if (stRaw === 'PICKED_UP') mappedStatus = 'ON_THE_WAY';
      else if (stRaw === 'DELIVERED') mappedStatus = 'DELIVERED';
      else if (stRaw === 'CANCELLED') mappedStatus = 'CANCELLED';

      const itemsList = (so.items || []).map((i) => {
        const w =
          i.weightKey && i.weightKey !== 'std'
            ? i.weightKey
            : i.unitLabel && i.unitLabel !== 'Standard'
              ? i.unitLabel
              : '';
        return `${i.qty || 1}x ${i.name}${w ? ` (${w})` : ''}`;
      });

      return {
        _id: so._id,
        orderNumber: so.orderNumber,
        customerName: so.customer?.name || 'Customer',
        customerPhone: so.customer?.phone || '',
        orderType: 'BUY_FOR_ME',
        category: 'Store Order',
        itemsList,
        shopName: so.shopName || 'Partner Store',
        budget: so.pricing?.itemsTotal || 0,
        isUrgent: false,
        pickupAddress: so.shopName || 'Partner Store',
        dropAddress: so.customer?.address || 'Melapalayam',
        status: mappedStatus,
        assignedRider:
          so.rider && so.rider.name
            ? { _id: so.rider.riderId || '', name: so.rider.name, phone: so.rider.phone || '' }
            : null,
        deliveryPin: so.customerDeliveryPin || '0000',
        isOtpBypassed: false,
        estimatedDistanceKm: so.pricing?.distanceKm || 1.5,
        fare: so.pricing?.grandTotal || 0,
        paymentMode: so.paymentMethod || 'Cash on Delivery',
        createdAt: so.createdAt,
        completedAt: so.deliveredAt || null,
      };
    });

    const orders = [...v1Orders, ...mappedStoreOrders].sort(
      (a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime()
    );

    return res.status(200).json({ success: true, orders });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 3b. Get All Ongoing Active Orders for Customer Phone
exports.getCustomerActiveOrder = async (req, res) => {
  try {
    const { phone } = req.params;
    const cleanPhone = String(phone || '').replace(/\D/g, '').slice(-10);
    const queryPhone = cleanPhone ? { $regex: cleanPhone + '$' } : phone;
    const activeOrders = await Order.find({
      customerPhone: queryPhone,
      status: { $in: ['ORDER_PLACED', 'RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY'] },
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

// 3c. Get All Active V1 Orders Assigned to a Rider
exports.getRiderActiveOrders = async (req, res) => {
  try {
    const { riderId } = req.params;
    const orders = await Order.find({
      assignedRider: riderId,
      status: { $in: V1_ACTIVE_STATUSES },
    })
      .populate('assignedRider', 'name phone')
      .sort({ createdAt: -1 });

    return res.status(200).json({
      success: true,
      count: orders.length,
      orders,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 4. Get Available Orders for Riders
exports.getAvailableOrders = async (req, res) => {
  try {
    const orders = await Order.find({
      status: 'ORDER_PLACED',
      assignedRider: null,
    }).sort({ createdAt: -1 });

    return res.status(200).json({ success: true, count: orders.length, orders });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 5. Atomic Order Lock (Claim Order)
exports.claimOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { riderId } = req.body;

    if (!riderId) {
      return res.status(400).json({ success: false, message: 'riderId is required' });
    }

    const rider = await Rider.findById(riderId);
    if (!rider) {
      return res.status(404).json({ success: false, message: 'Rider not found' });
    }
    if (rider.isTemporarilyStopped) {
      return res.status(403).json({ success: false, message: 'Your rider account is temporarily stopped by Admin.' });
    }

    const [activeCount, maxCap] = await Promise.all([
      getRiderActiveOrderCount(riderId),
      getMaxActiveOrdersPerRider(),
    ]);
    if (activeCount >= maxCap) {
      return res.status(409).json({
        success: false,
        message: `Active order capacity reached (${activeCount}/${maxCap}). Deliver an active order before claiming another.`,
      });
    }

    const now = new Date();
    // Atomic find-and-update to prevent race condition when two riders tap simultaneously
    const order = await Order.findOneAndUpdate(
      {
        _id: orderId,
        assignedRider: null,
        status: 'ORDER_PLACED',
      },
      {
        $set: {
          assignedRider: riderId,
          status: 'RIDER_ASSIGNED',
          assignedAt: now,
        },
        $push: {
          timeline: {
            event: 'RIDER_ASSIGNED',
            status: 'RIDER_ASSIGNED',
            timestamp: now,
            note: `Assigned to ${rider.name} (${rider.phone})`,
          },
        },
      },
      { new: true }
    ).populate('assignedRider', 'name phone');

    if (!order) {
      return res.status(409).json({
        success: false,
        message: 'Order has already been claimed by another rider or is no longer available.',
      });
    }

    // Trigger High-Priority FCM push notification to Customer with Direct Phone Call action
    const customerToken = await resolveCustomerToken(order);
    if (customerToken) {
      sendMilestoneNotification({
        token: customerToken,
        title: `🛵 Rider Assigned (#${order.orderNumber})`,
        body: `Your order #${order.orderNumber} has been assigned to a rider. ${rider.name} (${rider.phone}) is on the way to pickup.`,
        data: {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          status: 'RIDER_ASSIGNED',
          callerPhone: rider.phone,
        },
        orderId: order._id,
        orderNumber: order.orderNumber,
        eventKey: `${order._id}_RIDER_ASSIGNED`,
        recipientPhone: order.customerPhone,
      }).catch((err) => console.error('[Customer Claim Notification Error]:', err.message));
    }

    sendAdminSupervisorAlert({
      title: `Rider Assigned #${order.orderNumber}`,
      body: `Order #${order.orderNumber} assigned to ${rider.name} (${rider.phone})`,
      data: {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        eventType: 'RIDER_ASSIGNED',
        eventTimestamp: now.toISOString(),
        status: 'RIDER_ASSIGNED',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Order locked and assigned successfully',
      order,
    });
  } catch (error) {
    console.error('[Claim Order Error]:', error);
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 6. Update Milestone Status ('ITEM_PURCHASED' | 'ON_THE_WAY')
exports.updateMilestone = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { status, riderId } = req.body;

    const validMilestones = ['ITEM_PURCHASED', 'ON_THE_WAY'];
    if (!validMilestones.includes(status)) {
      return res.status(400).json({ success: false, message: `Invalid status. Must be one of: ${validMilestones.join(', ')}` });
    }

    const order = await Order.findOne({ _id: orderId, assignedRider: riderId }).populate('assignedRider', 'name phone');
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found or not assigned to this rider' });
    }

    const now = new Date();
    order.status = status;
    if (status === 'ITEM_PURCHASED' && !order.pickedUpAt) {
      order.pickedUpAt = now;
    }
    if (status === 'ON_THE_WAY' && !order.outForDeliveryAt) {
      order.outForDeliveryAt = now;
    }
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: status,
      status,
      timestamp: now,
      note: status === 'ITEM_PURCHASED' ? 'Order picked up by rider' : 'Rider out for delivery',
    });
    await order.save();

    const title = status === 'ITEM_PURCHASED'
      ? `🛍️ Order #${order.orderNumber} Picked Up!`
      : `🚀 Order #${order.orderNumber} On The Way!`;
    const riderName = order.assignedRider ? order.assignedRider.name : 'Rider';
    const riderPhone = order.assignedRider ? order.assignedRider.phone : '';
    const body =
      status === 'ITEM_PURCHASED'
        ? `Your order #${order.orderNumber} has been picked up. Please wait for delivery.`
        : `${riderName} is on the way for #${order.orderNumber}. Please keep your 4-digit PIN ready: ${order.deliveryPin}`;

    const customerToken = await resolveCustomerToken(order);
    if (customerToken) {
      sendMilestoneNotification({
        token: customerToken,
        title,
        body,
        data: {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          status,
          callerPhone: riderPhone,
        },
        orderId: order._id,
        orderNumber: order.orderNumber,
        eventKey: `${order._id}_${status}`,
        recipientPhone: order.customerPhone,
      }).catch((err) => console.error('[Customer Milestone Notification Error]:', err.message));
    }

    sendAdminSupervisorAlert({
      title: `${status === 'ITEM_PURCHASED' ? 'Order Picked Up' : 'Out for Delivery'} #${order.orderNumber}`,
      body: `Order #${order.orderNumber} updated to ${status} by ${riderName}`,
      data: {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        eventType: status,
        eventTimestamp: now.toISOString(),
        status,
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: `Status updated to ${status}`,
      order,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 7. Complete Delivery (with OTP Verification or Optional Emergency Bypass)
exports.completeDelivery = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { riderId, deliveryPin, isBypass, paymentMode } = req.body;

    const order = await Order.findOne({ _id: orderId, assignedRider: riderId }).populate('assignedRider', 'name phone');
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found or unauthorized rider' });
    }

    if (order.status === 'DELIVERED') {
      return res.status(400).json({ success: false, message: 'Order is already marked as DELIVERED' });
    }

    // Verify PIN unless Emergency Bypass is flagged
    if (!isBypass) {
      if (!deliveryPin || deliveryPin.trim() !== order.deliveryPin) {
        return res.status(400).json({
          success: false,
          message: 'Incorrect 4-digit Delivery PIN. Please ask customer for their PIN.',
        });
      }
    }

    const rawPayMode = (paymentMode || '').toString().trim().toUpperCase();
    if (rawPayMode !== 'CASH' && rawPayMode !== 'UPI') {
      return res.status(400).json({
        success: false,
        message: 'Please select payment method (Cash or UPI) before completing delivery.',
      });
    }
    const cleanPaymentMode = rawPayMode === 'UPI' ? 'UPI' : 'Cash';
    const isUpi = cleanPaymentMode === 'UPI';

    const now = new Date();
    order.status = 'DELIVERED';
    order.isOtpBypassed = Boolean(isBypass);
    order.paymentMode = cleanPaymentMode;
    order.paymentConfirmedAt = now;
    order.paymentConfirmedByRiderId = riderId;
    order.completedAt = now;
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'DELIVERED',
      status: 'DELIVERED',
      timestamp: now,
      note: `${isBypass ? 'Delivered (OTP bypassed)' : 'Delivered with verified PIN'} • Payment: ${cleanPaymentMode}`,
    });
    await order.save();

    // Increment Rider Stats (Total Deliveries + Earnings + Today metrics + Cash/UPI breakdown)
    await Rider.findByIdAndUpdate(riderId, {
      $inc: {
        totalDeliveries: 1,
        totalOrders: 1,
        totalEarnings: order.fare,
        todayOrders: 1,
        todayEarnings: order.fare,
        cashEarnings: isUpi ? 0 : order.fare,
        upiEarnings: isUpi ? order.fare : 0,
        todayCashOrders: isUpi ? 0 : 1,
        todayUpiOrders: isUpi ? 1 : 0,
      },
      $set: {
        lastActiveDate: now,
      },
    });

    // Notify Customer of successful completion
    const customerToken = await resolveCustomerToken(order);
    if (customerToken) {
      await sendMilestoneNotification({
        token: customerToken,
        title: `✅ Order #${order.orderNumber} Delivered!`,
        body: `Your order #${order.orderNumber} has been delivered successfully.`,
        data: {
          orderId: order._id.toString(),
          orderNumber: order.orderNumber,
          status: 'DELIVERED',
          callerPhone: order.assignedRider ? order.assignedRider.phone : '',
        },
        orderId: order._id,
        orderNumber: order.orderNumber,
        eventKey: `${order._id}_DELIVERED`,
        recipientPhone: order.customerPhone,
      }).catch((err) => console.error('[Customer Delivered Notification Error]:', err.message));
    }

    sendAdminSupervisorAlert({
      title: `Order Delivered #${order.orderNumber}`,
      body: `Order #${order.orderNumber} delivered by ${order.assignedRider?.name || 'Rider'} (${cleanPaymentMode} • ₹${order.fare})`,
      data: {
        orderId: order._id.toString(),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_DELIVERED',
        eventTimestamp: now.toISOString(),
        status: 'DELIVERED',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: isBypass ? 'Order completed via Emergency Bypass' : 'Order delivered successfully with verified PIN',
      order,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 8. Cancellation Rules (Rider can close anytime before DELIVERED with confirmation)
exports.cancelOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { reason, phone, isRider, riderId } = req.body;

    const order = await Order.findById(orderId).populate('assignedRider', 'name phone fcmToken');
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (order.status === 'DELIVERED') {
      return res.status(400).json({
        success: false,
        message: 'Order is already marked as DELIVERED and cannot be cancelled.',
      });
    }

    // Customer cancellation locked if items already purchased; Rider can close anytime before DELIVERED
    const isRiderAction = Boolean(isRider) || (riderId && order.assignedRider && order.assignedRider._id.toString() === riderId.toString());
    if (!isRiderAction) {
      const customerLockedStatuses = ['ITEM_PURCHASED', 'ON_THE_WAY'];
      if (customerLockedStatuses.includes(order.status)) {
        return res.status(400).json({
          success: false,
          message: 'Cancellation locked! The rider has already purchased/picked up items. Please contact rider directly.',
        });
      }
    }

    const now = new Date();
    order.status = 'CANCELLED';
    order.cancelledAt = now;
    order.cancellationReason = reason || (isRiderAction ? 'Closed / Cancelled by rider' : 'Cancelled by customer');
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'CANCELLED',
      status: 'CANCELLED',
      timestamp: now,
      note: order.cancellationReason,
    });
    await order.save();

    // Notify ONLY the picked/assigned rider if customer cancelled
    if (!isRiderAction && order.assignedRider) {
      try {
        let riderToken = order.assignedRider.fcmToken;
        if (!riderToken || riderToken.trim().length < 10) {
          const fullRider = await Rider.findById(order.assignedRider._id).select('fcmToken phone');
          if (fullRider && fullRider.fcmToken) riderToken = fullRider.fcmToken;
        }
        if (!riderToken && order.assignedRider.phone) {
          const dev = await Device.findOne({ phone: order.assignedRider.phone, role: 'RIDER', notificationsEnabled: true });
          if (dev && dev.fcmToken) riderToken = dev.fcmToken;
        }
        if (riderToken) {
          sendMilestoneNotification({
            token: riderToken,
            title: '❌ Order Cancelled by Customer',
            body: `Order #${order.orderNumber} was cancelled by the customer.`,
            data: {
              orderId: order._id.toString(),
              orderNumber: order.orderNumber,
              status: 'CANCELLED',
              isRider: 'true',
            },
            orderId: order._id,
            recipientPhone: order.assignedRider.phone,
          }).catch((err) => console.error('[Rider Cancel Alert Error]:', err.message));
        }
      } catch (err) {
        console.error('[Rider Token Resolution on Cancel Error]:', err.message);
      }
    }

    // Send notification to customer if rider closed the order
    if (isRiderAction) {
      try {
        const customerToken = await resolveCustomerToken(order);
        if (customerToken) {
          await sendMilestoneNotification({
            token: customerToken,
            title: '⚠️ Order Closed by Rider',
            body: 'Order #' + order.orderNumber + ' was closed by rider: ' + order.cancellationReason + '. You may re-order or contact support.',
            data: {
              orderId: order._id.toString(),
              orderNumber: order.orderNumber,
              status: 'CANCELLED',
              reason: order.cancellationReason,
            },
            orderId: order._id,
            recipientPhone: order.customerPhone,
          });
        }
      } catch (fcmErr) {
        console.error('[FCM Notification Error on Cancel]:', fcmErr);
      }
    }

    // Notify Admin Supervisor
    sendAdminSupervisorAlert({
      title: isRiderAction ? 'Order Closed by Rider' : 'Order Cancelled by Customer',
      body: `Order #${order.orderNumber} was cancelled (${order.cancellationReason}).`,
      data: { orderId: order._id.toString(), status: 'CANCELLED' },
    }).catch((e) => console.error('[Admin Alert Error]:', e.message));

    return res.status(200).json({
      success: true,
      message: 'Order cancelled successfully',
      order,
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// 9. Submit Customer Post-Order Feedback (Delivered or Cancelled)
exports.submitOrderFeedback = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { rating, comment, customerPhone, riderName, riderPhone, orderStatus } = req.body;

    const order = await Order.findById(orderId).populate('assignedRider', 'name phone');
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    const resolvedOrderNumber = order.orderNumber || 'MPM-ORD';
    const resolvedCustomerPhone = (customerPhone || order.customerPhone || '').trim();
    const resolvedRiderName = riderName || (order.assignedRider ? order.assignedRider.name : 'Unassigned Rider');
    const resolvedRiderPhone = riderPhone || (order.assignedRider ? order.assignedRider.phone : '');
    const resolvedRating = Math.max(1, Math.min(5, parseInt(rating, 10) || 5));
    const resolvedComment = (comment || '').trim();
    const resolvedStatus = orderStatus || order.status || 'DELIVERED';

    const feedback = await Feedback.create({
      orderId: order._id,
      orderNumber: resolvedOrderNumber,
      customerPhone: resolvedCustomerPhone,
      riderName: resolvedRiderName,
      riderPhone: resolvedRiderPhone,
      rating: resolvedRating,
      comment: resolvedComment,
      orderStatus: resolvedStatus,
    });

    // Notify Admin Supervisor with full feedback details
    const stars = '⭐'.repeat(resolvedRating);
    sendAdminSupervisorAlert({
      title: `${stars} Customer Feedback (#${resolvedOrderNumber})`,
      body: `Customer (${resolvedCustomerPhone || 'Guest'}) rated ${resolvedRating}★: "${resolvedComment || 'No comment'}". Rider: ${resolvedRiderName}. Status: ${resolvedStatus}.`,
      data: {
        type: 'CUSTOMER_FEEDBACK',
        orderId: order._id.toString(),
        orderNumber: resolvedOrderNumber,
        rating: String(resolvedRating),
        comment: resolvedComment,
        riderName: resolvedRiderName,
        customerPhone: resolvedCustomerPhone,
        status: resolvedStatus,
      },
    }).catch((err) => console.error('[Supervisor Feedback Alert Error]:', err.message));

    return res.status(201).json({
      success: true,
      message: 'Thank you for your valuable feedback!',
      feedback,
    });
  } catch (error) {
    console.error('[Submit Feedback Error]:', error);
    return res.status(500).json({ success: false, message: error.message });
  }
};
