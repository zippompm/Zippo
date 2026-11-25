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
    standardDeliveryFee: {
      type: Number,
      default: 24,
    },
    below100DeliveryFee: {
      type: Number,
      default: 34,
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
    standardDeliveryFee: doc.standardDeliveryFee ?? 24,
    below100DeliveryFee: doc.below100DeliveryFee ?? 34,
  };
};

module.exports = mongoose.model('AppSettings', appSettingsSchema);
