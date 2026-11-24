/**
 * Cloudinary Media Service for ZIPPO Melapalayam
 * 
 * Uploads, compresses, and optimizes product & shop images.
 * Delivers images via Cloudinary Global CDN in WebP/AVIF format.
 */

let cloudinary = null;
try {
  cloudinary = require('cloudinary').v2;
} catch (e) {
  // Cloudinary package not installed yet, fallback gracefully
}

// Initialize Cloudinary with environment variables
const isConfigured = Boolean(
  process.env.CLOUDINARY_CLOUD_NAME &&
  process.env.CLOUDINARY_API_KEY &&
  process.env.CLOUDINARY_API_SECRET
);

if (cloudinary && isConfigured) {
  cloudinary.config({
    cloud_name: process.env.CLOUDINARY_CLOUD_NAME,
    api_key: process.env.CLOUDINARY_API_KEY,
    api_secret: process.env.CLOUDINARY_API_SECRET,
    secure: true,
  });
}

/**
 * Upload an image (base64, data URI, or remote HTTP URL) to Cloudinary
 * @param {string} imageSource Base64 string, data URI, or URL
 * @param {object} options folder, publicId, etc.
 * @returns {Promise<{success: boolean, url: string, publicId?: string}>}
 */
async function uploadProductImage(imageSource, options = {}) {
  const folder = options.folder || 'zippo-store/products';

  if (!cloudinary || !isConfigured) {
    // Graceful fallback for local development or before keys are entered
    console.warn('[Cloudinary] Cloudinary keys not configured in .env. Using mock CDN URL.');
    const mockId = 'prod_' + Date.now();
    return {
      success: true,
      url: imageSource.startsWith('http')
        ? imageSource
        : `https://images.unsplash.com/photo-1542838132-92c53300491e?auto=format&fit=crop&w=600&q=80`,
      publicId: mockId,
      isMock: true,
    };
  }

  try {
    const uploadRes = await cloudinary.uploader.upload(imageSource, {
      folder,
      public_id: options.publicId,
      overwrite: true,
      resource_type: 'image',
      transformation: [
        { width: 600, crop: 'limit' },
        { quality: 'auto:good' },
        { fetch_format: 'auto' },
      ],
    });

    return {
      success: true,
      url: uploadRes.secure_url,
      publicId: uploadRes.public_id,
      format: uploadRes.format,
      bytes: uploadRes.bytes,
    };
  } catch (err) {
    console.error('[Cloudinary Upload Error]', err.message);
    throw err;
  }
}

/**
 * Delete an image by its public_id
 * @param {string} publicId 
 */
async function deleteImage(publicId) {
  if (!cloudinary || !isConfigured || !publicId) return;
  try {
    await cloudinary.uploader.destroy(publicId);
  } catch (err) {
    console.error('[Cloudinary Delete Error]', err.message);
  }
}

/**
 * Convert any Cloudinary image URL to an optimized thumbnail
 * @param {string} originalUrl 
 * @param {number} width 
 * @returns {string}
 */
function getOptimizedThumbnail(originalUrl, width = 400) {
  if (!originalUrl || !originalUrl.includes('res.cloudinary.com')) {
    return originalUrl;
  }
  return originalUrl.replace('/upload/', `/upload/w_${width},c_fill,q_auto,f_auto/`);
}

module.exports = {
  uploadProductImage,
  deleteImage,
  getOptimizedThumbnail,
  isConfigured,
};
