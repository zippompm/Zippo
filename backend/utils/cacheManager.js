/**
 * In-Memory High-Concurrency Cache Manager for ZIPPO Melapalayam
 * 
 * Prevents database thrashing on Render & MongoDB Atlas Free Tier.
 * Allows 1,000+ simultaneous users to read shop catalogs from RAM in ~1-2ms.
 */

class CacheManager {
  constructor() {
    this.cache = new Map();
  }

  /**
   * Get cached item if it exists and hasn't expired
   * @param {string} key 
   * @returns {any|null}
   */
  get(key) {
    const item = this.cache.get(key);
    if (!item) return null;

    if (Date.now() > item.expiresAt) {
      this.cache.delete(key);
      return null;
    }

    return item.data;
  }

  /**
   * Set cache item with Time-To-Live in seconds
   * @param {string} key 
   * @param {any} data 
   * @param {number} ttlSeconds (default 60 seconds)
   */
  set(key, data, ttlSeconds = 60) {
    this.cache.set(key, {
      data,
      expiresAt: Date.now() + ttlSeconds * 1000,
    });
  }

  /**
   * Delete a specific cache key
   * @param {string} key 
   */
  del(key) {
    this.cache.delete(key);
  }

  /**
   * Invalidate all keys matching a prefix (e.g. 'store_shops')
   * @param {string} prefix 
   */
  delPrefix(prefix) {
    for (const key of this.cache.keys()) {
      if (key.startsWith(prefix)) {
        this.cache.delete(key);
      }
    }
  }

  /**
   * Flush entire cache
   */
  flush() {
    this.cache.clear();
  }
}

module.exports = new CacheManager();
