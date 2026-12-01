const mongoose = require('mongoose');

const storeOrderItemSchema = new mongoose.Schema({
  productId: {
    type: String,
    required: true,
  },
  name: {
    type: String,
    required: true,
  },
  subCategory: {
    type: String,
    default: 'General',
  },
  unitLabel: {
    type: String,
    default: '',
  },
  weightKey: {
    type: String,
    default: 'std', // 'std', '100g', '250g', '500g', '1kg'
  },
  price: {
    type: Number,
    required: true,
  },
  shopPrice: {
    type: Number,
    default: null,
  },
  qty: {
    type: Number,
    required: true,
    min: 1,
  },
  total: {
    type: Number,
    required: true,
  },
  shopTotal: {
    type: Number,
    default: null,
  },
  isHeavy: {
    type: Boolean,
    default: false,
  },
});

const storeOrderSchema = new mongoose.Schema(
  {
    orderNumber: {
      type: String,
      required: true,
      unique: true,
      index: true,
    },
    shopId: {
      type: String,
      required: true,
      index: true,
    },
    shopName: {
      type: String,
      required: true,
    },
    customer: {
      name: {
        type: String,
        required: true,
        trim: true,
      },
      phone: {
        type: String,
        required: true,
        trim: true,
        index: true,
      },
      address: {
        type: String,
        required: true,
        trim: true,
      },
      area: {
        type: String,
        default: 'Melapalayam',
        trim: true,
      },
      doorNo: { type: String, default: '', trim: true },
      street: { type: String, default: '', trim: true },
      subLocality: { type: String, default: '', trim: true },
      locality: { type: String, default: '', trim: true },
      city: { type: String, default: 'Tirunelveli', trim: true },
      state: { type: String, default: 'Tamil Nadu', trim: true },
      pincode: { type: String, default: '', trim: true },
      instructions: { type: String, default: '', trim: true },
      dropCoords: {
        lat: { type: Number, default: null },
        lng: { type: Number, default: null },
      },
    },
    customerFcmToken: {
      type: String,
      default: null,
    },
    items: [storeOrderItemSchema],
    pricing: {
      itemsTotal: {
        type: Number,
        required: true,
      },
      shopItemsTotal: {
        type: Number,
        default: null,
      },
      distanceKm: {
        type: Number,
        default: 1.5,
      },
      baseDeliveryFee: {
        type: Number,
        default: 30, // ₹30 base up to 2km
      },
      distanceFee: {
        type: Number,
        default: 0, // ₹10/km after 2km
      },
      heavyLoadFee: {
        type: Number,
        default: 0, // ₹15 if 25kg rice bag in cart
      },
      rainFee: {
        type: Number,
        default: 0, // ₹15 if Rain Mode is active
      },
      isRainMode: {
        type: Boolean,
        default: false,
      },
      peakFee: {
        type: Number,
        default: 0, // ₹10 if Peak / Traffic Rush Mode is active
      },
      isPeakMode: {
        type: Boolean,
        default: false,
      },
      lateNightFee: {
        type: Number,
        default: 0, // ₹10 after 10:00 PM IST
      },
      isLateNight: {
        type: Boolean,
        default: false,
      },
      totalDeliveryFee: {
        type: Number,
        required: true,
      },
      grandTotal: {
        type: Number,
        required: true,
      },
    },
    paymentMethod: {
      type: String,
      enum: ['Cash on Delivery', 'UPI on Delivery', 'UPI', 'Cash'],
      default: 'Cash on Delivery',
    },
    paymentConfirmedAt: {
      type: Date,
      default: null,
    },
    paymentConfirmedByRiderId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Rider',
      default: null,
    },
    upiDetails: {
      scannerIndex: { type: Number, default: null },
      scannerId: { type: String, default: '' },
      scannerLabel: { type: String, default: '' },
      paymentStatus: { type: String, default: 'PENDING' },
    },
    status: {
      type: String,
      enum: ['PLACED', 'ASSIGNED', 'PICKED_UP', 'DELIVERED', 'CANCELLED'],
      default: 'PLACED',
      index: true,
    },
    shopPickupPin: {
      type: String,
      required: true, // 4-digit PIN verified by shopkeeper
    },
    customerDeliveryPin: {
      type: String,
      required: true, // 4-digit PIN verified by customer/rider on delivery
    },
    rider: {
      riderId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: 'Rider',
      },
      name: {
        type: String,
        default: '',
      },
      phone: {
        type: String,
        default: '',
      },
      assignedAt: {
        type: Date,
      },
    },
    handover: {
      isHandedOver: {
        type: Boolean,
        default: false,
      },
      verifiedPin: {
        type: String,
        default: '',
      },
      handoverTimestamp: {
        type: Date,
      },
    },
    placedAt: {
      type: Date,
      default: Date.now,
    },
    pickedUpAt: {
      type: Date,
    },
    deliveredAt: {
      type: Date,
    },
    cancelledAt: {
      type: Date,
    },
    cancellationReason: {
      type: String,
      default: '',
    },
    timeline: {
      type: [
        {
          event: { type: String, required: true },
          status: { type: String, required: true },
          timestamp: { type: Date, default: Date.now },
          note: { type: String, default: '' },
        },
      ],
      default: [],
    },
  },
  {
    timestamps: true,
    collection: 'store_orders', // Safety isolation: separate collection
  }
);

// Compound indexes for high-speed pool, customer, shop, and rider queries
storeOrderSchema.index({ status: 1, createdAt: -1 });
storeOrderSchema.index({ 'customer.phone': 1, createdAt: -1 });
storeOrderSchema.index({ 'rider.riderId': 1, status: 1, deliveredAt: -1 });
storeOrderSchema.index({ 'rider.phone': 1, status: 1, deliveredAt: -1 });
storeOrderSchema.index({ shopId: 1, status: 1, createdAt: -1 });

module.exports = mongoose.model('StoreOrder', storeOrderSchema);
