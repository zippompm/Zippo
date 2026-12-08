const express = require('express');
const router = express.Router();
const { requireAdminAuth } = require('../utils/adminAuth');
const {
  loginAdmin,
  getDashboardStats,
  getLiveOrders,
  getRiderHistory,
  getAllRiders,
  getFeedbacks,
  getAdminAnalytics,
  updateShopDetailsAdmin,
  addShopProductAdmin,
  deleteShopProductAdmin,
  createRiderAdmin,
  updateRiderAdmin,
  updateOrderAdmin,
  getOrderTrackingAdmin,
  getOrderHistoryReport,
  getAppSettingsAdmin,
  updateAppSettingsAdmin,
  getPasswordsAdmin,
  updateShopPasswordAdmin,
} = require('../controllers/adminController');
const {
  getAllOffersAdmin,
  createOfferAdmin,
  updateOfferAdmin,
  deleteOfferAdmin,
} = require('../controllers/offerController');

// Admin Authentication
router.post('/login', loginAdmin);

// Dashboard Statistics & Active Dispatches
router.get('/dashboard', getDashboardStats);

// Customer Post-Order Feedback Records
router.get('/feedbacks', getFeedbacks);

// Live Orders (Real-time monitoring of all active orders and their assigned riders)
router.get('/live-orders', getLiveOrders);

// Rider History (Delivered and closed orders by riders)
router.get('/rider-history', getRiderHistory);

// All Riders overview
router.get('/riders', getAllRiders);

// Laptop Web Dashboard Full Analytics & Order History Report
router.get('/analytics', getAdminAnalytics);
router.get('/history', getOrderHistoryReport);

// Admin Direct Operations (Protected by signed Admin session token)
router.patch('/shops/:shopId', requireAdminAuth, updateShopDetailsAdmin);
router.post('/shops/:shopId/products', requireAdminAuth, addShopProductAdmin);
router.delete('/shops/:shopId/products/:productId', requireAdminAuth, deleteShopProductAdmin);
router.post('/riders', requireAdminAuth, createRiderAdmin);
router.patch('/riders/:riderId', requireAdminAuth, updateRiderAdmin);
router.get('/orders/:source/:orderId/tracking', requireAdminAuth, getOrderTrackingAdmin);
router.patch('/orders/:source/:orderId', requireAdminAuth, updateOrderAdmin);
router.get('/settings', getAppSettingsAdmin);
router.patch('/settings', requireAdminAuth, updateAppSettingsAdmin);

// Shop Offers & Promotions
router.get('/offers', requireAdminAuth, getAllOffersAdmin);
router.post('/offers', requireAdminAuth, createOfferAdmin);
router.patch('/offers/:id', requireAdminAuth, updateOfferAdmin);
router.delete('/offers/:id', requireAdminAuth, deleteOfferAdmin);

// Category & Shop Password Management
router.get('/passwords', requireAdminAuth, getPasswordsAdmin);
router.patch('/passwords/:shopId', requireAdminAuth, updateShopPasswordAdmin);

module.exports = router;
