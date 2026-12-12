const StoreShop = require('../models/StoreShop');
const StoreOrder = require('../models/StoreOrder');
const Offer = require('../models/Offer');
const Rider = require('../models/Rider');
const Device = require('../models/Device');
const AppSettings = require('../models/AppSettings');
const Counter = require('../models/Counter');
const {
  MELAPALAYAM_HUB_COORDS,
  getRoadDistanceKm,
  calculateDeliveryFeeForDistance,
  resolveZoneFeeByAddress,
} = require('../utils/distanceFeeHelper');
const {
  V2_ACTIVE_STATUSES,
  getMaxActiveOrdersPerRider,
  getRiderActiveOrderCount,
  findEligibleAvailableRiders,
} = require('../utils/riderCapacityHelper');
const cacheManager = require('../utils/cacheManager');
const cloudinaryService = require('../services/cloudinaryService');
const { calculateUserPrice, resolveUserPrice } = require('../utils/pricingHelper');
const {
  sendBroadcastNotification,
  sendMilestoneNotification,
  sendAdminSupervisorAlert,
} = require('../services/fcmService');

// 3+ Dummy UPI Scanners — rotates automatically every 10 UPI orders to avoid bank freeze
const DUMMY_UPI_SCANNERS = [
  {
    index: 0,
    id: 'zippo.mpm1@dummyupi',
    label: 'ZIPPO UPI Scanner #1 (Primary)',
    accountTag: 'Account 1 (0–9)',
  },
  {
    index: 1,
    id: 'zippo.mpm2@dummyupi',
    label: 'ZIPPO UPI Scanner #2 (Backup A)',
    accountTag: 'Account 2 (10–19)',
  },
  {
    index: 2,
    id: 'zippo.mpm3@dummyupi',
    label: 'ZIPPO UPI Scanner #3 (Backup B)',
    accountTag: 'Account 3 (20–29)',
  },
];

async function resolveCurrentUpiScanner() {
  const upiCount = await StoreOrder.countDocuments({
    paymentMethod: { $in: ['UPI', 'UPI on Delivery'] },
  });
  const slotIndex = Math.floor(upiCount / 10) % DUMMY_UPI_SCANNERS.length;
  const usedInSlot = upiCount % 10;
  return {
    scanner: DUMMY_UPI_SCANNERS[slotIndex],
    upiOrderCount: upiCount,
    usedInSlot,
    maxPerSlot: 10,
  };
}

async function notifyOnlineRidersStore({ title, body, orderId, orderNumber, shopName, eligibleRiders = null }) {
  try {
    const onlineRiders = Array.isArray(eligibleRiders)
      ? eligibleRiders
      : await Rider.find({ isOnline: true, isTemporarilyStopped: { $ne: true } }).select('fcmToken phone');
    if (onlineRiders.length === 0) return;
    const cleanPhones = onlineRiders
      .map((r) => (r.phone || '').replace(/\D/g, '').slice(-10))
      .filter(Boolean);

    const riderDevices = cleanPhones.length
      ? await Device.find({
          role: 'RIDER',
          notificationsEnabled: true,
          $or: [{ phone: { $in: onlineRiders.map((r) => r.phone).filter(Boolean) } }, { phone: { $in: cleanPhones } }],
        }).select('fcmToken')
      : [];

    const tokenSet = new Set();
    onlineRiders.forEach((r) => {
      if (r.fcmToken && r.fcmToken.trim().length > 10) tokenSet.add(r.fcmToken.trim());
    });
    riderDevices.forEach((d) => {
      if (d.fcmToken && d.fcmToken.trim().length > 10) tokenSet.add(d.fcmToken.trim());
    });

    const tokens = Array.from(tokenSet);
    if (tokens.length > 0) {
      await sendBroadcastNotification({
        tokens,
        title,
        body,
        data: {
          type: 'NEW_STORE_ORDER',
          orderId: String(orderId),
          orderNumber,
          shopName: shopName || '',
          isRider: 'true',
        },
      });
    }
  } catch (e) {
    console.error('[Store Rider FCM Error]:', e.message);
  }
}

async function notifyShopOwner(shopOrId, { title, body, orderId, orderNumber }) {
  try {
    const shop = typeof shopOrId === 'string'
      ? await StoreShop.findOne({ shopId: shopOrId }).select('fcmToken name shopId')
      : shopOrId;
    if (shop && shop.fcmToken && shop.fcmToken.trim().length > 10) {
      await sendMilestoneNotification({
        token: shop.fcmToken.trim(),
        title,
        body,
        data: {
          type: 'SHOP_ORDER_ALERT',
          orderId: String(orderId),
          orderNumber,
          shopId: shop.shopId,
          isShop: 'true',
        },
        orderId,
        orderNumber,
      });
    }
  } catch (e) {
    console.error('[Shop FCM Error]:', e.message);
  }
}

async function notifyCustomerStore(order, { title, body }) {
  try {
    let token = order.customerFcmToken;
    if (!token || token.trim().length < 10) {
      const cleanPhone = (order.customer?.phone || '').replace(/\D/g, '').slice(-10);
      if (cleanPhone) {
        const dev = await Device.findOne({
          $or: [{ phone: order.customer.phone }, { phone: cleanPhone }],
          notificationsEnabled: true,
        }).select('fcmToken');
        if (dev && dev.fcmToken) token = dev.fcmToken;
      }
    }
    if (token && token.trim().length > 10) {
      await sendMilestoneNotification({
        token: token.trim(),
        title,
        body,
        data: {
          type: 'STORE_ORDER_UPDATE',
          orderId: String(order._id),
          orderNumber: order.orderNumber,
          status: order.status,
        },
      });
    }
  } catch (e) {
    console.error('[Customer Store FCM Error]:', e.message);
  }
}

// Helper: Calculate IST (Indian Standard Time, UTC +5:30)
function getISTDate() {
  const now = new Date();
  const utc = now.getTime() + now.getTimezoneOffset() * 60000;
  return new Date(utc + 3600000 * 5.5);
}

// Helper: Parse HH:mm (or HH.mm) or HH:mm AM/PM to minutes from midnight
function parseTimeToMinutes(timeStr) {
  if (!timeStr) return 0;
  const clean = String(timeStr).trim().replace(/\./g, ':');
  const isPM = /pm/i.test(clean);
  const isAM = /am/i.test(clean);
  const numPart = clean.replace(/[^\d:]/g, '');
  const parts = numPart.split(':');
  let h = parseInt(parts[0], 10) || 0;
  const m = parseInt(parts[1], 10) || 0;
  if (isPM && h < 12) h += 12;
  if (isAM && h === 12) h = 0;
  return h * 60 + m;
}

function isWindowOpenNow(openStr, closeStr, currentMinutes) {
  const openMinutes = parseTimeToMinutes(openStr);
  const closeMinutes = parseTimeToMinutes(closeStr);
  if (closeMinutes >= openMinutes) {
    return currentMinutes >= openMinutes && currentMinutes <= closeMinutes;
  }
  return currentMinutes >= openMinutes || currentMinutes <= closeMinutes;
}

// Helper: Check whether a shop is currently open in IST
function checkIsShopOpen(shop) {
  if (shop.isManuallyClosed) return false;
  const ist = getISTDate();
  const currentMinutes = ist.getHours() * 60 + ist.getMinutes();

  // Recurring Sunday holiday
  if (shop.sundayHoliday && ist.getDay() === 0) {
    return false;
  }

  // Recurring Friday closure window (e.g. 12:00 PM – 2:30 PM Jummah prayer)
  if (
    ist.getDay() === 5 &&
    shop.fridayClosedStart &&
    shop.fridayClosedEnd &&
    isWindowOpenNow(shop.fridayClosedStart, shop.fridayClosedEnd, currentMinutes)
  ) {
    return false;
  }

  // Category-wise timings (e.g. Fresh Meat: Chicken, Mutton, Fish, Beef) take precedence over top single open/close
  if (shop.subCategoryTimings && typeof shop.subCategoryTimings === 'object') {
    const entries = shop.subCategoryTimings instanceof Map
      ? Array.from(shop.subCategoryTimings.values())
      : Object.values(shop.subCategoryTimings);
    const validEntries = entries.filter((e) => e && e.openTime && e.closeTime);
    if (validEntries.length > 0) {
      return validEntries.some((e) => isWindowOpenNow(e.openTime, e.closeTime, currentMinutes));
    }
  }

  if (!shop.openTime || !shop.closeTime) return true;
  return isWindowOpenNow(shop.openTime, shop.closeTime, currentMinutes);
}

// Helper: Ensure every product in a shop object has resolved userPrice (and variant userPrices)
function enrichShopProductsWithUserPrice(shop, { includeDisabled = false } = {}) {
  if (!shop) return shop;
  const rawProducts = includeDisabled
    ? (shop.products || [])
    : (shop.products || []).filter((prod) => !prod.isDisabled);
  return {
    ...shop,
    products: rawProducts.map((prod) => ({
      ...prod,
      userPrice: resolveUserPrice(prod),
      variants: Array.isArray(prod.variants)
        ? prod.variants.map((v) => ({
            ...v,
            userPrice: resolveUserPrice(v),
          }))
        : [],
    })),
  };
}

// Helper: Generate random 4-digit numeric PIN
function generate4DigitPin() {
  return Math.floor(1000 + Math.random() * 9000).toString();
}

// 1. Shop Owner Login
exports.shopLogin = async (req, res) => {
  try {
    const { username, password } = req.body;
    if (!password) {
      return res.status(400).json({ success: false, message: 'Shop password is required' });
    }

    const query = username && String(username).trim()
      ? { username: String(username).toLowerCase().trim(), password: String(password).trim() }
      : { password: String(password).trim() };

    const shop = await StoreShop.findOne(query);

    if (!shop) {
      return res.status(401).json({
        success: false,
        message: 'Invalid shop password. Please check your assigned shop code (e.g. b001).',
      });
    }

    const shopObj = enrichShopProductsWithUserPrice(shop.toObject());
    delete shopObj.password;
    shopObj.isOpenNow = checkIsShopOpen(shop);

    return res.status(200).json({
      success: true,
      message: `Welcome back, ${shop.name}!`,
      shop: shopObj,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 2. Get All Shops (with optional category filter & search)
// Protected by In-Memory High-Concurrency Cache (1,000+ users read from RAM in ~1ms)
// Auto-downgrade expired shop subscriptions back to NONE (priority 999)
async function syncExpiredSubscriptions() {
  try {
    const now = new Date();
    const res = await StoreShop.updateMany(
      {
        subscriptionPlan: { $in: ['STANDARD', 'TOP_PRIORITY', 'ANALYTICS', 'VIP'] },
        subscriptionExpiresAt: { $ne: null, $lte: now },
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
    );
    if (res.modifiedCount > 0) {
      cacheManager.delPrefix('store_shop');
    }
  } catch (_) {}
}

let stationeryCatalogSynced = false;
async function syncStationeryCatalogIfNeeded() {
  if (stationeryCatalogSynced) return;
  stationeryCatalogSynced = true;
  try {
    const shop = await StoreShop.findOne({ shopId: 'common-stationary' }).lean();
    if (!shop || !Array.isArray(shop.products)) return;
    const nb1 = shop.products.find((p) => p.productId === 'stat-nb-1');
    const needsSync =
      !nb1 ||
      /classmate/i.test(nb1.name || '') ||
      !Array.isArray(nb1.variants) ||
      nb1.variants.length === 0;
    if (!needsSync) return;

    const { shopsData } = require('../seedStore');
    const seedStationery = shopsData.find((s) => s.shopId === 'common-stationary');
    if (seedStationery && Array.isArray(seedStationery.products)) {
      await StoreShop.updateOne(
        { shopId: 'common-stationary' },
        { $set: { products: seedStationery.products } }
      );
      cacheManager.delPrefix('store_shop');
    }
  } catch (err) {
    stationeryCatalogSynced = false;
    console.error('[Stationery Sync] Error:', err.message);
  }
}

exports.getShops = async (req, res) => {
  try {
    await syncExpiredSubscriptions();
    await syncStationeryCatalogIfNeeded();
    const { category, search, includeDisabled } = req.query;
    const showDisabled = includeDisabled === 'true';
    const cacheKey = `store_shops_${category || 'all'}_${(search || '').trim().toLowerCase()}${showDisabled ? '_incDis' : ''}`;

    // 1. High-Concurrency Cache Check
    if (!showDisabled) {
      res.set('Cache-Control', 'public, max-age=30, stale-while-revalidate=60');
    }
    const cachedResponse = cacheManager.get(cacheKey);
    if (cachedResponse) {
      res.set('X-Cache', 'HIT');
      return res.status(200).json(cachedResponse);
    }

    // 2. Query MongoDB on Cache Miss
    const filter = showDisabled ? {} : { isDisabled: { $ne: true } };
    if (category && category !== 'All') {
      filter.category = category;
    }

    if (search && search.trim()) {
      const q = search.trim();
      filter.$or = [
        { name: { $regex: q, $options: 'i' } },
        { area: { $regex: q, $options: 'i' } },
        { landmark: { $regex: q, $options: 'i' } },
        { 'products.name': { $regex: q, $options: 'i' } },
      ];
    }

    const shops = await StoreShop.find(filter).select('-password').sort({ priority: 1, name: 1 }).lean();
    const deliverySettings = await AppSettings.getGlobal();

    // Attach computed live isOpenNow & userPrice
    const enrichedShops = shops.map((shop) => ({
      ...enrichShopProductsWithUserPrice(shop, { includeDisabled: showDisabled }),
      isOpenNow: checkIsShopOpen(shop),
    }));

    const responseData = {
      success: true,
      count: enrichedShops.length,
      deliverySettings,
      shops: enrichedShops,
    };

    // 3. Store in RAM Cache with 60-second TTL
    cacheManager.set(cacheKey, responseData, 60);
    res.set('X-Cache', 'MISS');

    return res.status(200).json(responseData);
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 3. Get Single Shop Details
exports.getShopById = async (req, res) => {
  try {
    const { shopId } = req.params;
    const showDisabled = req.query.includeDisabled === 'true';
    const cacheKey = `store_shop_single_${shopId}${showDisabled ? '_incDis' : ''}`;

    const cached = cacheManager.get(cacheKey);
    if (cached) {
      res.set('X-Cache', 'HIT');
      return res.status(200).json(cached);
    }

    const shop = await StoreShop.findOne({
      $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
    })
      .select('-password')
      .lean();

    if (!shop || (!showDisabled && shop.isDisabled)) {
      return res.status(404).json({ success: false, message: 'Shop not found' });
    }

    const enrichedShop = enrichShopProductsWithUserPrice(shop, { includeDisabled: showDisabled });
    enrichedShop.isOpenNow = checkIsShopOpen(shop);

    // Group products by sub-category
    const groupedProducts = {};
    (enrichedShop.products || []).forEach((prod) => {
      const sub = prod.subCategory || 'General';
      if (!groupedProducts[sub]) {
        groupedProducts[sub] = [];
      }
      groupedProducts[sub].push(prod);
    });

    const responseData = {
      success: true,
      shop: enrichedShop,
      groupedProducts,
    };

    cacheManager.set(cacheKey, responseData, 60);
    res.set('X-Cache', 'MISS');

    return res.status(200).json(responseData);
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 4. Update Shop Operating Hours & Open/Closed Status
exports.updateShopTiming = async (req, res) => {
  try {
    const { shopId } = req.params;
    const { openTime, closeTime, hours, isManuallyClosed } = req.body;

    const updateFields = {};
    if (openTime !== undefined) updateFields.openTime = openTime;
    if (closeTime !== undefined) updateFields.closeTime = closeTime;
    if (hours !== undefined) updateFields.hours = hours;
    if (isManuallyClosed !== undefined) updateFields.isManuallyClosed = Boolean(isManuallyClosed);

    const shop = await StoreShop.findOneAndUpdate(
      { $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }] },
      { $set: updateFields },
      { new: true }
    )
      .select('-password')
      .lean();

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop not found' });
    }

    // Invalidate RAM cache immediately
    cacheManager.delPrefix('store_shop');

    shop.isOpenNow = checkIsShopOpen(shop);

    return res.status(200).json({
      success: true,
      message: 'Shop timings & status updated successfully',
      shop,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 5. Update Product In-Stock / Out-of-Stock Toggle
exports.updateProductStock = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const { inStock } = req.body;

    if (inStock === undefined) {
      return res.status(400).json({ success: false, message: 'inStock boolean is required' });
    }

    const shop = await StoreShop.findOneAndUpdate(
      {
        $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
        'products.id': productId,
      },
      {
        $set: { 'products.$.inStock': Boolean(inStock) },
      },
      { new: true }
    )
      .select('-password')
      .lean();

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop or product not found' });
    }

    // Invalidate RAM cache immediately
    cacheManager.delPrefix('store_shop');

    const updatedProduct = shop.products.find((p) => p.id === productId);

    return res.status(200).json({
      success: true,
      message: `Product stock updated to ${Boolean(inStock) ? 'In Stock' : 'Out of Stock'}`,
      product: updatedProduct,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 6. Update Product Live Base Price (Shop Price and/or User Display Price)
exports.updateProductPrice = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const { price, shopPrice, userPrice, variants } = req.body;

    const rawShopPrice = shopPrice !== undefined ? shopPrice : price;
    const hasShopPrice = rawShopPrice !== undefined && rawShopPrice !== '' && !isNaN(rawShopPrice);
    const hasUserPrice = userPrice !== undefined && userPrice !== '' && !isNaN(userPrice);
    const hasVariants = Array.isArray(variants);

    if (!hasShopPrice && !hasUserPrice && !hasVariants) {
      return res.status(400).json({ success: false, message: 'Valid shop price, user price, or variants required' });
    }

    const setObj = {};
    if (hasShopPrice) {
      const numShop = Number(rawShopPrice);
      setObj['products.$.price'] = numShop;
      setObj['products.$.userPrice'] = hasUserPrice ? Number(userPrice) : calculateUserPrice(numShop);
    } else if (hasUserPrice) {
      setObj['products.$.userPrice'] = Number(userPrice);
    }
    if (hasVariants) {
      setObj['products.$.variants'] = variants
        .filter((v) => v && v.label && !isNaN(v.price))
        .map((v) => {
          const vp = Number(v.price);
          const vup = v.userPrice !== undefined && v.userPrice !== null && v.userPrice !== '' && !isNaN(v.userPrice)
            ? Number(v.userPrice)
            : calculateUserPrice(vp);
          return { label: String(v.label).trim(), price: vp, userPrice: vup };
        });
    }

    const shop = await StoreShop.findOneAndUpdate(
      {
        $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
        'products.id': productId,
      },
      {
        $set: setObj,
      },
      { new: true }
    )
      .select('-password')
      .lean();

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop or product not found' });
    }

    // Invalidate RAM cache immediately
    cacheManager.delPrefix('store_shop');

    const updatedProduct = shop.products.find((p) => p.id === productId);
    if (updatedProduct) {
      updatedProduct.userPrice = resolveUserPrice(updatedProduct);
    }

    return res.status(200).json({
      success: true,
      message: `Product prices updated (Shop: ₹${updatedProduct?.price}, User: ₹${updatedProduct?.userPrice})`,
      product: updatedProduct,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 6b. Update Full Product Details (Name, Price, UserPrice, Desc, ImgUrl, Unit, Stock)
exports.updateProduct = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const { name, price, userPrice, desc, imgUrl, unitLabel, inStock, isDisabled, subCategory } = req.body;

    const setObj = {};
    if (name !== undefined) setObj['products.$.name'] = name;
    const hasPrice = price !== undefined && price !== '' && !isNaN(price);
    const hasUserPrice = userPrice !== undefined && userPrice !== '' && !isNaN(userPrice);
    if (hasPrice) {
      setObj['products.$.price'] = Number(price);
      setObj['products.$.userPrice'] = hasUserPrice ? Number(userPrice) : calculateUserPrice(Number(price));
    } else if (hasUserPrice) {
      setObj['products.$.userPrice'] = Number(userPrice);
    }
    if (desc !== undefined) setObj['products.$.desc'] = desc;
    if (imgUrl !== undefined) setObj['products.$.imgUrl'] = imgUrl;
    if (unitLabel !== undefined) setObj['products.$.unitLabel'] = unitLabel;
    if (subCategory !== undefined) setObj['products.$.subCategory'] = subCategory;
    if (inStock !== undefined) setObj['products.$.inStock'] = Boolean(inStock);
    if (isDisabled !== undefined) setObj['products.$.isDisabled'] = Boolean(isDisabled);

    const updateDoc = { $set: setObj };
    if (subCategory !== undefined && String(subCategory).trim()) {
      updateDoc.$addToSet = { subCategories: String(subCategory).trim() };
    }

    const shop = await StoreShop.findOneAndUpdate(
      {
        $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
        'products.id': productId,
      },
      updateDoc,
      { new: true }
    )
      .select('-password')
      .lean();

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop or product not found' });
    }

    // Invalidate RAM cache immediately
    cacheManager.delPrefix('store_shop');

    const updatedProduct = shop.products.find((p) => p.id === productId);

    return res.status(200).json({
      success: true,
      message: 'Product details updated successfully',
      product: updatedProduct,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 6c. Upload Media to Cloudinary CDN
exports.uploadMedia = async (req, res) => {
  try {
    const { image, folder, publicId } = req.body;
    if (!image) {
      return res.status(400).json({ success: false, message: 'image is required (base64 string or image URL)' });
    }

    const uploadRes = await cloudinaryService.uploadProductImage(image, {
      folder: folder || 'zippo-store/products',
      publicId,
    });

    return res.status(200).json({
      success: true,
      message: 'Image uploaded to Cloudinary CDN',
      url: uploadRes.url,
      publicId: uploadRes.publicId,
      format: uploadRes.format,
      bytes: uploadRes.bytes,
      isMock: uploadRes.isMock,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 7. Get Public Delivery Settings & Online Riders Count
exports.getPublicSettings = async (req, res) => {
  try {
    const settings = await AppSettings.getGlobal();
    return res.status(200).json({ success: true, settings });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

exports.getOnlineRidersCount = async (req, res) => {
  try {
    const count = await Rider.countDocuments({ isOnline: true, isTemporarilyStopped: { $ne: true } });
    return res.status(200).json({
      success: true,
      onlineCount: count,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 8. Create Store Order with Pre-Order Validations & Dual Dispatch
exports.createStoreOrder = async (req, res) => {
  try {
    const { shopId, customer, items, distanceKm, paymentMethod, customerFcmToken, upiDetails } = req.body;

    if (!shopId || !customer || !items || !Array.isArray(items) || items.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Invalid order data. shopId, customer details, and at least one item are required.',
      });
    }

    if (!customer.name || !customer.phone || !customer.address) {
      return res.status(400).json({
        success: false,
        message: 'Customer name, 10-digit phone number, and delivery address are required.',
      });
    }

    // Pre-order Validation A: Verify Target Shop is currently open
    const shop = await StoreShop.findOne({
      $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
    });

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Target shop does not exist.' });
    }

    const isOpen = checkIsShopOpen(shop);
    if (!isOpen) {
      return res.status(400).json({
        success: false,
        message: `Shop "${shop.name}" is currently closed (Opens at ${shop.openTime || 'regular hours'}). Orders cannot be placed.`,
      });
    }

    // Pre-order Validation B: Every item must be inStock: true and match current pricing
    let computedItemsTotal = 0;
    let computedShopItemsTotal = 0;
    let hasHeavySack = false;
    const validatedItems = [];

    const offerNow = new Date();
    const activeOffer = await Offer.findOne({
      shopId: shop.shopId,
      isActive: true,
      startDate: { $lte: offerNow },
      endDate: { $gte: offerNow },
    })
      .sort({ createdAt: -1 })
      .lean();
    const offerProductMap = new Map(
      (activeOffer?.products || []).map((op) => [String(op.productId), op])
    );

    for (const item of items) {
      const dbProd = shop.products.find((p) => p.id === item.productId);
      if (!dbProd) {
        return res.status(400).json({
          success: false,
          message: `Item "${item.name || item.productId}" is no longer available in this shop.`,
        });
      }

      if (!dbProd.inStock) {
        return res.status(400).json({
          success: false,
          message: `Item "${dbProd.name}" is currently Out of Stock. Please remove it from your cart.`,
        });
      }

      // Check category-wise timing (e.g. Fresh Meat: Chicken / Mutton / Fish / Beef) if configured
      if (shop.subCategoryTimings && dbProd.subCategory) {
        const subT = shop.subCategoryTimings instanceof Map
          ? shop.subCategoryTimings.get(dbProd.subCategory)
          : shop.subCategoryTimings[dbProd.subCategory];
        if (subT && subT.openTime && subT.closeTime) {
          const istNow = getISTDate();
          const curMin = istNow.getHours() * 60 + istNow.getMinutes();
          if (!isWindowOpenNow(subT.openTime, subT.closeTime, curMin)) {
            return res.status(400).json({
              success: false,
              message: `${dbProd.subCategory} is currently closed (${subT.openTime} – ${subT.closeTime}).`,
            });
          }
        }
      }

      // Proportional weight pricing or variant pricing check + active Offer override
      let baseUserPrice = resolveUserPrice(dbProd);
      let baseShopPrice = Number(dbProd.price) || 0;
      const hasMatchedVariant =
        Array.isArray(dbProd.variants) && dbProd.variants.length > 0 && item.weightKey;
      if (hasMatchedVariant) {
        const matchedVar = dbProd.variants.find((v) => v.label === item.weightKey);
        if (matchedVar) {
          baseShopPrice = Number(matchedVar.price) || baseShopPrice;
          baseUserPrice = resolveUserPrice(matchedVar);
        }
      }
      const activeOfferItem = offerProductMap.get(String(dbProd.id));
      if (activeOfferItem && Number.isFinite(Number(activeOfferItem.offerPrice))) {
        const offPrice = Number(activeOfferItem.offerPrice);
        const origPrice = Number(activeOfferItem.originalPrice);
        if (hasMatchedVariant && !dbProd.weightSplit && origPrice > 0) {
          baseUserPrice = Math.round(baseUserPrice * (offPrice / origPrice));
        } else {
          baseUserPrice = offPrice;
        }
      }
      let unitPrice = baseUserPrice;
      let unitShopPrice = baseShopPrice;
      if (dbProd.weightSplit && item.weightKey) {
        const factorMap = { '100g': 0.1, '250g': 0.25, '500g': 0.5, '1kg': 1.0 };
        const factor = factorMap[item.weightKey] || 1.0;
        unitPrice = Math.round(baseUserPrice * factor);
        unitShopPrice = Math.round(baseShopPrice * factor);
      }

      const itemQty = Math.max(1, parseInt(item.qty, 10) || 1);
      const itemSubtotal = unitPrice * itemQty;
      const shopItemSubtotal = unitShopPrice * itemQty;
      computedItemsTotal += itemSubtotal;
      computedShopItemsTotal += shopItemSubtotal;

      if (dbProd.isHeavy || item.isHeavy) {
        hasHeavySack = true;
      }

      const resolvedUnitLabel =
        item.weightKey && item.weightKey !== 'std'
          ? String(item.weightKey)
          : dbProd.unitLabel || 'Standard';

      validatedItems.push({
        productId: dbProd.id,
        name: dbProd.name,
        subCategory: dbProd.subCategory || 'General',
        unitLabel: resolvedUnitLabel,
        weightKey: item.weightKey || 'std',
        price: unitPrice,
        shopPrice: unitShopPrice,
        qty: itemQty,
        total: itemSubtotal,
        shopTotal: shopItemSubtotal,
        isHeavy: Boolean(dbProd.isHeavy || item.isHeavy),
      });
    }

    // Pre-order Validation C: At least 1 active (non-stopped) rider online
    const onlineRiderCount = await Rider.countDocuments({ isOnline: true, isTemporarilyStopped: { $ne: true } });
    if (onlineRiderCount === 0) {
      return res.status(400).json({
        success: false,
        message: 'All ZIPPO riders are currently busy. Please try again shortly.',
      });
    }

    // Calculate distance-based delivery pricing using Shop/Melapalayam Hub -> Customer Drop Coords
    const appSettings = await AppSettings.getGlobal();
    const pickupLat = shop.location?.lat ?? MELAPALAYAM_HUB_COORDS.lat;
    const pickupLng = shop.location?.lng ?? MELAPALAYAM_HUB_COORDS.lng;
    const dropLat = customer.dropCoords?.lat;
    const dropLng = customer.dropCoords?.lng;

    let dist = parseFloat(distanceKm) || 1.5;
    if (dropLat !== null && dropLat !== undefined && dropLng !== null && dropLng !== undefined) {
      const computedDist = await getRoadDistanceKm(pickupLat, pickupLng, dropLat, dropLng);
      if (computedDist !== null) {
        dist = computedDist;
      }
    }

    const slabRes = calculateDeliveryFeeForDistance(
      dist,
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

    const zoneFee = resolveZoneFeeByAddress(`${customer.address || ''} ${customer.area || ''}`);
    const slabFee = zoneFee !== null ? zoneFee : slabRes.fee;
    const isOutsideMelapalayam = (zoneFee !== null ? zoneFee > 24 : slabRes.distanceKm > 3.0) && slabRes.serviceable;
    const outsideAreaDiscount = isOutsideMelapalayam && computedItemsTotal > 219 ? 10 : 0;
    const baseDeliveryFee = Math.max(0, slabFee - outsideAreaDiscount);
    const distanceFee = 0;
    const rainFee = appSettings.rainMode ? appSettings.rainExtraFee : 0;
    const peakFee = appSettings.peakMode ? (appSettings.peakExtraFee ?? 10) : 0;
    const istHour = new Date(Date.now() + 5.5 * 60 * 60 * 1000).getUTCHours();
    const isLateNight = istHour >= 22 || istHour < 5;
    const lateNightFee = isLateNight ? (appSettings.lateNightExtraFee ?? 10) : 0;
    const heavyLoadFee = hasHeavySack ? 15 : 0; // ₹15 if 25kg rice sack in cart
    const totalDeliveryFee = baseDeliveryFee + distanceFee + rainFee + peakFee + lateNightFee + heavyLoadFee;
    const grandTotal = computedItemsTotal + totalDeliveryFee;

    // Check eligible rider availability before creating order
    const { eligible: eligibleRiders } = await findEligibleAvailableRiders();
    if (eligibleRiders.length === 0) {
      return res.status(400).json({
        success: false,
        code: 'NO_RIDER_AVAILABLE',
        message: 'No rider is currently available. Please wait until a rider becomes available before placing your order.',
      });
    }

    const now = new Date();
    // Generate random 4-digit PINs + atomic sequential ORD-0001 order number
    const shopPickupPin = generate4DigitPin();
    const customerDeliveryPin = generate4DigitPin();
    const orderNumber = await Counter.getNextOrderNumber();

    const finalPaymentMethod = paymentMethod || 'Cash on Delivery';
    let resolvedUpiDetails = undefined;
    if (finalPaymentMethod === 'UPI' || finalPaymentMethod === 'UPI on Delivery') {
      const activeUpi = await resolveCurrentUpiScanner();
      resolvedUpiDetails = {
        scannerIndex: upiDetails?.scannerIndex ?? activeUpi.scanner.index,
        scannerId: upiDetails?.scannerId || activeUpi.scanner.id,
        scannerLabel: upiDetails?.scannerLabel || activeUpi.scanner.label,
        paymentStatus: upiDetails?.paymentStatus || 'PAID_DUMMY',
      };
    }

    const newOrder = new StoreOrder({
      orderNumber,
      shopId: shop.shopId,
      shopName: shop.name,
      customer: {
        name: customer.name.trim(),
        phone: customer.phone.trim(),
        address: customer.address.trim(),
        area: (customer.locality || customer.area || 'Melapalayam').toString().trim(),
        doorNo: (customer.doorNo || '').toString().trim(),
        street: (customer.street || '').toString().trim(),
        subLocality: (customer.subLocality || '').toString().trim(),
        locality: (customer.locality || customer.area || '').toString().trim(),
        city: (customer.city || 'Tirunelveli').toString().trim(),
        state: (customer.state || 'Tamil Nadu').toString().trim(),
        pincode: (customer.pincode || '').toString().trim(),
        instructions: (customer.instructions || '').toString().trim(),
        dropCoords: customer.dropCoords || { lat: null, lng: null },
      },
      customerFcmToken: customerFcmToken || null,
      items: validatedItems,
      pricing: {
        itemsTotal: computedItemsTotal,
        shopItemsTotal: computedShopItemsTotal,
        distanceKm: dist,
        baseDeliveryFee,
        distanceFee,
        heavyLoadFee,
        rainFee,
        isRainMode: appSettings.rainMode,
        peakFee,
        isPeakMode: appSettings.peakMode,
        lateNightFee,
        isLateNight,
        totalDeliveryFee,
        grandTotal,
      },
      paymentMethod: finalPaymentMethod,
      upiDetails: resolvedUpiDetails,
      status: 'PLACED',
      shopPickupPin,
      customerDeliveryPin,
      placedAt: now,
      timeline: [
        {
          event: 'ORDER_PLACED',
          status: 'PLACED',
          timestamp: now,
          note: `Order placed at ${shop.name}`,
        },
      ],
    });

    await newOrder.save();

    // Dual Broadcast FCM Notifications: 1) Eligible Online Riders, 2) Particular Shop, 3) Admin Supervisor
    notifyOnlineRidersStore({
      title: `🛒 New Buy for Me Order #${orderNumber}!`,
      body: `Order #${orderNumber} (Buy for Me • ${shop.name}) → ${customer.area || customer.address} • ₹${grandTotal}`,
      orderId: newOrder._id,
      orderNumber,
      shopName: shop.name,
      eligibleRiders,
    });

    notifyShopOwner(shop, {
      title: `🔔 New Order #${orderNumber} (${shop.name})`,
      body: `${validatedItems.length} item(s) • Shop Amt: ₹${computedShopItemsTotal} (${finalPaymentMethod}) • Pickup PIN: ${shopPickupPin}`,
      orderId: newOrder._id,
      orderNumber,
    });

    sendAdminSupervisorAlert({
      title: `Order Placed #${orderNumber}`,
      body: `Order #${orderNumber} (Buy for Me • ${shop.name}) • ₹${grandTotal} (${finalPaymentMethod})`,
      data: {
        orderId: String(newOrder._id),
        orderNumber,
        shopId: shop.shopId,
        eventType: 'ORDER_PLACED',
        eventTimestamp: now.toISOString(),
        status: 'PLACED',
      },
    }).catch(() => {});

    return res.status(201).json({
      success: true,
      message: 'Store order placed successfully',
      order: newOrder,
    });
  } catch (err) {
    console.error('[CreateStoreOrder Error]:', err);
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 9. Get Orders Scoped to a Shop (Active vs Handover History)
exports.getShopOrders = async (req, res) => {
  try {
    const { shopId } = req.params;

    const allOrders = await StoreOrder.find({ shopId }).sort({ createdAt: -1 }).lean();

    // Active orders: Not yet handed over to rider
    const activeOrders = allOrders.filter(
      (o) => !o.handover?.isHandedOver && o.status !== 'CANCELLED' && o.status !== 'DELIVERED'
    );

    // Handover History: Already verified & handed over to rider
    const handoverHistory = allOrders.filter(
      (o) => o.handover?.isHandedOver || o.status === 'DELIVERED'
    );

    return res.status(200).json({
      success: true,
      activeOrders,
      handoverHistory,
      totalOrders: allOrders.length,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 10. Shopkeeper 4-Digit Pickup PIN Handover Verification (with Bypass option)
exports.verifyPickupPin = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { shopId, pickupPin, bypass } = req.body;

    if (!bypass && !pickupPin) {
      return res.status(400).json({ success: false, message: '4-digit Pickup PIN is required' });
    }

    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (shopId && order.shopId !== shopId) {
      return res.status(403).json({ success: false, message: 'Unauthorized for this shop order' });
    }

    // Verify 4-digit PIN (unless bypassed)
    if (!bypass && order.shopPickupPin !== pickupPin.toString().trim()) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Pickup PIN. Please ask the assigned rider for the correct 4-digit PIN.',
      });
    }

    const now = new Date();
    // Mark Handed Over and transition status (closes on Shop side)
    order.handover.isHandedOver = true;
    order.handover.verifiedPin = bypass ? 'BYPASS' : pickupPin.toString().trim();
    order.handover.handoverTimestamp = now;
    if (!order.pickedUpAt) order.pickedUpAt = now;
    order.status = 'PICKED_UP';
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'ORDER_PICKED_UP',
      status: 'PICKED_UP',
      timestamp: now,
      note: bypass ? 'Handed over by shop (PIN bypassed)' : 'Handed over by shop (PIN verified)',
    });

    await order.save();

    // Notify Customer & Admin that rider picked up from shop
    notifyCustomerStore(order, {
      title: `📦 Order #${order.orderNumber} Picked Up!`,
      body: `Your order #${order.orderNumber} has been picked up. Please wait for delivery. Delivery PIN: ${order.customerDeliveryPin}`,
    });

    sendAdminSupervisorAlert({
      title: `Order Picked Up #${order.orderNumber}`,
      body: `Order #${order.orderNumber} picked up from ${order.shopName} by ${order.rider?.name || 'Rider'}`,
      data: {
        orderId: String(order._id),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_PICKED_UP',
        eventTimestamp: now.toISOString(),
        status: 'PICKED_UP',
      },
    }).catch(() => {});

    console.log(`[Shop Handover Verified]: Order ${order.orderNumber} handed over at ${order.handover.handoverTimestamp}`);

    return res.status(200).json({
      success: true,
      message: 'PIN verified successfully! Parcel handed over to rider.',
      order,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 11. Rider Order Pool: Get Available Store Orders (Status: PLACED)
exports.getRiderStorePool = async (req, res) => {
  try {
    const pool = await StoreOrder.find({ status: 'PLACED' }).sort({ createdAt: -1 }).lean();

    return res.status(200).json({
      success: true,
      count: pool.length,
      orders: pool,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 12. Atomic Rider Claim Lock (First rider to tap Accept locks the order)
exports.claimStoreOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { riderId, riderName, riderPhone } = req.body;

    if (!riderId) {
      return res.status(400).json({ success: false, message: 'riderId is required to claim an order' });
    }

    if (riderId.match(/^[0-9a-fA-F]{24}$/)) {
      const riderDoc = await Rider.findById(riderId).select('isTemporarilyStopped').lean();
      if (riderDoc && riderDoc.isTemporarilyStopped) {
        return res.status(403).json({
          success: false,
          message: 'Your rider account is temporarily stopped by Admin.',
        });
      }
      const [activeCount, maxCap] = await Promise.all([
        getRiderActiveOrderCount(riderId),
        getMaxActiveOrdersPerRider(),
      ]);
      if (activeCount >= maxCap) {
        return res.status(409).json({
          success: false,
          message: `Active order capacity reached (${activeCount}/${maxCap}). Complete an active order before accepting another.`,
        });
      }
    }

    const now = new Date();
    // Atomic findOneAndUpdate locking status: 'PLACED' and no rider assigned
    const lockedOrder = await StoreOrder.findOneAndUpdate(
      {
        _id: orderId,
        status: 'PLACED',
        $or: [{ 'rider.riderId': null }, { 'rider.riderId': { $exists: false } }],
      },
      {
        $set: {
          status: 'ASSIGNED',
          rider: {
            riderId: riderId.match(/^[0-9a-fA-F]{24}$/) ? riderId : null,
            name: riderName || 'ZIPPO Rider',
            phone: riderPhone || '+91 98421 11299',
            assignedAt: now,
          },
        },
        $push: {
          timeline: {
            event: 'RIDER_ASSIGNED',
            status: 'ASSIGNED',
            timestamp: now,
            note: `Assigned to ${riderName || 'ZIPPO Rider'}`,
          },
        },
      },
      { new: true }
    );

    if (!lockedOrder) {
      return res.status(409).json({
        success: false,
        message: 'Order has already been claimed by another rider or is no longer available.',
      });
    }

    console.log(`[Rider Claim Atomic Lock]: Order ${lockedOrder.orderNumber} locked by Rider ${riderName || riderId}`);

    // Notify Customer, Particular Shop & Admin
    notifyCustomerStore(lockedOrder, {
      title: `🛵 Rider Assigned (#${lockedOrder.orderNumber})`,
      body: `Your order #${lockedOrder.orderNumber} has been assigned to a rider. ${lockedOrder.rider.name} (${lockedOrder.rider.phone}) is heading to ${lockedOrder.shopName}.`,
    });
    if (!String(lockedOrder.shopId || '').startsWith('common-')) {
      notifyShopOwner(lockedOrder.shopId, {
        title: `🛵 Rider Assigned for #${lockedOrder.orderNumber}`,
        body: `${lockedOrder.rider.name} (${lockedOrder.rider.phone}) is coming to pick up. Verify PIN: ${lockedOrder.shopPickupPin}`,
        orderId: lockedOrder._id,
        orderNumber: lockedOrder.orderNumber,
      });
    }
    sendAdminSupervisorAlert({
      title: `Rider Assigned #${lockedOrder.orderNumber}`,
      body: `Order #${lockedOrder.orderNumber} assigned to ${lockedOrder.rider.name} (${lockedOrder.rider.phone})`,
      data: {
        orderId: String(lockedOrder._id),
        orderNumber: lockedOrder.orderNumber,
        eventType: 'RIDER_ASSIGNED',
        eventTimestamp: now.toISOString(),
        status: 'ASSIGNED',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Order accepted successfully!',
      order: lockedOrder,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 12b. Rider Direct Pickup / Bypass Shop PIN (Common Categories + Trusted Rider Bypass)
exports.markStoreOrderPickedByRider = async (req, res) => {
  try {
    const { orderId } = req.params;
    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    const now = new Date();
    const isCommon = String(order.shopId || '').startsWith('common-');
    order.handover.isHandedOver = true;
    order.handover.verifiedPin = isCommon ? 'RIDER_DIRECT_PICK' : 'RIDER_BYPASS_PIN';
    order.handover.handoverTimestamp = now;
    if (!order.pickedUpAt) order.pickedUpAt = now;
    order.status = 'PICKED_UP';
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'ORDER_PICKED_UP',
      status: 'PICKED_UP',
      timestamp: now,
      note: isCommon ? 'Picked up directly by rider' : 'Picked up by rider (PIN bypassed)',
    });
    await order.save();

    notifyCustomerStore(order, {
      title: `📦 Order #${order.orderNumber} Picked Up!`,
      body: `Your order #${order.orderNumber} has been picked up. Please wait for delivery. Delivery PIN: ${order.customerDeliveryPin}`,
    });

    sendAdminSupervisorAlert({
      title: `Order Picked Up #${order.orderNumber}`,
      body: `Order #${order.orderNumber} picked up from ${order.shopName} by ${order.rider?.name || 'Rider'}`,
      data: {
        orderId: String(order._id),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_PICKED_UP',
        eventTimestamp: now.toISOString(),
        status: 'PICKED_UP',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Order marked as Picked Up! Proceed to customer delivery.',
      order,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 13. Rider Customer Delivery Completion (Verifies Customer Delivery PIN & Payment Method)
exports.completeStoreOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { deliveryPin, bypass, paymentMethod, riderId } = req.body;

    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (order.status === 'DELIVERED') {
      return res.status(200).json({ success: true, message: 'Order already delivered', order });
    }

    if (riderId && order.rider?.riderId && order.rider.riderId.toString() !== riderId.toString()) {
      return res.status(403).json({
        success: false,
        message: 'Unauthorized: You are not the assigned rider for this order.',
      });
    }

    const rawPay = (paymentMethod || '').toString().trim().toUpperCase();
    if (rawPay !== 'CASH' && rawPay !== 'UPI' && rawPay !== 'CASH ON DELIVERY' && rawPay !== 'UPI ON DELIVERY') {
      return res.status(400).json({
        success: false,
        message: 'Please select payment method (Cash or UPI) before completing delivery.',
      });
    }
    const cleanPayment = rawPay.includes('UPI') ? 'UPI' : 'Cash';

    // Verify 4-digit Customer Delivery PIN (or bypass for offline test)
    if (!bypass && order.customerDeliveryPin !== deliveryPin?.toString().trim()) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Customer Delivery PIN. Please ask customer for the correct 4-digit PIN.',
      });
    }

    const now = new Date();
    order.status = 'DELIVERED';
    order.paymentMethod = cleanPayment;
    order.paymentConfirmedAt = now;
    order.paymentConfirmedByRiderId = order.rider?.riderId || (riderId && String(riderId).match(/^[0-9a-fA-F]{24}$/) ? riderId : null);
    order.deliveredAt = now;
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'DELIVERED',
      status: 'DELIVERED',
      timestamp: now,
      note: `${bypass ? 'Delivered (PIN bypassed)' : 'Delivered with verified PIN'} • Payment: ${cleanPayment}`,
    });
    await order.save();

    // Increment rider deliveries & Cash/UPI earnings if rider exists
    if (order.rider && order.rider.riderId) {
      const delivFee = order.pricing?.totalDeliveryFee || 0;
      const isUpi = cleanPayment === 'UPI';
      await Rider.findByIdAndUpdate(order.rider.riderId, {
        $inc: {
          totalDeliveries: 1,
          totalOrders: 1,
          todayOrders: 1,
          totalEarnings: delivFee,
          todayEarnings: delivFee,
          cashEarnings: isUpi ? 0 : delivFee,
          upiEarnings: isUpi ? delivFee : 0,
          todayCashOrders: isUpi ? 0 : 1,
          todayUpiOrders: isUpi ? 1 : 0,
        },
        $set: { lastActiveDate: now },
      }).catch(() => {});
    }

    // Notify Customer, Shop & Admin of final completion
    notifyCustomerStore(order, {
      title: `✅ Order #${order.orderNumber} Delivered!`,
      body: `Your order #${order.orderNumber} has been delivered successfully.`,
    });
    notifyShopOwner(order.shopId, {
      title: `✅ Delivered #${order.orderNumber}`,
      body: `Order #${order.orderNumber} delivered to ${order.customer?.name || 'Customer'}.`,
      orderId: order._id,
      orderNumber: order.orderNumber,
    });
    sendAdminSupervisorAlert({
      title: `Order Delivered #${order.orderNumber}`,
      body: `Order #${order.orderNumber} from ${order.shopName} delivered by ${order.rider?.name || 'Rider'}`,
      data: {
        orderId: String(order._id),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_DELIVERED',
        eventTimestamp: now.toISOString(),
        status: 'DELIVERED',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Order successfully delivered to customer!',
      order,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 13b. Rider Completed Store Orders History
exports.getRiderCompletedStoreOrders = async (req, res) => {
  try {
    const { riderId } = req.params;
    const phone = (req.query.phone || '').toString().trim();
    const orConds = [];
    if (riderId && riderId.match(/^[0-9a-fA-F]{24}$/)) {
      orConds.push({ 'rider.riderId': riderId });
    }
    if (phone) {
      const cleanPhone = phone.replace(/\D/g, '').slice(-10);
      orConds.push({ 'rider.phone': phone });
      if (cleanPhone) orConds.push({ 'rider.phone': { $regex: cleanPhone + '$' } });
    }
    if (orConds.length === 0) {
      orConds.push({ 'rider.riderId': riderId });
    }

    const orders = await StoreOrder.find({
      $or: orConds,
      status: { $in: ['DELIVERED', 'CANCELLED'] },
    })
      .sort({ deliveredAt: -1, createdAt: -1 })
      .limit(50)
      .lean();

    return res.status(200).json({
      success: true,
      count: orders.length,
      orders,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 14. Customer Orders History
exports.getCustomerOrders = async (req, res) => {
  try {
    const { phone } = req.params;
    const cleanPhone = phone.trim();

    const orders = await StoreOrder.find({
      'customer.phone': { $regex: cleanPhone + '$' },
    })
      .sort({ createdAt: -1 })
      .lean();

    return res.status(200).json({
      success: true,
      count: orders.length,
      orders,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 15. Get Active Rotating Dummy UPI Scanner (rotates every 10 UPI orders)
exports.getActiveUpiScanner = async (req, res) => {
  try {
    const info = await resolveCurrentUpiScanner();
    return res.status(200).json({ success: true, ...info });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 16. Register Shop Owner FCM Token for Instant Order Notifications
exports.registerShopFcmToken = async (req, res) => {
  try {
    const { shopId } = req.params;
    const { fcmToken } = req.body;
    if (!fcmToken) {
      return res.status(400).json({ success: false, message: 'fcmToken is required' });
    }
    const shop = await StoreShop.findOneAndUpdate(
      { shopId },
      { $set: { fcmToken: fcmToken.trim() } },
      { new: true }
    );
    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop not found' });
    }
    return res.status(200).json({ success: true, message: 'Shop FCM token registered' });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 17. Get All Rider Active Store Orders (ASSIGNED or PICKED_UP)
exports.getRiderActiveStoreOrder = async (req, res) => {
  try {
    const { riderId } = req.params;
    const orders = await StoreOrder.find({
      'rider.riderId': riderId,
      status: { $in: V2_ACTIVE_STATUSES },
    }).sort({ createdAt: -1 }).lean();

    return res.status(200).json({
      success: true,
      count: orders.length,
      orders,
      order: orders[0] || null,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 18. Get Single Store Order by ID (for Customer Live Tracking)
exports.getStoreOrderById = async (req, res) => {
  try {
    const { orderId } = req.params;
    const order = await StoreOrder.findById(orderId).lean();
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }
    return res.status(200).json({ success: true, order });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 19. Customer Cancel Store Order (Only allowed BEFORE a rider is assigned)
exports.cancelStoreOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (order.status !== 'PLACED') {
      return res.status(400).json({
        success: false,
        message: 'Cannot cancel: A rider has already been assigned to this order.',
      });
    }

    const now = new Date();
    order.status = 'CANCELLED';
    order.cancelledAt = now;
    order.cancellationReason = req.body?.reason || 'Cancelled by customer';
    order.timeline = order.timeline || [];
    order.timeline.push({
      event: 'CANCELLED',
      status: 'CANCELLED',
      timestamp: now,
      note: order.cancellationReason,
    });
    await order.save();

    // Notify Shop Owner & Admin so they do not pack a cancelled order
    notifyShopOwner(order.shopId, {
      title: `❌ Order #${order.orderNumber} Cancelled`,
      body: `Customer cancelled order #${order.orderNumber} before rider pickup.`,
      orderId: order._id,
      orderNumber: order.orderNumber,
    });
    sendAdminSupervisorAlert({
      title: `Order Cancelled #${order.orderNumber}`,
      body: `Order #${order.orderNumber} (${order.shopName}) cancelled by customer`,
      data: {
        orderId: String(order._id),
        orderNumber: order.orderNumber,
        eventType: 'ORDER_CANCELLED',
        eventTimestamp: now.toISOString(),
        status: 'CANCELLED',
      },
    }).catch(() => {});

    return res.status(200).json({
      success: true,
      message: 'Order cancelled successfully.',
      order,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 20. Shop-Scoped Analytics (VIP ₹499/mo Subscription, with Dummy Data fallback for testing)
exports.getShopAnalytics = async (req, res) => {
  try {
    await syncExpiredSubscriptions();
    const { shopId } = req.params;
    const shop = await StoreShop.findOne({ shopId }).select('-password').lean();
    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop not found' });
    }

    const plan = shop.subscriptionPlan || 'NONE';
    const expiresAt = shop.subscriptionExpiresAt ? new Date(shop.subscriptionExpiresAt) : null;
    const daysLeft = expiresAt ? Math.max(0, Math.ceil((expiresAt - Date.now()) / (1000 * 60 * 60 * 24))) : null;

    // Category-wide orders for anonymous Market Share % (never exposes other shop names)
    const sameCategoryShops = await StoreShop.find({ category: shop.category }).select('shopId').lean();
    const sameCategoryIds = sameCategoryShops.map((s) => s.shopId);

    const [orders, categoryOrdersCount] = await Promise.all([
      StoreOrder.find({ shopId }).sort({ createdAt: -1 }).lean(),
      StoreOrder.countDocuments({ shopId: { $in: sameCategoryIds }, status: { $ne: 'CANCELLED' } }),
    ]);
    const validOrders = orders.filter((o) => o.status !== 'CANCELLED');
    const deliveredOrders = validOrders.filter((o) => o.status === 'DELIVERED');

    if (validOrders.length === 0) {
      return res.status(200).json({
        success: true,
        isDummy: true,
        subscription: {
          plan,
          expiresAt,
          daysLeft,
          offerPushQuota: shop.offerPushQuota || 0,
          offerPushUsed: shop.offerPushUsed || 0,
        },
        categoryMarketShare: {
          category: shop.category || 'Store',
          yourSharePct: 30,
          otherSharePct: 70,
        },
        summary: {
          totalOrders: 48,
          deliveredOrders: 45,
          cancelledOrders: 2,
          shopRevenue: 12840,
          avgOrderValue: 268,
        },
        dailySeries: [
          { label: 'Mon', orders: 5, revenue: 1320 },
          { label: 'Tue', orders: 7, revenue: 1890 },
          { label: 'Wed', orders: 6, revenue: 1540 },
          { label: 'Thu', orders: 8, revenue: 2150 },
          { label: 'Fri', orders: 10, revenue: 2760 },
          { label: 'Sat', orders: 7, revenue: 1940 },
          { label: 'Sun', orders: 5, revenue: 1240 },
        ],
        topProducts: [
          { name: shop.products?.[0]?.name || 'Special Combo', qty: 24, revenue: 4320 },
          { name: shop.products?.[1]?.name || 'Signature Pack', qty: 18, revenue: 3240 },
          { name: shop.products?.[2]?.name || 'Family Pack', qty: 14, revenue: 2940 },
          { name: shop.products?.[3]?.name || 'Classic Item', qty: 11, revenue: 1540 },
        ],
      });
    }

    const shopRevenue = validOrders.reduce(
      (sum, o) => sum + (Number(o.pricing?.shopItemsTotal ?? o.pricing?.itemsTotal) || 0),
      0
    );
    const avgOrderValue = Math.round(shopRevenue / validOrders.length);

    // Build 7-day IST series
    const dayMap = {};
    const dayLabels = [];
    for (let i = 6; i >= 0; i--) {
      const d = new Date(Date.now() + 330 * 60 * 1000 - i * 86400000);
      const key = d.toISOString().slice(0, 10);
      const label = d.toLocaleDateString('en-US', { weekday: 'short', timeZone: 'UTC' });
      dayMap[key] = { label, orders: 0, revenue: 0 };
      dayLabels.push(key);
    }
    const prodMap = {};
    for (const o of validOrders) {
      const ist = new Date(new Date(o.createdAt).getTime() + 330 * 60 * 1000);
      const key = ist.toISOString().slice(0, 10);
      const rev = Number(o.pricing?.shopItemsTotal ?? o.pricing?.itemsTotal) || 0;
      if (dayMap[key]) {
        dayMap[key].orders += 1;
        dayMap[key].revenue += rev;
      }
      for (const it of o.items || []) {
        const pName = it.name || 'Item';
        if (!prodMap[pName]) prodMap[pName] = { name: pName, qty: 0, revenue: 0 };
        prodMap[pName].qty += Number(it.qty) || 1;
        prodMap[pName].revenue += Number(it.shopTotal ?? it.total) || 0;
      }
    }

    const topProducts = Object.values(prodMap).sort((a, b) => b.qty - a.qty).slice(0, 5);
    const totalCatOrders = Math.max(categoryOrdersCount, validOrders.length, 1);
    const yourSharePct = Math.min(100, Math.max(1, Math.round((validOrders.length / totalCatOrders) * 100)));

    return res.status(200).json({
      success: true,
      isDummy: false,
      subscription: {
        plan,
        expiresAt,
        daysLeft,
        offerPushQuota: shop.offerPushQuota || 0,
        offerPushUsed: shop.offerPushUsed || 0,
      },
      categoryMarketShare: {
        category: shop.category || 'Store',
        yourSharePct,
        otherSharePct: 100 - yourSharePct,
      },
      summary: {
        totalOrders: validOrders.length,
        deliveredOrders: deliveredOrders.length,
        cancelledOrders: orders.length - validOrders.length,
        shopRevenue,
        avgOrderValue,
      },
      dailySeries: dayLabels.map((k) => dayMap[k]),
      topProducts,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};
