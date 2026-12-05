const express = require('express');
const router = express.Router();
const {
  shopLogin,
  getShops,
  getShopById,
  updateShopTiming,
  updateProductStock,
  updateProductPrice,
  updateProduct,
  uploadMedia,
  getPublicSettings,
  getOnlineRidersCount,
  createStoreOrder,
  getShopOrders,
  verifyPickupPin,
  getRiderStorePool,
  claimStoreOrder,
  markStoreOrderPickedByRider,
  completeStoreOrder,
  getCustomerOrders,
  getActiveUpiScanner,
  registerShopFcmToken,
  getRiderActiveStoreOrder,
  getRiderCompletedStoreOrders,
  getStoreOrderById,
  cancelStoreOrder,
  getShopAnalytics,
} = require('../controllers/storeController');
const { getActiveOffers } = require('../controllers/offerController');

// 1. Shop Owner Authentication
router.post('/auth/login', shopLogin);

// 2. Shop Directory & Catalog Operations
router.get('/shops', getShops);
router.get('/shops/:shopId', getShopById);
router.get('/shops/:shopId/analytics', getShopAnalytics);
router.patch('/shops/:shopId/timing', updateShopTiming);
router.patch('/shops/:shopId/products/:productId', updateProduct);
router.patch('/shops/:shopId/products/:productId/stock', updateProductStock);
router.patch('/shops/:shopId/products/:productId/price', updateProductPrice);
router.post('/upload', uploadMedia);

// 3. Online Rider Availability Count, Offers & Global Settings
router.get('/offers', getActiveOffers);
router.get('/settings', getPublicSettings);
router.get('/riders/online-count', getOnlineRidersCount);

// 4. Store Orders Lifecycle & Rotating UPI Scanner
router.get('/upi-scanner', getActiveUpiScanner);
router.post('/shops/:shopId/fcm-token', registerShopFcmToken);
router.post('/orders', createStoreOrder);
router.get('/orders/shop/:shopId', getShopOrders);
router.get('/orders/customer/:phone', getCustomerOrders);
router.get('/orders/:orderId', getStoreOrderById);
router.post('/orders/:orderId/cancel', cancelStoreOrder);
router.post('/orders/:orderId/verify-pickup', verifyPickupPin);

// 5. Rider Pool Operations for Store Orders
router.get('/orders/rider/pool', getRiderStorePool);
router.get('/orders/rider/:riderId/active', getRiderActiveStoreOrder);
router.get('/orders/rider/:riderId/history', getRiderCompletedStoreOrders);
router.post('/orders/:orderId/claim', claimStoreOrder);
router.post('/orders/:orderId/rider-pickup', markStoreOrderPickedByRider);
router.post('/orders/:orderId/complete', completeStoreOrder);

module.exports = router;
