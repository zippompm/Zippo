const crypto = require('crypto');

const getSecret = () =>
  process.env.ADMIN_TOKEN_SECRET ||
  process.env.ADMIN_PASSWORD ||
  'zippo_melapalayam_admin_secret_2026';

const getAdminPassword = () => process.env.ADMIN_PASSWORD || 'mani2006';

/**
 * Generates an HMAC-SHA256 signed token valid for 24 hours.
 */
function signAdminToken(payload = { role: 'SUPER_ADMIN' }) {
  const exp = Date.now() + 24 * 60 * 60 * 1000;
  const data = Buffer.from(JSON.stringify({ ...payload, exp })).toString('base64url');
  const sig = crypto.createHmac('sha256', getSecret()).update(data).digest('base64url');
  return `${data}.${sig}`;
}

/**
 * Verifies an HMAC-SHA256 signed admin token.
 */
function verifyAdminToken(token) {
  if (!token || typeof token !== 'string' || !token.includes('.')) return null;
  const [data, sig] = token.split('.');
  if (!data || !sig) return null;
  const expected = crypto.createHmac('sha256', getSecret()).update(data).digest('base64url');
  const sigBuf = Buffer.from(sig);
  const expBuf = Buffer.from(expected);
  if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
    return null;
  }
  try {
    const parsed = JSON.parse(Buffer.from(data, 'base64url').toString('utf8'));
    if (!parsed.exp || Date.now() > parsed.exp) return null;
    return parsed;
  } catch (_) {
    return null;
  }
}

/**
 * Express middleware protecting Admin write endpoints.
 * Accepts valid Bearer HMAC token or x-admin-password header.
 */
function requireAdminAuth(req, res, next) {
  const authHeader = req.headers.authorization || '';
  if (authHeader.startsWith('Bearer ')) {
    const token = authHeader.slice(7).trim();
    if (verifyAdminToken(token)) {
      return next();
    }
  }
  const pwdHeader = req.headers['x-admin-password'];
  if (pwdHeader && String(pwdHeader).trim() === getAdminPassword()) {
    return next();
  }
  return res.status(401).json({
    success: false,
    message: 'Unauthorized: Valid Admin session token required.',
  });
}

module.exports = {
  getAdminPassword,
  signAdminToken,
  verifyAdminToken,
  requireAdminAuth,
};
