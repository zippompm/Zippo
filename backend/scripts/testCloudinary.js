require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const cloudinary = require('cloudinary').v2;

cloudinary.config({
  cloud_name: process.env.CLOUDINARY_CLOUD_NAME,
  api_key: process.env.CLOUDINARY_API_KEY,
  api_secret: process.env.CLOUDINARY_API_SECRET,
  secure: true,
});

async function testConnection() {
  console.log('Testing Cloudinary credentials for cloud:', process.env.CLOUDINARY_CLOUD_NAME);
  try {
    const res = await cloudinary.api.ping();
    console.log('✓ Cloudinary ping success:', res);
  } catch (err) {
    console.error('❌ Cloudinary ping error:', err.message);
  }
}

testConnection();
