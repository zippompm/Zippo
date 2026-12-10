const mongoose = require('mongoose');

const appSettingsSchema = new mongoose.Schema(
  {
    key: {
      type: String,
      default: 'global',
      unique: true,
    },
    rainMode: {
      type: Boolean,
      default: false,
    },
    rainExtraFee: {
      type: Number,
      default: 15,
    },
    peakMode: {
      type: Boolean,
      default: false,
    },
    peakExtraFee: {
      type: Number,
      default: 10,
    },
    lateNightExtraFee: {
      type: Number,
      default: 10,
    },
    standardDeliveryFee: {
      type: Number,
      default: 24,
    },
    below100DeliveryFee: {
      type: Number,
      default: 34,
    },
    maxActiveOrdersPerRider: {
      type: Number,
      default: 3,
      min: 1,
      max: 20,
    },
    delayThresholds: {
      waitingMinutes: { type: Number, default: 10, min: 1 },
      pickupMinutes: { type: Number, default: 25, min: 1 },
      deliveryMinutes: { type: Number, default: 30, min: 1 },
      totalMinutes: { type: Number, default: 60, min: 1 },
    },
    maxServiceRadiusKm: {
      type: Number,
      default: 10,
      min: 1,
    },
    disabledCategories: {
      type: [String],
      default: ['Grocery'],
    },
    distanceSlabs: {
      type: [
        {
          maxKm: { type: Number, required: true },
          fee: { type: Number, required: true },
        },
      ],
      default: [
        { maxKm: 3, fee: 24 },
        { maxKm: 6, fee: 34 },
        { maxKm: 10, fee: 44 },
      ],
    },
  },
  { timestamps: true }
);

appSettingsSchema.statics.getGlobal = async function () {
  let doc = await this.findOne({ key: 'global' }).lean();
  if (!doc) {
    const created = await this.create({ key: 'global' });
    doc = created.toObject();
  }
  return {
    rainMode: !!doc.rainMode,
    rainExtraFee: doc.rainExtraFee ?? 15,
    peakMode: !!doc.peakMode,
    peakExtraFee: doc.peakExtraFee ?? 10,
    lateNightExtraFee: doc.lateNightExtraFee ?? 10,
    standardDeliveryFee: doc.standardDeliveryFee ?? 24,
    below100DeliveryFee: doc.below100DeliveryFee ?? 34,
    maxActiveOrdersPerRider: doc.maxActiveOrdersPerRider ?? 3,
    delayThresholds: {
      waitingMinutes: doc.delayThresholds?.waitingMinutes ?? 10,
      pickupMinutes: doc.delayThresholds?.pickupMinutes ?? 25,
      deliveryMinutes: doc.delayThresholds?.deliveryMinutes ?? 30,
      totalMinutes: doc.delayThresholds?.totalMinutes ?? 60,
    },
    maxServiceRadiusKm: doc.maxServiceRadiusKm ?? 10,
    disabledCategories: Array.isArray(doc.disabledCategories) ? doc.disabledCategories : ['Grocery'],
    distanceSlabs:
      Array.isArray(doc.distanceSlabs) && doc.distanceSlabs.length > 0
        ? doc.distanceSlabs
        : [
            { maxKm: 3, fee: 24 },
            { maxKm: 5, fee: 34 },
            { maxKm: 7, fee: 44 },
            { maxKm: 10, fee: 55 },
          ],
  };
};

module.exports = mongoose.model('AppSettings', appSettingsSchema);
