require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const mongoose = require('mongoose');
const StoreOrder = require('../models/StoreOrder');
const Order = require('../models/Order');
const Broadcast = require('../models/Broadcast');
const NotificationTemp = require('../models/NotificationTemp');
const Feedback = require('../models/Feedback');
const Rider = require('../models/Rider');
const StoreShop = require('../models/StoreShop');
const cacheManager = require('../utils/cacheManager');

const MONGODB_URI =
  process.env.MONGODB_URI ||
  process.env.MONGO_URI ||
  'mongodb://127.0.0.1:27017/melapalayam_delivery';

async function freshReset() {
  console.log('========================================================');
  console.log('🧹 ZIPPO FRESH LAUNCH RESET STARTED');
  console.log('========================================================');

  await mongoose.connect(MONGODB_URI, { dbName: 'melapalayam_delivery' });
  console.log('✓ Connected to MongoDB (melapalayam_delivery)\n');

  const [beforeStoreOrders, beforeOrders, beforeBroadcasts, beforeNotifs, beforeFeedback, shopsCount, ridersCount] =
    await Promise.all([
      StoreOrder.countDocuments(),
      Order.countDocuments(),
      Broadcast.countDocuments(),
      NotificationTemp.countDocuments(),
      Feedback.countDocuments(),
      StoreShop.countDocuments(),
      Rider.countDocuments(),
    ]);

  console.log('Before Reset:');
  console.log(`  StoreOrders:       ${beforeStoreOrders}`);
  console.log(`  Legacy Orders:     ${beforeOrders}`);
  console.log(`  Broadcasts:        ${beforeBroadcasts}`);
  console.log(`  NotificationTemps: ${beforeNotifs}`);
  console.log(`  Feedbacks:         ${beforeFeedback}`);
  console.log(`  StoreShops (kept): ${shopsCount}`);
  console.log(`  Riders (kept):     ${ridersCount}\n`);

  const [delStoreOrders, delOrders, delBroadcasts, delNotifs, delFeedback, resetRiders] =
    await Promise.all([
      StoreOrder.deleteMany({}),
      Order.deleteMany({}),
      Broadcast.deleteMany({}),
      NotificationTemp.deleteMany({}),
      Feedback.deleteMany({}),
      Rider.updateMany(
        {},
        {
          $set: {
            isOnline: false,
            isTemporarilyStopped: false,
            totalDeliveries: 0,
            totalOrders: 0,
            totalEarnings: 0,
            todayOrders: 0,
            todayEarnings: 0,
            cashEarnings: 0,
            upiEarnings: 0,
            todayCashOrders: 0,
            todayUpiOrders: 0,
          },
        }
      ),
    ]);

  cacheManager.flush();

  console.log('Reset Completed:');
  console.log(`  ✓ Deleted StoreOrders:       ${delStoreOrders.deletedCount}`);
  console.log(`  ✓ Deleted Legacy Orders:     ${delOrders.deletedCount}`);
  console.log(`  ✓ Deleted Broadcasts:        ${delBroadcasts.deletedCount}`);
  console.log(`  ✓ Deleted NotificationTemps: ${delNotifs.deletedCount}`);
  console.log(`  ✓ Deleted Feedbacks:         ${delFeedback.deletedCount}`);
  console.log(`  ✓ Reset Rider stats to 0:    ${resetRiders.modifiedCount} riders`);
  console.log(`  ✓ Preserved StoreShops:      ${shopsCount} shops & all products untouched`);
  console.log('  ✓ Flushed in-memory cache');
  console.log('========================================================\n');

  await mongoose.disconnect();
}

freshReset().catch((err) => {
  console.error('❌ Fresh reset failed:', err);
  process.exit(1);
});
