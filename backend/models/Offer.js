const mongoose = require('mongoose');

const offerProductSchema = new mongoose.Schema(
  {
    productId: { type: String, required: true, trim: true },
    productName: { type: String, required: true, trim: true },
    subCategory: { type: String, default: 'General', trim: true },
    unitLabel: { type: String, default: 'Standard', trim: true },
    imgUrl: { type: String, default: '' },
    originalPrice: { type: Number, required: true, min: 0 },
    offerPrice: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

const offerSchema = new mongoose.Schema(
  {
    shopId: { type: String, required: true, trim: true, index: true },
    shopName: { type: String, default: '', trim: true },
    shopCoverUrl: { type: String, default: '' },
    shopCategory: { type: String, default: '', trim: true },
    shopLandmark: { type: String, default: '', trim: true },
    title: { type: String, required: true, trim: true },
    subtitle: { type: String, default: '', trim: true },
    badgeText: { type: String, required: true, trim: true }, // e.g. "20% OFF"
    startDate: { type: Date, required: true },
    endDate: { type: Date, required: true, index: true },
    isActive: { type: Boolean, default: true, index: true },
    products: { type: [offerProductSchema], default: [] },
    pushSentAt: { type: Date, default: null },
  },
  { timestamps: true }
);

offerSchema.index({ isActive: 1, startDate: 1, endDate: 1, createdAt: -1 });

module.exports = mongoose.model('Offer', offerSchema);
