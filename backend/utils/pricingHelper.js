/**
 * Calculates the User Display Price from a Shop Price using ZIPPO tier rules:
 *  - Rs. 0 to 50   -> + Rs. 5
 *  - Rs. 51 to 100 -> + Rs. 10
 *  - Above Rs. 100 -> + Rs. 20
 */
function calculateUserPrice(shopPrice) {
  const p = Number(shopPrice) || 0;
  if (p <= 50) return p + 5;
  if (p <= 100) return p + 10;
  return p + 20;
}

/**
 * Resolves the effective User Display Price for a product,
 * falling back to the tier markup rule if userPrice is not explicitly set.
 */
function resolveUserPrice(product) {
  if (!product) return 0;
  if (product.userPrice !== undefined && product.userPrice !== null && !isNaN(product.userPrice)) {
    return Number(product.userPrice);
  }
  return calculateUserPrice(product.price);
}

module.exports = {
  calculateUserPrice,
  resolveUserPrice,
};
