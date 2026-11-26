const mongoose = require('mongoose');

const connectDB = async () => {
  try {
    const uri = process.env.MONGODB_URI || process.env.MONGO_URI || 'mongodb://127.0.0.1:27017/melapalayam_delivery';
    const conn = await mongoose.connect(uri, {
      autoIndex: true, // Builds unique & compound indexes automatically
      dbName: 'melapalayam_delivery',
      maxPoolSize: 25, // Tuned for Render Free (512 MB) + MongoDB Atlas M0 concurrency
      minPoolSize: 2,
      serverSelectionTimeoutMS: 5000,
      socketTimeoutMS: 45000,
    });
    console.log(`[MongoDB Connected]: ${conn.connection.host} / ${conn.connection.name}`);
  } catch (error) {
    console.error(`[MongoDB Connection Error]: ${error.message}`);
    process.exit(1);
  }
};

module.exports = connectDB;
