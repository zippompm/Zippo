require('dotenv').config();
const path = require('path');
const express = require('express');
const cors = require('cors');
const compression = require('compression');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const connectDB = require('./config/db');
const StoreShop = require('./models/StoreShop');
const Rider = require('./models/Rider');
const AppSettings = require('./models/AppSettings');
const cacheManager = require('./utils/cacheManager');

// Connect to MongoDB Atlas and auto-seed StoreShops/Riders if running on a fresh/separate DB
connectDB().then(async () => {
  try {
    const shopCount = await StoreShop.countDocuments();
    if (shopCount === 0) {
      console.log('[Auto-Seed] StoreShop collection is empty — seeding all Melapalayam stores...');
      const { shopsData } = require('./seedStore');
      for (const shop of shopsData) {
        await StoreShop.findOneAndUpdate(
          { shopId: shop.shopId },
          { $set: shop },
          { upsert: true, new: true }
        );
      }
      await AppSettings.findOneAndUpdate(
        { key: 'global' },
        {
          $setOnInsert: { key: 'global' },
          $set: {
            distanceSlabs: [
              { maxKm: 3, fee: 24 },
              { maxKm: 6, fee: 34 },
              { maxKm: 10, fee: 44 },
            ],
          },
        },
        { upsert: true }
      );
      cacheManager.flush();
      console.log(`[Auto-Seed] ✅ Seeded ${shopsData.length} partner stores & 3-tier distance slabs.`);
    }

    const riderCount = await Rider.countDocuments();
    if (riderCount === 0) {
      console.log('[Auto-Seed] Rider collection is empty — seeding default riders...');
      const { defaultRiders } = require('./seedStore');
      for (const r of defaultRiders) {
        await Rider.findOneAndUpdate(
          { phone: r.phone },
          {
            $set: {
              name: r.name,
              phone: r.phone,
              password: r.password,
              isOnline: true,
              lastActiveDate: new Date(),
            },
          },
          { upsert: true }
        );
      }
      console.log(`[Auto-Seed] ✅ Seeded ${defaultRiders.length} default riders (online).`);
    }

    // Sync Leezy Cafe menu, profile logo & product images from seedStore
    const leezy = await StoreShop.findOne({ shopId: 'cafe-lazzy' }).select('name coverUrl products.imgUrl').lean();
    const leezyProfile = 'https://res.cloudinary.com/pyinpnev/image/upload/v1796484669/zippo-store/Cafe/leezy_cafe_profile.jpg';
    const leezyMissingImgs = leezy && Array.isArray(leezy.products) && leezy.products.some((p) => !p.imgUrl);
    if (leezy && (leezy.name !== 'Leezy Cafe (லீஸி கஃபே)' || leezy.coverUrl !== leezyProfile || leezyMissingImgs)) {
      const { shopsData } = require('./seedStore');
      const leezySeed = shopsData.find((s) => s.shopId === 'cafe-lazzy');
      if (leezySeed) {
        await StoreShop.findOneAndUpdate(
          { shopId: 'cafe-lazzy' },
          { $set: leezySeed },
          { upsert: true }
        );
        cacheManager.delPrefix('store_shop');
        console.log(`[Auto-Seed] ✅ Synced Leezy Cafe menu (${leezySeed.products.length} products).`);
      }
    }

    // Sync Seenilala & Mohideen Store bakery menus, Friday closure & time-based Puffs/Rolls rules
    const { shopsData: allSeedShops } = require('./seedStore');
    for (const bakeryId of ['bakery-seenilala', 'bakery-mohideen']) {
      const liveBakery = await StoreShop.findOne({ shopId: bakeryId }).select('fridayClosedStart products.id products.price').lean();
      const firstHalwa = liveBakery && (liveBakery.products || []).find((p) => p.id === 'see-hl-1');
      const needsPriceSync = bakeryId === 'bakery-seenilala' && (!firstHalwa || firstHalwa.price !== 340);
      if (liveBakery && (!liveBakery.fridayClosedStart || (liveBakery.products || []).length < 90 || needsPriceSync)) {
        const seedBakery = allSeedShops.find((s) => s.shopId === bakeryId);
        if (seedBakery) {
          await StoreShop.findOneAndUpdate(
            { shopId: bakeryId },
            { $set: seedBakery },
            { upsert: true }
          );
          cacheManager.delPrefix('store_shop');
          console.log(`[Auto-Seed] ✅ Synced ${bakeryId} (${seedBakery.products.length} products, Friday 12:00-14:30 closed).`);
        }
      }
    }

    // Migrate legacy 'zippo123' shop passwords to category-based codes (b001, r001, etc.)
    const legacyPwdShops = await StoreShop.find({ password: 'zippo123' }).select('shopId').lean();
    if (legacyPwdShops.length > 0) {
      for (const ls of legacyPwdShops) {
        const seedMatch = allSeedShops.find((s) => s.shopId === ls.shopId);
        if (seedMatch && seedMatch.password) {
          await StoreShop.updateOne({ shopId: ls.shopId }, { $set: { password: seedMatch.password } });
        }
      }
      console.log(`[Auto-Seed] ✅ Migrated ${legacyPwdShops.length} shops to category-based passwords.`);
    }

    // Sync Hotel Taj split timings/afternoon menu & 5 Cloudinary shop covers
    const liveTaj = await StoreShop.findOne({ shopId: 'hotel-taj' }).select('phone openTime coverUrl products.id').lean();
    const hasAftParotta = liveTaj && Array.isArray(liveTaj.products) && liveTaj.products.some((p) => p.id === 'taj-aft-6');
    if (liveTaj && (liveTaj.openTime !== '11:45' || !String(liveTaj.coverUrl || '').includes('cloudinary') || !hasAftParotta)) {
      const tajSeed = allSeedShops.find((s) => s.shopId === 'hotel-taj');
      if (tajSeed) {
        await StoreShop.findOneAndUpdate({ shopId: 'hotel-taj' }, { $set: tajSeed }, { upsert: true });
        console.log('[Auto-Seed] ✅ Synced Hotel Taj split timings, contacts & afternoon menu.');
      }
    }
    for (const sid of ['juice-aj', 'juice-alsaudia', 'bakery-mohideen', 'bakery-seenilala']) {
      const liveShop = await StoreShop.findOne({ shopId: sid }).select('coverUrl').lean();
      const seedShop = allSeedShops.find((s) => s.shopId === sid);
      if (liveShop && seedShop && liveShop.coverUrl !== seedShop.coverUrl) {
        await StoreShop.updateOne({ shopId: sid }, { $set: { coverUrl: seedShop.coverUrl } });
      }
    }

    // Seed newly added shops (3 Fast Food shops + Barith Cool Bar) if missing
    for (const newSid of ['fastfood-1', 'fastfood-2', 'fastfood-3', 'juice-barith']) {
      const exists = await StoreShop.exists({ shopId: newSid });
      if (!exists) {
        const seedNew = allSeedShops.find((s) => s.shopId === newSid);
        if (seedNew) {
          await StoreShop.create(seedNew);
          console.log(`[Auto-Seed] ✅ Added new shop: ${seedNew.name}`);
        }
      }
    }

    // Sync KSP Fast Food & KS Fast Food if they still have placeholder names
    const kspLive = await StoreShop.findOne({ shopId: 'fastfood-1' }).select('name').lean();
    if (kspLive && kspLive.name === 'Melapalayam Fast Food Corner') {
      const kspSeed = allSeedShops.find((s) => s.shopId === 'fastfood-1');
      if (kspSeed) {
        await StoreShop.findOneAndUpdate({ shopId: 'fastfood-1' }, { $set: kspSeed });
        console.log('[Auto-Seed] ✅ Updated fastfood-1 to KSP Fast Food.');
      }
    }
    const ksLive = await StoreShop.findOne({ shopId: 'fastfood-2' }).select('name').lean();
    if (ksLive && ksLive.name === 'Bismillah Fast Food & Chats') {
      const ksSeed = allSeedShops.find((s) => s.shopId === 'fastfood-2');
      if (ksSeed) {
        await StoreShop.findOneAndUpdate({ shopId: 'fastfood-2' }, { $set: ksSeed });
        console.log('[Auto-Seed] ✅ Updated fastfood-2 to KS Fast Food.');
      }
    }
    cacheManager.delPrefix('store_shop');
  } catch (err) {
    console.error('[Auto-Seed Error]:', err.message);
  }
});

const app = express();

// Trust Render / reverse-proxy headers so rate limiting tracks real client IPs
app.set('trust proxy', 1);

// Security headers (CSP disabled so inline scripts in admin.html/store.html & Cloudinary CDN work cleanly)
app.use(
  helmet({
    contentSecurityPolicy: false,
    crossOriginEmbedderPolicy: false,
  })
);

// Middlewares
app.use(compression());
app.use(cors());
app.use(express.json({ limit: '5mb' }));

// Rate Limiters (tuned for Render Free 512 MB + multi-user shared mobile IPs + polling)
const apiLimiter = rateLimit({
  windowMs: 60 * 1000, // 1 minute
  max: 180, // 180 req/min per IP (supports active Rider/Shop/Admin polling & shared Wi-Fi/CGNAT)
  standardHeaders: true,
  legacyHeaders: false,
  skip: (req) => req.path === '/health', // Never block UptimeRobot keep-alive pings
  message: {
    success: false,
    message: 'Too many requests. Please wait a moment and try again.',
  },
});

const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 minutes
  max: 25, // Brute-force protection on login endpoints
  standardHeaders: true,
  legacyHeaders: false,
  message: {
    success: false,
    message: 'Too many login attempts. Please try again after 15 minutes.',
  },
});

const writeLimiter = rateLimit({
  windowMs: 60 * 1000, // 1 minute
  max: 20, // Prevent order/upload spam while allowing normal bursts
  standardHeaders: true,
  legacyHeaders: false,
  message: {
    success: false,
    message: 'Too many submissions in a short time. Please wait a moment.',
  },
});

app.use('/api', apiLimiter);
app.use('/api/riders/login', authLimiter);
app.use('/api/store/auth/login', authLimiter);
app.use('/api/admin/login', authLimiter);
app.post('/api/store/orders', writeLimiter);
app.post('/api/orders', writeLimiter);
app.post('/api/store/upload', writeLimiter);

// Routes
const orderRoutes = require('./routes/orderRoutes');
const riderRoutes = require('./routes/riderRoutes');
const adminRoutes = require('./routes/adminRoutes');
const notificationRoutes = require('./routes/notificationRoutes');
const storeRoutes = require('./routes/storeRoutes');

// Isolated V2 Store API Routes
app.use('/api/store', storeRoutes);

// Existing Legacy V1 Errand / Delivery Routes (100% Intact)
app.use('/api/orders', orderRoutes);
app.use('/api/riders', riderRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/notifications', notificationRoutes);

// Store Web Application Endpoint
app.get('/store', (req, res) => {
  res.sendFile(path.join(__dirname, '..', 'try.html'));
});

// Public Policy & Compliance Endpoints (Google Play Store)
app.use(express.static(path.join(__dirname, 'public')));
app.get('/privacy', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'privacy.html'));
});
app.get('/delete-account', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'delete-account.html'));
});

// Root Endpoint: Serve ZIPPO Store Web App
app.get('/', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

// Root & Health Check Endpoint
app.get('/api/health', (req, res) => {
  res.status(200).json({
    status: 'online',
    service: 'ZIPPO Express Backend',
    region: 'Melapalayam, Tirunelveli',
    timestamp: new Date().toISOString(),
  });
});

// Error handling middleware
app.use((err, req, res, next) => {
  console.error('[Unhandled Error]:', err.stack);
  res.status(500).json({
    success: false,
    message: err.message || 'Internal Server Error',
  });
});

const PORT = process.env.PORT || 5000;
app.listen(PORT, '0.0.0.0', () => {
  console.log(`🚀 [Melapalayam Server Running]: http://0.0.0.0:${PORT}`);
});
