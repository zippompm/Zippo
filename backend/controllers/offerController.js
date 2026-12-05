const Offer = require('../models/Offer');
const StoreShop = require('../models/StoreShop');
const Device = require('../models/Device');
const Broadcast = require('../models/Broadcast');
const cacheManager = require('../utils/cacheManager');
const { sendBroadcastNotification } = require('../services/fcmService');

const OFFERS_CACHE_KEY = 'store_active_offers';

async function broadcastOfferPush(offer) {
  try {
    const devices = await Device.find({
      notificationsEnabled: true,
      fcmToken: { $exists: true, $ne: null },
    })
      .select('fcmToken')
      .lean();

    const uniqueTokens = [...new Set(devices.map((d) => d.fcmToken).filter(Boolean))];
    const title = `${offer.badgeText} at ${offer.shopName}! 🎉`;
    const body = offer.subtitle
      ? `${offer.title} — ${offer.subtitle}`
      : `${offer.title} — Tap to grab discounted items before it ends!`;

    const result = await sendBroadcastNotification({
      tokens: uniqueTokens,
      title,
      body,
      data: {
        type: 'SHOP_OFFER',
        offerId: String(offer._id),
        shopId: offer.shopId,
        badgeText: offer.badgeText,
        timestamp: new Date().toISOString(),
      },
    });

    await Broadcast.create({
      title,
      message: body,
      target: 'ALL',
      type: 'OFFER',
      totalRecipients: uniqueTokens.length,
      successCount: result?.successCount || 0,
    }).catch(() => {});

    return {
      sent: true,
      totalRecipients: uniqueTokens.length,
      successCount: result?.successCount || 0,
    };
  } catch (err) {
    console.error('[Offer Push Error]:', err.message);
    return { sent: false, error: err.message };
  }
}

function normalizeOfferProducts(rawProducts, shopProducts = []) {
  const byId = new Map(shopProducts.map((p) => [String(p.id), p]));
  const list = Array.isArray(rawProducts) ? rawProducts : [];
  const normalized = [];

  for (const item of list) {
    const pid = String(item.productId || item.id || '').trim();
    if (!pid) continue;
    const shopProd = byId.get(pid);
    const originalPrice = Number(
      item.originalPrice ?? (shopProd ? (shopProd.userPrice || shopProd.price) : 0)
    );
    const offerPrice = Number(item.offerPrice);
    if (!Number.isFinite(offerPrice) || offerPrice < 0) continue;

    normalized.push({
      productId: pid,
      productName: String(item.productName || (shopProd ? shopProd.name : pid)).trim(),
      subCategory: String(item.subCategory || (shopProd ? shopProd.subCategory : 'General')).trim(),
      unitLabel: String(item.unitLabel || (shopProd ? shopProd.unitLabel : 'Standard')).trim(),
      imgUrl: String(item.imgUrl || (shopProd ? shopProd.imgUrl : '')),
      originalPrice: Number.isFinite(originalPrice) && originalPrice > 0 ? originalPrice : offerPrice,
      offerPrice,
    });
  }
  return normalized;
}

/**
 * Public: Get currently active offers for Customer App
 * GET /api/store/offers
 */
exports.getActiveOffers = async (req, res) => {
  try {
    res.set('Cache-Control', 'public, max-age=30, stale-while-revalidate=60');
    const cached = cacheManager.get(OFFERS_CACHE_KEY);
    if (cached) {
      return res.status(200).json(cached);
    }

    const now = new Date();
    const offers = await Offer.find({
      isActive: true,
      startDate: { $lte: now },
      endDate: { $gte: now },
    })
      .sort({ createdAt: -1 })
      .lean();

    const payload = {
      success: true,
      count: offers.length,
      offers,
    };

    cacheManager.set(OFFERS_CACHE_KEY, payload, 30);
    res.status(200).json(payload);
  } catch (err) {
    console.error('[getActiveOffers Error]:', err);
    res.status(500).json({ success: false, message: 'Failed to load offers.' });
  }
};

/**
 * Admin: List all offers
 * GET /api/admin/offers
 */
exports.getAllOffersAdmin = async (req, res) => {
  try {
    const offers = await Offer.find({}).sort({ createdAt: -1 }).lean();
    res.status(200).json({ success: true, count: offers.length, offers });
  } catch (err) {
    console.error('[getAllOffersAdmin Error]:', err);
    res.status(500).json({ success: false, message: 'Failed to load offers.' });
  }
};

/**
 * Admin: Create offer & trigger FCM push if active
 * POST /api/admin/offers
 */
exports.createOfferAdmin = async (req, res) => {
  try {
    const {
      shopId,
      title,
      subtitle = '',
      badgeText,
      startDate,
      endDate,
      isActive = true,
      products = [],
      sendPush = true,
    } = req.body;

    if (!shopId || !title || !badgeText || !startDate || !endDate) {
      return res.status(400).json({
        success: false,
        message: 'shopId, title, badgeText, startDate, and endDate are required.',
      });
    }

    const shop = await StoreShop.findOne({ shopId: String(shopId).trim() }).lean();
    if (!shop) {
      return res.status(404).json({ success: false, message: 'Selected shop not found.' });
    }

    const start = new Date(startDate);
    const end = new Date(endDate);
    if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime()) || end <= start) {
      return res.status(400).json({
        success: false,
        message: 'Expiry date/time must be after start date/time.',
      });
    }

    const normalizedProducts = normalizeOfferProducts(products, shop.products || []);
    if (normalizedProducts.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Select at least one product with a valid offer price.',
      });
    }

    const offer = await Offer.create({
      shopId: shop.shopId,
      shopName: shop.name,
      shopCoverUrl: shop.coverUrl || '',
      shopCategory: shop.category || '',
      shopLandmark: shop.landmark || shop.area || '',
      title: String(title).trim(),
      subtitle: String(subtitle || '').trim(),
      badgeText: String(badgeText).trim(),
      startDate: start,
      endDate: end,
      isActive: Boolean(isActive),
      products: normalizedProducts,
    });

    cacheManager.del(OFFERS_CACHE_KEY);

    let pushResult = null;
    if (offer.isActive && sendPush !== false) {
      pushResult = await broadcastOfferPush(offer);
      offer.pushSentAt = new Date();
      await offer.save().catch(() => {});
    }

    res.status(201).json({
      success: true,
      message: 'Offer created successfully.',
      offer,
      pushResult,
    });
  } catch (err) {
    console.error('[createOfferAdmin Error]:', err);
    res.status(500).json({ success: false, message: err.message || 'Failed to create offer.' });
  }
};

/**
 * Admin: Update offer (details, products, or active toggle)
 * PATCH /api/admin/offers/:id
 */
exports.updateOfferAdmin = async (req, res) => {
  try {
    const offer = await Offer.findById(req.params.id);
    if (!offer) {
      return res.status(404).json({ success: false, message: 'Offer not found.' });
    }

    const wasActive = offer.isActive;
    const {
      shopId,
      title,
      subtitle,
      badgeText,
      startDate,
      endDate,
      isActive,
      products,
      triggerPush,
    } = req.body;

    let targetShop = null;
    if (shopId && shopId !== offer.shopId) {
      targetShop = await StoreShop.findOne({ shopId: String(shopId).trim() }).lean();
      if (!targetShop) {
        return res.status(404).json({ success: false, message: 'Selected shop not found.' });
      }
      offer.shopId = targetShop.shopId;
      offer.shopName = targetShop.name;
      offer.shopCoverUrl = targetShop.coverUrl || '';
      offer.shopCategory = targetShop.category || '';
      offer.shopLandmark = targetShop.landmark || targetShop.area || '';
    } else if (Array.isArray(products)) {
      targetShop = await StoreShop.findOne({ shopId: offer.shopId }).lean();
    }

    if (title !== undefined) offer.title = String(title).trim();
    if (subtitle !== undefined) offer.subtitle = String(subtitle).trim();
    if (badgeText !== undefined) offer.badgeText = String(badgeText).trim();
    if (startDate !== undefined) offer.startDate = new Date(startDate);
    if (endDate !== undefined) offer.endDate = new Date(endDate);
    if (isActive !== undefined) offer.isActive = Boolean(isActive);

    if (offer.endDate <= offer.startDate) {
      return res.status(400).json({
        success: false,
        message: 'Expiry date/time must be after start date/time.',
      });
    }

    if (Array.isArray(products)) {
      const normalized = normalizeOfferProducts(products, targetShop?.products || []);
      if (normalized.length === 0) {
        return res.status(400).json({
          success: false,
          message: 'Select at least one product with a valid offer price.',
        });
      }
      offer.products = normalized;
    }

    await offer.save();
    cacheManager.del(OFFERS_CACHE_KEY);

    let pushResult = null;
    const newlyActivated = !wasActive && offer.isActive;
    if ((newlyActivated || triggerPush === true) && offer.isActive) {
      pushResult = await broadcastOfferPush(offer);
      offer.pushSentAt = new Date();
      await offer.save().catch(() => {});
    }

    res.status(200).json({
      success: true,
      message: 'Offer updated successfully.',
      offer,
      pushResult,
    });
  } catch (err) {
    console.error('[updateOfferAdmin Error]:', err);
    res.status(500).json({ success: false, message: err.message || 'Failed to update offer.' });
  }
};

/**
 * Admin: Delete offer
 * DELETE /api/admin/offers/:id
 */
exports.deleteOfferAdmin = async (req, res) => {
  try {
    const deleted = await Offer.findByIdAndDelete(req.params.id);
    if (!deleted) {
      return res.status(404).json({ success: false, message: 'Offer not found.' });
    }
    cacheManager.del(OFFERS_CACHE_KEY);
    res.status(200).json({ success: true, message: 'Offer deleted.' });
  } catch (err) {
    console.error('[deleteOfferAdmin Error]:', err);
    res.status(500).json({ success: false, message: 'Failed to delete offer.' });
  }
};
