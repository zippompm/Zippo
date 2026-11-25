require('dotenv').config();
const path = require('path');
const express = require('express');
const cors = require('cors');
const compression = require('compression');
const connectDB = require('./config/db');

// Connect to MongoDB Atlas
connectDB();

const app = express();

// Middlewares
app.use(compression());
app.use(cors());
app.use(express.json({ limit: '5mb' }));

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
