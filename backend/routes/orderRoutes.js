const express = require('express');
const router = express.Router();
const {
  createOrder,
  getOrderById,
  getCustomerOrders,
  getCustomerActiveOrder,
  getRiderActiveOrders,
  getAvailableOrders,
  claimOrder,
  updateMilestone,
  completeDelivery,
  cancelOrder,
  submitOrderFeedback,
} = require('../controllers/orderController');

// Guest Customer Endpoints
router.post('/', createOrder);
router.get('/customer/:phone/active', getCustomerActiveOrder);
router.get('/customer/:phone', getCustomerOrders);
router.get('/:id', getOrderById);
router.post('/:orderId/cancel', cancelOrder);
router.post('/:orderId/feedback', submitOrderFeedback);

// Rider Order Operations
router.get('/pool/available', getAvailableOrders);
router.get('/rider/:riderId/active', getRiderActiveOrders);
router.post('/:orderId/claim', claimOrder); // Atomic lock
router.patch('/:orderId/milestone', updateMilestone); // Sliding milestone progress
router.post('/:orderId/complete', completeDelivery); // OTP verify / bypass

module.exports = router;
