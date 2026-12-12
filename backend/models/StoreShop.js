const mongoose = require('mongoose');

const storeProductSchema = new mongoose.Schema({
  id: {
    type: String,
    required: true,
  },
  name: {
    type: String,
    required: true,
    trim: true,
  },
  subCategory: {
    type: String,
    required: true,
    trim: true,
  },
  desc: {
    type: String,
    default: '',
    trim: true,
  },
  unitLabel: {
    type: String,
    default: 'Standard',
  },
  price: {
    type: Number,
    required: true,
    min: 0,
  },
  userPrice: {
    type: Number,
    min: 0,
    default: null,
  },
  weightSplit: {
    type: Boolean,
    default: false, // If true, enables 100g, 250g, 500g, 1kg auto proportional prices
  },
  variants: {
    type: [
      {
        label: { type: String, required: true, trim: true },
        price: { type: Number, required: true, min: 0 },
        userPrice: { type: Number, min: 0, default: null },
      },
    ],
    default: [],
  },
  isHeavy: {
    type: Boolean,
    default: false, // E.g. 25kg rice bags trigger +₹15 heavy load fee
  },
  inStock: {
    type: Boolean,
    default: true,
  },
  isDisabled: {
    type: Boolean,
    default: false,
  },
  availableAfter: {
    type: String,
    default: '', // Optional 24-hr HH:mm (e.g. '10:30' for Puffs, '14:30' for Rolls)
  },
  fallbackColor: {
    type: String,
    default: '#FC8019',
  },
  imgUrl: {
    type: String,
    default: '',
  },
});

const storeShopSchema = new mongoose.Schema(
  {
    shopId: {
      type: String,
      required: true,
      unique: true,
      index: true,
      trim: true,
    },
    name: {
      type: String,
      required: true,
      trim: true,
    },
    username: {
      type: String,
      required: true,
      unique: true,
      index: true,
      trim: true,
      lowercase: true,
    },
    password: {
      type: String,
      required: true,
    },
    category: {
      type: String,
      required: true,
      enum: ['Rice Shop', 'Bakery', 'Cafe', 'Juice Shop', 'Hotel', 'Grocery', 'Fresh Meat', 'Fast Food', 'Stationery', 'Stationary'],
      index: true,
    },
    badge: {
      type: String,
      default: '',
    },
    area: {
      type: String,
      required: true,
      trim: true,
    },
    landmark: {
      type: String,
      required: true,
      trim: true,
    },
    location: {
      lat: { type: Number, default: 8.7235 },
      lng: { type: Number, default: 77.6910 },
    },
    phone: {
      type: String,
      default: '+91 98421 11200',
    },
    secondaryPhone: {
      type: String,
      default: '',
    },
    openTime: {
      type: String,
      default: '08:00', // 24-hr format HH:mm
    },
    closeTime: {
      type: String,
      default: '22:00', // 24-hr format HH:mm
    },
    hours: {
      type: String,
      default: '08:00 AM – 10:00 PM',
    },
    fridayClosedStart: {
      type: String,
      default: '', // Optional 24-hr HH:mm (e.g. '12:00')
    },
    fridayClosedEnd: {
      type: String,
      default: '', // Optional 24-hr HH:mm (e.g. '14:30')
    },
    sundayHoliday: {
      type: Boolean,
      default: false,
    },
    subCategoryTimings: {
      type: mongoose.Schema.Types.Mixed,
      default: undefined,
    },
    isManuallyClosed: {
      type: Boolean,
      default: false,
    },
    isDisabled: {
      type: Boolean,
      default: false,
      index: true,
    },
    priority: {
      type: Number,
      default: 999,
      index: true,
    },
    subscriptionPlan: {
      type: String,
      enum: ['NONE', 'STANDARD', 'TOP_PRIORITY', 'ANALYTICS', 'VIP'],
      default: 'NONE',
      index: true,
    },
    subscriptionStartDate: {
      type: Date,
      default: null,
    },
    subscriptionExpiresAt: {
      type: Date,
      default: null,
    },
    offerPushQuota: {
      type: Number,
      default: 0,
    },
    offerPushUsed: {
      type: Number,
      default: 0,
    },
    distanceKm: {
      type: Number,
      default: 1.5,
    },
    deliveryTime: {
      type: String,
      default: '15 mins',
    },
    baseFee: {
      type: Number,
      default: 30,
    },
    rating: {
      type: String,
      default: '4.8',
    },
    fallbackColor: {
      type: String,
      default: '#FC8019',
    },
    coverUrl: {
      type: String,
      default: '',
    },
    subCategories: {
      type: [String],
      default: [],
    },
    fcmToken: {
      type: String,
      default: null,
    },
    products: [storeProductSchema],
  },
  {
    timestamps: true,
    collection: 'store_shops', // Safety isolation: separate collection
  }
);

module.exports = mongoose.model('StoreShop', storeShopSchema);
