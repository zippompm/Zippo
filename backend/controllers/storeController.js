const StoreShop = require('../models/StoreShop');
const StoreOrder = require('../models/StoreOrder');
const Rider = require('../models/Rider');
const cacheManager = require('../utils/cacheManager');
const cloudinaryService = require('../services/cloudinaryService');

// Helper: Calculate IST (Indian Standard Time, UTC +5:30)
function getISTDate() {
  const now = new Date();
  const utc = now.getTime() + now.getTimezoneOffset() * 60000;
  return new Date(utc + 3600000 * 5.5);
}

// Helper: Parse HH:mm or HH:mm AM/PM to minutes from midnight
function parseTimeToMinutes(timeStr) {
  if (!timeStr) return 0;
  const clean = timeStr.trim();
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

// Helper: Check whether a shop is currently open in IST
function checkIsShopOpen(shop) {
  if (shop.isManuallyClosed) return false;
  if (!shop.openTime || !shop.closeTime) return true;

  const ist = getISTDate();
  const currentMinutes = ist.getHours() * 60 + ist.getMinutes();
  const openMinutes = parseTimeToMinutes(shop.openTime);
  const closeMinutes = parseTimeToMinutes(shop.closeTime);

  if (closeMinutes >= openMinutes) {
    return currentMinutes >= openMinutes && currentMinutes <= closeMinutes;
  } else {
    // Spans past midnight (e.g. 18:00 to 02:00)
    return currentMinutes >= openMinutes || currentMinutes <= closeMinutes;
  }
}

// Helper: Generate random 4-digit numeric PIN
function generate4DigitPin() {
  return Math.floor(1000 + Math.random() * 9000).toString();
}

// 1. Shop Owner Login
exports.shopLogin = async (req, res) => {
  try {
    const { username, password } = req.body;
    if (!username || !password) {
      return res.status(400).json({ success: false, message: 'Username and password are required' });
    }

    const shop = await StoreShop.findOne({
      username: username.toLowerCase().trim(),
      password: password.trim(),
    });

    if (!shop) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials. Please check your shop username and password.',
      });
    }

    const shopObj = shop.toObject();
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
exports.getShops = async (req, res) => {
  try {
    const { category, search } = req.query;
    const cacheKey = `store_shops_${category || 'all'}_${(search || '').trim().toLowerCase()}`;

    // 1. High-Concurrency Cache Check
    const cachedResponse = cacheManager.get(cacheKey);
    if (cachedResponse) {
      res.set('X-Cache', 'HIT');
      return res.status(200).json(cachedResponse);
    }

    // 2. Query MongoDB on Cache Miss
    const filter = {};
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

    const shops = await StoreShop.find(filter).select('-password').lean();

    // Attach computed live isOpenNow
    const enrichedShops = shops.map((shop) => ({
      ...shop,
      isOpenNow: checkIsShopOpen(shop),
    }));

    const responseData = {
      success: true,
      count: enrichedShops.length,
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
    const cacheKey = `store_shop_single_${shopId}`;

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

    if (!shop) {
      return res.status(404).json({ success: false, message: 'Shop not found' });
    }

    shop.isOpenNow = checkIsShopOpen(shop);

    // Group products by sub-category
    const groupedProducts = {};
    (shop.products || []).forEach((prod) => {
      const sub = prod.subCategory || 'General';
      if (!groupedProducts[sub]) {
        groupedProducts[sub] = [];
      }
      groupedProducts[sub].push(prod);
    });

    const responseData = {
      success: true,
      shop,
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

// 6. Update Product Live Base Price
exports.updateProductPrice = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const { price } = req.body;

    if (price === undefined || isNaN(price)) {
      return res.status(400).json({ success: false, message: 'Valid price number is required' });
    }

    const shop = await StoreShop.findOneAndUpdate(
      {
        $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
        'products.id': productId,
      },
      {
        $set: { 'products.$.price': Number(price) },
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
      message: `Product price updated to ₹${Number(price)}`,
      product: updatedProduct,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 6b. Update Full Product Details (Name, Price, Desc, ImgUrl, Unit, Stock)
exports.updateProduct = async (req, res) => {
  try {
    const { shopId, productId } = req.params;
    const { name, price, desc, imgUrl, unitLabel, inStock, subCategory } = req.body;

    const setObj = {};
    if (name !== undefined) setObj['products.$.name'] = name;
    if (price !== undefined && !isNaN(price)) setObj['products.$.price'] = Number(price);
    if (desc !== undefined) setObj['products.$.desc'] = desc;
    if (imgUrl !== undefined) setObj['products.$.imgUrl'] = imgUrl;
    if (unitLabel !== undefined) setObj['products.$.unitLabel'] = unitLabel;
    if (subCategory !== undefined) setObj['products.$.subCategory'] = subCategory;
    if (inStock !== undefined) setObj['products.$.inStock'] = Boolean(inStock);

    const shop = await StoreShop.findOneAndUpdate(
      {
        $or: [{ shopId }, { _id: shopId.match(/^[0-9a-fA-F]{24}$/) ? shopId : null }],
        'products.id': productId,
      },
      { $set: setObj },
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

// 7. Get Online Riders Count
exports.getOnlineRidersCount = async (req, res) => {
  try {
    const count = await Rider.countDocuments({ isOnline: true });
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
    const { shopId, customer, items, distanceKm, paymentMethod } = req.body;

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
    let hasHeavySack = false;
    const validatedItems = [];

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

      // Proportional weight pricing check
      let unitPrice = dbProd.price;
      if (dbProd.weightSplit && item.weightKey) {
        const factorMap = { '100g': 0.1, '250g': 0.25, '500g': 0.5, '1kg': 1.0 };
        const factor = factorMap[item.weightKey] || 1.0;
        unitPrice = Math.round(dbProd.price * factor);
      }

      const itemQty = Math.max(1, parseInt(item.qty, 10) || 1);
      const itemSubtotal = unitPrice * itemQty;
      computedItemsTotal += itemSubtotal;

      if (dbProd.isHeavy || item.isHeavy) {
        hasHeavySack = true;
      }

      validatedItems.push({
        productId: dbProd.id,
        name: dbProd.name,
        subCategory: dbProd.subCategory || 'General',
        unitLabel: dbProd.unitLabel || item.weightKey || 'Standard',
        weightKey: item.weightKey || 'std',
        price: unitPrice,
        qty: itemQty,
        total: itemSubtotal,
        isHeavy: Boolean(dbProd.isHeavy || item.isHeavy),
      });
    }

    // Pre-order Validation C: At least 1 rider online
    const onlineRiderCount = await Rider.countDocuments({ isOnline: true });
    if (onlineRiderCount === 0) {
      return res.status(400).json({
        success: false,
        message: 'All ZIPPO riders are currently busy. Please try again shortly.',
      });
    }

    // Calculate delivery pricing (Order >= 100: FREE Delivery, Order < 100: ₹25)
    const dist = parseFloat(distanceKm) || shop.distanceKm || 1.5;
    const baseDeliveryFee = computedItemsTotal >= 100 ? 0 : 25;
    const distanceFee = 0;
    const heavyLoadFee = hasHeavySack ? 15 : 0; // ₹15 if 25kg rice sack in cart
    const totalDeliveryFee = baseDeliveryFee + distanceFee + heavyLoadFee;
    const grandTotal = computedItemsTotal + totalDeliveryFee;

    // Generate random 4-digit PINs
    const shopPickupPin = generate4DigitPin();
    const customerDeliveryPin = generate4DigitPin();
    const orderNumber = `STR-${Date.now().toString().slice(-4)}${Math.floor(10 + Math.random() * 90)}`;

    const newOrder = new StoreOrder({
      orderNumber,
      shopId: shop.shopId,
      shopName: shop.name,
      customer: {
        name: customer.name.trim(),
        phone: customer.phone.trim(),
        address: customer.address.trim(),
        area: customer.area ? customer.area.trim() : 'Melapalayam',
      },
      items: validatedItems,
      pricing: {
        itemsTotal: computedItemsTotal,
        distanceKm: dist,
        baseDeliveryFee,
        distanceFee,
        heavyLoadFee,
        totalDeliveryFee,
        grandTotal,
      },
      paymentMethod: paymentMethod || 'Cash on Delivery',
      status: 'PLACED',
      shopPickupPin,
      customerDeliveryPin,
    });

    await newOrder.save();

    // Log dual broadcast dispatch for monitoring & debugging
    console.log(`[Dual Broadcast] Store Order ${orderNumber} created!`);
    console.log(` -> Broadcasted to ${onlineRiderCount} online riders.`);
    console.log(` -> Dispatched to Shop "${shop.name}" (${shop.shopId}) with Pickup PIN: ${shopPickupPin}`);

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

// 10. Shopkeeper 4-Digit Pickup PIN Handover Verification
exports.verifyPickupPin = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { shopId, pickupPin } = req.body;

    if (!pickupPin) {
      return res.status(400).json({ success: false, message: '4-digit Pickup PIN is required' });
    }

    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (shopId && order.shopId !== shopId) {
      return res.status(403).json({ success: false, message: 'Unauthorized for this shop order' });
    }

    // Verify 4-digit PIN
    if (order.shopPickupPin !== pickupPin.toString().trim()) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Pickup PIN. Please ask the assigned rider for the correct 4-digit PIN.',
      });
    }

    // Mark Handed Over and transition status
    order.handover.isHandedOver = true;
    order.handover.verifiedPin = pickupPin.toString().trim();
    order.handover.handoverTimestamp = new Date();
    order.status = 'PICKED_UP';

    await order.save();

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

    // Atomic findOneAndUpdate locking status: 'PLACED'
    const lockedOrder = await StoreOrder.findOneAndUpdate(
      {
        _id: orderId,
        status: 'PLACED',
      },
      {
        $set: {
          status: 'ASSIGNED',
          rider: {
            riderId: riderId.match(/^[0-9a-fA-F]{24}$/) ? riderId : null,
            name: riderName || 'ZIPPO Rider',
            phone: riderPhone || '+91 98421 11299',
            assignedAt: new Date(),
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

    return res.status(200).json({
      success: true,
      message: 'Order accepted successfully!',
      order: lockedOrder,
    });
  } catch (err) {
    return res.status(500).json({ success: false, message: err.message });
  }
};

// 13. Rider Customer Delivery Completion (Verifies Customer Delivery PIN)
exports.completeStoreOrder = async (req, res) => {
  try {
    const { orderId } = req.params;
    const { deliveryPin, bypass } = req.body;

    const order = await StoreOrder.findById(orderId);
    if (!order) {
      return res.status(404).json({ success: false, message: 'Order not found' });
    }

    if (order.status === 'DELIVERED') {
      return res.status(200).json({ success: true, message: 'Order already delivered', order });
    }

    // Verify 4-digit Customer Delivery PIN (or bypass for offline test)
    if (!bypass && order.customerDeliveryPin !== deliveryPin?.toString().trim()) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Customer Delivery PIN. Please ask customer for the correct 4-digit PIN.',
      });
    }

    order.status = 'DELIVERED';
    order.deliveredAt = new Date();
    await order.save();

    // Increment rider deliveries if rider exists
    if (order.rider && order.rider.riderId) {
      await Rider.findByIdAndUpdate(order.rider.riderId, {
        $inc: { totalDeliveries: 1, totalOrders: 1, todayOrders: 1 },
      }).catch(() => {});
    }

    return res.status(200).json({
      success: true,
      message: 'Order successfully delivered to customer!',
      order,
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
