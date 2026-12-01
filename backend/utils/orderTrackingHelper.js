const DEFAULT_DELAY_THRESHOLDS = {
  waitingMinutes: 10,
  pickupMinutes: 25,
  deliveryMinutes: 30,
  totalMinutes: 60,
};

function toValidDate(val) {
  if (!val) return null;
  const d = new Date(val);
  return Number.isNaN(d.getTime()) ? null : d;
}

function diffMinutes(start, end) {
  if (!start || !end) return null;
  const ms = end.getTime() - start.getTime();
  return Math.max(0, Math.round(ms / 60000));
}

function resolveThresholds(raw) {
  return {
    waitingMinutes: Number(raw?.waitingMinutes) > 0 ? Number(raw.waitingMinutes) : DEFAULT_DELAY_THRESHOLDS.waitingMinutes,
    pickupMinutes: Number(raw?.pickupMinutes) > 0 ? Number(raw.pickupMinutes) : DEFAULT_DELAY_THRESHOLDS.pickupMinutes,
    deliveryMinutes: Number(raw?.deliveryMinutes) > 0 ? Number(raw.deliveryMinutes) : DEFAULT_DELAY_THRESHOLDS.deliveryMinutes,
    totalMinutes: Number(raw?.totalMinutes) > 0 ? Number(raw.totalMinutes) : DEFAULT_DELAY_THRESHOLDS.totalMinutes,
  };
}

/**
 * Builds authoritative chronological stages & stage durations from backend timestamps.
 * Never fabricates missing timestamps.
 */
function buildOrderTracking(doc, source, rawThresholds = null, now = new Date()) {
  const thresholds = resolveThresholds(rawThresholds);
  const isStore = source === 'STORE';
  const status = doc.status || (isStore ? 'PLACED' : 'ORDER_PLACED');

  const placedAt = toValidDate(doc.placedAt || doc.createdAt);
  const assignedAt = toValidDate(isStore ? doc.rider?.assignedAt : doc.assignedAt);
  const pickedUpAt = toValidDate(
    isStore ? (doc.pickedUpAt || doc.handover?.handoverTimestamp) : doc.pickedUpAt
  );
  const outForDeliveryAt = toValidDate(isStore ? null : doc.outForDeliveryAt);
  const deliveredAt = toValidDate(isStore ? doc.deliveredAt : doc.completedAt);
  const cancelledAt = toValidDate(doc.cancelledAt);
  const cancellationReason = doc.cancellationReason || '';

  const riderName = isStore
    ? (doc.rider?.name || null)
    : (doc.assignedRider?.name || null);
  const riderPhone = isStore
    ? (doc.rider?.phone || null)
    : (doc.assignedRider?.phone || null);

  const isDelivered = status === 'DELIVERED';
  const isCancelled = status === 'CANCELLED';
  const isAssignedOrBeyond = isStore
    ? ['ASSIGNED', 'PICKED_UP', 'DELIVERED'].includes(status)
    : ['RIDER_ASSIGNED', 'ITEM_PURCHASED', 'ON_THE_WAY', 'DELIVERED'].includes(status);
  const isPickedUpOrBeyond = isStore
    ? ['PICKED_UP', 'DELIVERED'].includes(status)
    : ['ITEM_PURCHASED', 'ON_THE_WAY', 'DELIVERED'].includes(status);
  const isOutForDeliveryOrBeyond = !isStore && ['ON_THE_WAY', 'DELIVERED'].includes(status);

  // Determine current active stage key
  let currentStage = 'PLACED';
  if (isCancelled) currentStage = 'CANCELLED';
  else if (isDelivered) currentStage = 'DELIVERED';
  else if (isOutForDeliveryOrBeyond) currentStage = 'OUT_FOR_DELIVERY';
  else if (isPickedUpOrBeyond) currentStage = 'PICKED_UP';
  else if (isAssignedOrBeyond) currentStage = 'ASSIGNED';

  // Build chronological stages matching Customer Live Tracking terminology
  const stages = [
    {
      key: 'PLACED',
      title: 'Order Placed',
      subtitle: doc.orderNumber ? `Order #${doc.orderNumber}` : 'Order placed by customer',
      state: isCancelled && !placedAt ? 'pending' : (currentStage === 'PLACED' ? 'current' : 'completed'),
      timestamp: placedAt ? placedAt.toISOString() : null,
    },
    {
      key: 'ASSIGNED',
      title: 'Rider Claimed & Assigned',
      subtitle: riderName ? `${riderName}${riderPhone ? ` (${riderPhone})` : ''}` : 'Awaiting nearest rider claim',
      state: isAssignedOrBeyond
        ? (currentStage === 'ASSIGNED' ? 'current' : 'completed')
        : (isCancelled ? 'skipped' : 'pending'),
      timestamp: assignedAt ? assignedAt.toISOString() : null,
    },
    {
      key: 'PICKED_UP',
      title: 'Item Purchased / Picked',
      subtitle: isStore ? `Picked up from ${doc.shopName || 'shop'}` : 'Picked up from merchant / pickup point',
      state: isPickedUpOrBeyond
        ? (currentStage === 'PICKED_UP' ? 'current' : 'completed')
        : (isCancelled ? 'skipped' : 'pending'),
      timestamp: pickedUpAt ? pickedUpAt.toISOString() : null,
    },
  ];

  // Include Out for Delivery stage if supported/recorded in V1 workflow
  if (!isStore && (outForDeliveryAt || status === 'ON_THE_WAY')) {
    stages.push({
      key: 'OUT_FOR_DELIVERY',
      title: 'Out for Delivery',
      subtitle: 'Heading to customer drop location',
      state: isOutForDeliveryOrBeyond
        ? (currentStage === 'OUT_FOR_DELIVERY' ? 'current' : 'completed')
        : (isCancelled ? 'skipped' : 'pending'),
      timestamp: outForDeliveryAt ? outForDeliveryAt.toISOString() : null,
    });
  }

  stages.push({
    key: 'DELIVERED',
    title: 'Delivered to Hand',
    subtitle: isDelivered ? 'Completed & verified' : 'Pending delivery',
    state: isDelivered ? 'completed' : (isCancelled ? 'skipped' : 'pending'),
    timestamp: deliveredAt ? deliveredAt.toISOString() : null,
  });

  if (isCancelled) {
    stages.push({
      key: 'CANCELLED',
      title: 'Order Cancelled',
      subtitle: cancellationReason || 'Order cancelled',
      state: 'cancelled',
      timestamp: cancelledAt ? cancelledAt.toISOString() : null,
    });
  }

  // Stage durations (minutes): live elapsed time for active current stage, exact diff for completed stages, null if missing timestamps
  const waitingMinutes = assignedAt
    ? diffMinutes(placedAt, assignedAt)
    : (!isCancelled && !isDelivered && currentStage === 'PLACED' && placedAt ? diffMinutes(placedAt, now) : null);

  const pickupMinutes = pickedUpAt
    ? diffMinutes(assignedAt, pickedUpAt)
    : (!isCancelled && !isDelivered && currentStage === 'ASSIGNED' && assignedAt ? diffMinutes(assignedAt, now) : null);

  const deliveryMinutes = deliveredAt
    ? diffMinutes(pickedUpAt, deliveredAt)
    : (!isCancelled && !isDelivered && (currentStage === 'PICKED_UP' || currentStage === 'OUT_FOR_DELIVERY') && pickedUpAt
        ? diffMinutes(pickedUpAt, now)
        : null);

  const totalEnd = deliveredAt || cancelledAt || (!isCancelled && !isDelivered ? now : null);
  const totalMinutes = placedAt && totalEnd ? diffMinutes(placedAt, totalEnd) : null;

  const durations = {
    waiting: waitingMinutes !== null
      ? { minutes: waitingMinutes, isLive: !assignedAt && !isCancelled && !isDelivered, isDelayed: waitingMinutes > thresholds.waitingMinutes, threshold: thresholds.waitingMinutes }
      : null,
    pickup: pickupMinutes !== null
      ? { minutes: pickupMinutes, isLive: !pickedUpAt && !isCancelled && !isDelivered, isDelayed: pickupMinutes > thresholds.pickupMinutes, threshold: thresholds.pickupMinutes }
      : null,
    delivery: deliveryMinutes !== null
      ? { minutes: deliveryMinutes, isLive: !deliveredAt && !isCancelled, isDelayed: deliveryMinutes > thresholds.deliveryMinutes, threshold: thresholds.deliveryMinutes }
      : null,
    total: totalMinutes !== null
      ? { minutes: totalMinutes, isLive: !deliveredAt && !cancelledAt, isDelayed: totalMinutes > thresholds.totalMinutes, threshold: thresholds.totalMinutes }
      : null,
  };

  const hasDelay = Boolean(
    durations.waiting?.isDelayed ||
      durations.pickup?.isDelayed ||
      durations.delivery?.isDelayed ||
      durations.total?.isDelayed
  );

  return {
    orderId: doc._id,
    orderNumber: doc.orderNumber,
    source,
    status,
    riderName,
    riderPhone,
    timestamps: {
      placedAt: placedAt ? placedAt.toISOString() : null,
      assignedAt: assignedAt ? assignedAt.toISOString() : null,
      pickedUpAt: pickedUpAt ? pickedUpAt.toISOString() : null,
      outForDeliveryAt: outForDeliveryAt ? outForDeliveryAt.toISOString() : null,
      deliveredAt: deliveredAt ? deliveredAt.toISOString() : null,
      cancelledAt: cancelledAt ? cancelledAt.toISOString() : null,
    },
    cancellationReason: cancellationReason || null,
    stages,
    durations,
    hasDelay,
    thresholds,
    timeline: Array.isArray(doc.timeline) ? doc.timeline : [],
  };
}

module.exports = {
  DEFAULT_DELAY_THRESHOLDS,
  resolveThresholds,
  buildOrderTracking,
};
