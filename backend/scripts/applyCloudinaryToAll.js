require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');

const MONGODB_URI =
  process.env.MONGODB_URI ||
  process.env.MONGO_URI ||
  'mongodb+srv://mani:mani123@image-generator.x56ji.mongodb.net/?appName=Image-generator';

const StoreShop = require('../models/StoreShop');
const mapping = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'cloudinary_mapping.json'), 'utf-8'));

// Smart resolver from old asset path or product keywords to Cloudinary URL
function resolveCloudinary(targetStr) {
  if (!targetStr) return null;
  const clean = targetStr.toLowerCase().replace(/[-_]/g, '');

  for (const [key, cdnUrl] of Object.entries(mapping)) {
    const keyClean = key.toLowerCase().replace(/[-_]/g, '');
    const filename = path.basename(key, path.extname(key)).toLowerCase().replace(/[-_]/g, '');

    if (keyClean.includes(clean) || clean.includes(filename) || filename.includes(clean)) {
      return cdnUrl;
    }
  }

  // Common fallbacks from mapping
  if (clean.includes('chicken') || clean.includes('broiler')) return mapping['assets/Meat/broiler_chicken.jpg'];
  if (clean.includes('mutton') || clean.includes('velladu') || clean.includes('semmari')) return mapping['assets/Meat/mutton.jpg'];
  if (clean.includes('fish') || clean.includes('vanjaram') || clean.includes('seafood')) return mapping['assets/Meat/vanjaram_seer_fish.jpg'];
  if (clean.includes('beef')) return mapping['assets/Meat/beef.jpg'];
  if (clean.includes('notebook') || clean.includes('classmate')) return mapping['assets/Stationery/Notes/long_size_ruled_notebook.jpg'];
  if (clean.includes('pen')) return mapping['assets/Stationery/Pen_and_Pencil/ballpoint_pen.jpg'];
  if (clean.includes('geometry') || clean.includes('pencil') || clean.includes('pad')) return mapping['assets/Stationery/Pen_and_Pencil/scale_geometry_box.jpg'];
  if (clean.includes('chart') || clean.includes('craft') || clean.includes('xerox')) return mapping['assets/Stationery/Sheets/chart_paper.jpg'];
  if (clean.includes('rosemilk')) return mapping['assets/Juice_Shop/Cool_Bar_Specials/rose_milk.jpg'];
  if (clean.includes('watermelon')) return mapping['assets/Juice_Shop/Fresh_Juices/watermelon_juice.jpg'];
  if (clean.includes('pomegranate')) return mapping['assets/Juice_Shop/Fresh_Juices/pomegranate_juice.jpg'];
  if (clean.includes('sharjah')) return mapping['assets/Juice_Shop/Sharjah_Shakes/sharjah_shake.jpg'];
  if (clean.includes('jigarthanda')) return mapping['assets/Juice_Shop/Cool_Bar_Specials/jigarthanda.jpg'];

  return null;
}

// 1. Update customer_home_screen.dart hardcoded asset paths
function updateCustomerHomeScreen() {
  const file = path.join(__dirname, '..', '..', 'frontend', 'lib', 'screens', 'customer', 'customer_home_screen.dart');
  let content = fs.readFileSync(file, 'utf-8');

  const replacements = [
    ["'assets/meat/chicken/broiler-chicken.jpg'", `'${mapping['assets/Meat/broiler_chicken.jpg']}'`],
    ["'assets/meat/mutton/velladu-mutton.jpg'", `'${mapping['assets/Meat/mutton.jpg']}'`],
    ["'assets/meat/fish/vanjaram-fish.jpg'", `'${mapping['assets/Meat/vanjaram_seer_fish.jpg']}'`],
    ["'assets/meat/beef/beef-boneless.jpg'", `'${mapping['assets/Meat/beef.jpg']}'`],
    ["'assets/stationary/classmate-notebook.jpg'", `'${mapping['assets/Stationery/Notes/long_size_ruled_notebook.jpg']}'`],
    ["'assets/stationary/reynolds-pen-pack.jpg'", `'${mapping['assets/Stationery/Pen_and_Pencil/ballpoint_pen.jpg']}'`],
    ["'assets/stationary/geometry-box.jpg'", `'${mapping['assets/Stationery/Pen_and_Pencil/scale_geometry_box.jpg']}'`],
    ["'assets/stationary/chart-papers.jpg'", `'${mapping['assets/Stationery/Sheets/chart_paper.jpg']}'`],
  ];

  for (const [target, repl] of replacements) {
    if (content.includes(target)) {
      content = content.split(target).join(repl);
      console.log(`✓ customer_home_screen.dart: Replaced ${target} -> Cloudinary URL`);
    }
  }

  fs.writeFileSync(file, content, 'utf-8');
}

// 2. Update store_v2_data.dart hardcoded asset paths
function updateStoreV2Data() {
  const file = path.join(__dirname, '..', '..', 'frontend', 'lib', 'models', 'store_v2_data.dart');
  let content = fs.readFileSync(file, 'utf-8');

  // Replace any assets/meat, assets/stationary, assets/juice with Cloudinary
  const assetRegex = /'(assets\/(?:meat|stationary|juice|bakery)\/[^']+)'/g;
  let match;
  let count = 0;
  const toReplace = new Map();

  while ((match = assetRegex.exec(content)) !== null) {
    const rawAsset = match[1];
    const resolved = resolveCloudinary(rawAsset);
    if (resolved) {
      toReplace.set(`'${rawAsset}'`, `'${resolved}'`);
    }
  }

  for (const [oldVal, newVal] of toReplace.entries()) {
    content = content.split(oldVal).join(newVal);
    count++;
  }

  fs.writeFileSync(file, content, 'utf-8');
  console.log(`✓ store_v2_data.dart: Replaced ${count} asset paths with Cloudinary URLs.`);
}

// 3. Update MongoDB StoreShop documents with Cloudinary URLs
async function updateMongoShops() {
  console.log('Connecting to MongoDB Atlas...');
  await mongoose.connect(MONGODB_URI, { dbName: 'melapalayam_delivery' });
  console.log('✓ Connected to MongoDB');

  const shops = await StoreShop.find({});
  console.log(`Found ${shops.length} shops in MongoDB. Updating products with Cloudinary URLs...`);

  let updatedProducts = 0;

  for (const shop of shops) {
    let modified = false;

    if (shop.coverUrl && !shop.coverUrl.startsWith('https://res.cloudinary.com')) {
      const resolvedCover = resolveCloudinary(shop.coverUrl) || resolveCloudinary(shop.name);
      if (resolvedCover) {
        shop.coverUrl = resolvedCover;
        modified = true;
      }
    }

    if (shop.products && Array.isArray(shop.products)) {
      for (const prod of shop.products) {
        if (!prod.imgUrl || !prod.imgUrl.startsWith('https://res.cloudinary.com')) {
          const resolved = resolveCloudinary(prod.imgUrl) || resolveCloudinary(prod.name);
          if (resolved) {
            prod.imgUrl = resolved;
            modified = true;
            updatedProducts++;
          }
        }
      }
    }

    if (modified) {
      await shop.save();
      console.log(` -> Updated MongoDB shop: ${shop.name} (${shop.shopId})`);
    }
  }

  console.log(`✓ MongoDB: Successfully updated ${updatedProducts} products with Cloudinary CDN URLs!`);
  await mongoose.disconnect();
}

async function main() {
  console.log('=== APPLYING CLOUDINARY CDN URLS ACROSS ALL FILES & DB ===');
  updateCustomerHomeScreen();
  updateStoreV2Data();
  await updateMongoShops();
  console.log('🎉 ALL APPLICATION FILES & MONGODB SYNCED WITH CLOUDINARY!');
}

main().catch(console.error);
