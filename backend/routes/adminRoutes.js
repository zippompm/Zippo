const express = require('express');
const router = express.Router();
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
  getOrderHistoryReport,
  getAppSettingsAdmin,
  updateAppSettingsAdmin,
} = require('../controllers/adminController');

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

// Admin Direct Operations (Shops, Products, Riders, Orders)
router.patch('/shops/:shopId', updateShopDetailsAdmin);
router.post('/shops/:shopId/products', addShopProductAdmin);
router.delete('/shops/:shopId/products/:productId', deleteShopProductAdmin);
router.post('/riders', createRiderAdmin);
router.patch('/riders/:riderId', updateRiderAdmin);
router.patch('/orders/:source/:orderId', updateOrderAdmin);
router.get('/settings', getAppSettingsAdmin);
router.patch('/settings', updateAppSettingsAdmin);

module.exports = router;
