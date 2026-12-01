const mongoose = require('mongoose');

const counterSchema = new mongoose.Schema(
  {
    _id: {
      type: String,
      required: true,
    },
    seq: {
      type: Number,
      default: 0,
    },
  },
  {
    timestamps: false,
    collection: 'counters',
  }
);

/**
 * Atomically increments and returns the next sequential order number:
 * ORD-0001, ORD-0002, ORD-0003, ...
 * Concurrency-safe across simultaneous requests via MongoDB $inc.
 */
counterSchema.statics.getNextOrderNumber = async function () {
  const doc = await this.findOneAndUpdate(
    { _id: 'order_number_seq' },
    { $inc: { seq: 1 } },
    { upsert: true, new: true, setDefaultsOnInsert: true }
  );
  const seqNum = Math.max(1, Number(doc.seq) || 1);
  return `ORD-${String(seqNum).padStart(4, '0')}`;
};

module.exports = mongoose.model('Counter', counterSchema);
