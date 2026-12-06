// 通过 usbmux 直接连到设备的 lockdownd(62078)，发一次 QueryType。
// 未配对时，这个请求会强制 iPhone 弹出「要信任此电脑吗」。
const net = require('net');

const DEVICE_ID = Number(process.argv[2] || 2);
const LOCKDOWN_PORT = 62078;

function plist(dict) {
  const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
  const body = Object.entries(dict)
    .map(([k, v]) => `<key>${k}</key><string>${esc(v)}</string>`)
    .join('');
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>${body}</dict></plist>`;
}

function frame(type, tag, payload) {
  const h = Buffer.alloc(16);
  const p = Buffer.isBuffer(payload) ? payload : Buffer.from(payload, 'utf8');
  h.writeUInt32LE(16 + p.length, 0);
  h.writeUInt32LE(1, 4);
  h.writeUInt32LE(type, 8);
  h.writeUInt32LE(tag, 12);
  return Buffer.concat([h, p]);
}

const sock = net.connect(27015, '127.0.0.1');
let stage = 'mux-connect';
let buf = Buffer.alloc(0);
const tag = 3;

sock.on('connect', () => {
  // type 2 = Connect, payload 里带 DeviceID 和 Port(网络字节序)
  const payload = Buffer.alloc(6);
  payload.writeUInt16LE(DEVICE_ID, 0);
  payload.writeUInt16BE(LOCKDOWN_PORT, 2);
  payload.writeUInt16LE(0, 4);
  sock.write(frame(2, tag, payload));
});

sock.on('data', (d) => {
  buf = Buffer.concat([buf, d]);

  if (stage === 'mux-connect') {
    if (buf.length < 16) return;
    const len = buf.readUInt32LE(0);
    if (buf.length < len) return;
    const res = buf.readUInt32LE(8);
    buf = buf.slice(len);
    if (res === 3) {
      console.log('✗ usbmux 拒绝连接：设备可能未解锁或未信任');
      process.exit(1);
    }
    console.log('✓ 已通过 usbmux 连上 lockdownd，发送 QueryType…');
    stage = 'lockdown';
    const req = Buffer.from(plist({ Label: 'shiori-probe', Request: 'QueryType' }), 'utf8');
    const head = Buffer.alloc(4);
    head.writeUInt32BE(req.length, 0);
    sock.write(Buffer.concat([head, req]));
    return;
  }

  // lockdown: 4 字节大端长度 + plist
  if (buf.length < 4) return;
  const len = buf.readUInt32BE(0);
  if (buf.length < 4 + len) return;
  const text = buf.slice(4, 4 + len).toString('utf8');
  console.log('--- lockdownd 回应 ---');
  console.log(text.trim());
  if (/PairingDialogResponsePending|InvalidHostID|PasswordProtected|PairingProhibited/i.test(text)) {
    console.log('\n>>> 设备未完成信任。手机屏幕现在应该弹出「要信任此电脑吗」，请点信任。');
  } else if (/Type/.test(text)) {
    console.log('\n>>> 设备已配对，lockdownd 正常响应。');
  }
  sock.end();
  setTimeout(() => process.exit(0), 200);
});

sock.on('error', (e) => {
  console.error('socket 错误:', e.message);
  process.exit(1);
});

setTimeout(() => {
  console.error('超时');
  process.exit(2);
}, 10000);
