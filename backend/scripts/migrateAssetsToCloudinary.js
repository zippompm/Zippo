require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const cloudinary = require('cloudinary').v2;

cloudinary.config({
  cloud_name: process.env.CLOUDINARY_CLOUD_NAME,
  api_key: process.env.CLOUDINARY_API_KEY,
  api_secret: process.env.CLOUDINARY_API_SECRET,
  secure: true,
});

const MONGODB_URI =
  process.env.MONGODB_URI ||
  process.env.MONGO_URI ||
  'mongodb+srv://mani:mani123@image-generator.x56ji.mongodb.net/?appName=Image-generator';

const StoreShop = require('../models/StoreShop');

// Root assets directory
const ASSETS_ROOT = path.join(__dirname, '..', '..', 'frontend', 'assets');
const MAPPING_FILE = path.join(__dirname, '..', 'cloudinary_mapping.json');

// Brand assets to keep locally in assets/
const KEEP_LOCAL = new Set([
  'assets/logo.png',
  'assets/download_qr.png',
  'assets/ZIPPO_QR.png',
]);

function getAllAssetFiles(dir, fileList = []) {
  if (!fs.existsSync(dir)) return fileList;
  const files = fs.readdirSync(dir);
  for (const file of files) {
    const fullPath = path.join(dir, file);
    const stat = fs.statSync(fullPath);
    if (stat.isDirectory()) {
      getAllAssetFiles(fullPath, fileList);
    } else {
      const ext = path.extname(file).toLowerCase();
      if (['.jpg', '.jpeg', '.png', '.webp'].includes(ext)) {
        const relPath = path.relative(path.join(ASSETS_ROOT, '..'), fullPath).replace(/\\/g, '/');
        if (!KEEP_LOCAL.has(relPath)) {
          fileList.push({ fullPath, relPath, file });
        }
      }
    }
  }
  return fileList;
}

async function uploadInBatches(items, batchSize, fn) {
  const results = [];
  for (let i = 0; i < items.length; i += batchSize) {
    const batch = items.slice(i, i + batchSize);
    const batchResults = await Promise.all(batch.map(fn));
    results.push(...batchResults);
    console.log(`Progress: ${Math.min(i + batchSize, items.length)} / ${items.length} uploaded...`);
  }
  return results;
}

async function migrate() {
  console.log('========================================================');
  console.log('🚀 ZIPPO ASSETS -> CLOUDINARY MIGRATION STARTED');
  console.log('Target Cloudinary Cloud:', process.env.CLOUDINARY_CLOUD_NAME);
  console.log('========================================================\n');

  // Load existing mapping if available
  let urlMapping = {};
  if (fs.existsSync(MAPPING_FILE)) {
    try {
      urlMapping = JSON.parse(fs.readFileSync(MAPPING_FILE, 'utf-8'));
    } catch (_) {}
  }

  const assetFiles = getAllAssetFiles(ASSETS_ROOT);
  console.log(`Found ${assetFiles.length} product/catalog images to migrate to Cloudinary.\n`);

  let uploadedCount = 0;
  let skippedCount = 0;

  const uploadTask = async (item) => {
    const { fullPath, relPath, file } = item;
    if (urlMapping[relPath]) {
      skippedCount++;
      return { relPath, url: urlMapping[relPath] };
    }

    const cleanName = path.basename(file, path.extname(file)).replace(/[^a-zA-Z0-9_-]/g, '_');
    const folderParts = path.dirname(relPath).split('/').slice(1).join('/');
    const folder = `zippo-store/${folderParts}`;

    try {
      const uploadRes = await cloudinary.uploader.upload(fullPath, {
        folder,
        public_id: cleanName,
        overwrite: true,
        resource_type: 'image',
        transformation: [
          { width: 600, crop: 'limit' },
          { quality: 'auto:good' },
          { fetch_format: 'auto' },
        ],
      });

      urlMapping[relPath] = uploadRes.secure_url;
      uploadedCount++;
      return { relPath, url: uploadRes.secure_url };
    } catch (err) {
      console.error(`❌ Failed to upload ${relPath}:`, err.message);
      return { relPath, error: err.message };
    }
  };

  // Upload with concurrency of 5
  await uploadInBatches(assetFiles, 5, uploadTask);

  // Save mapping file
  fs.writeFileSync(MAPPING_FILE, JSON.stringify(urlMapping, null, 2), 'utf-8');
  console.log(`\n✓ Upload phase complete! Uploaded: ${uploadedCount}, Already in mapping: ${skippedCount}`);
  console.log(`✓ Saved mapping to ${MAPPING_FILE}\n`);

  // Connect to MongoDB and update StoreShop product URLs
  console.log('Connecting to MongoDB to update StoreShop product image URLs...');
  await mongoose.connect(MONGODB_URI, { dbName: 'melapalayam_delivery' });
  console.log('✓ Connected to MongoDB');

  const shops = await StoreShop.find({});
  let updatedProductsCount = 0;

  for (const shop of shops) {
    let shopModified = false;

    // Check coverUrl
    if (shop.coverUrl && urlMapping[shop.coverUrl]) {
      shop.coverUrl = urlMapping[shop.coverUrl];
      shopModified = true;
    }

    // Check each product
    if (shop.products && Array.isArray(shop.products)) {
      for (const prod of shop.products) {
        if (prod.imgUrl && urlMapping[prod.imgUrl]) {
          prod.imgUrl = urlMapping[prod.imgUrl];
          shopModified = true;
          updatedProductsCount++;
        } else if (prod.imgUrl) {
          // Check case-insensitive or basename match
          const base = path.basename(prod.imgUrl);
          for (const [k, v] of Object.entries(urlMapping)) {
            if (path.basename(k) === base) {
              prod.imgUrl = v;
              shopModified = true;
              updatedProductsCount++;
              break;
            }
          }
        }
      }
    }

    if (shopModified) {
      await shop.save();
      console.log(` -> Updated shop: ${shop.name} (${shop.shopId})`);
    }
  }

  console.log(`\n✓ MongoDB Update Complete! Updated ${updatedProductsCount} product image URLs in database.`);

  console.log('\n========================================================');
  console.log('🎉 CLOUDINARY MIGRATION COMPLETED SUCCESSFULLY!');
  console.log('========================================================\n');
  await mongoose.disconnect();
}

migrate().catch((err) => {
  console.error('Fatal migration error:', err);
  process.exit(1);
});
