// 直接向 Apple 的 usbmuxd (127.0.0.1:27015) 查询已连接设备列表。
// 用来判断 AltServer 的 "No Connected Devices" 到底是 USB/信任问题，还是软件问题。
const net = require('net');

const plist = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>MessageType</key><string>ListDevices</string>
  <key>ClientVersionString</key><string>shiori-probe</string>
  <key>ProgName</key><string>shiori</string>
  <key>kLibUSBMuxVersion</key><integer>3</integer>
</dict>
</plist>`;

const body = Buffer.from(plist, 'utf8');
const header = Buffer.alloc(16);
header.writeUInt32LE(16 + body.length, 0); // total length
header.writeUInt32LE(1, 4);                // version
header.writeUInt32LE(8, 8);                // 8 = Plist message
header.writeUInt32LE(1, 12);               // tag

const sock = net.connect(27015, '127.0.0.1');
let buf = Buffer.alloc(0);

sock.on('connect', () => {
  sock.write(Buffer.concat([header, body]));
});

sock.on('data', (d) => {
  buf = Buffer.concat([buf, d]);
  if (buf.length < 16) return;
  const total = buf.readUInt32LE(0);
  if (buf.length < total) return;
  const payload = buf.slice(16, total).toString('utf8');
  console.log('--- usbmuxd 回应 ---');
  console.log(payload);
  const udids = [...payload.matchAll(/<key>UDID<\/key>\s*<string>([^<]+)<\/string>/g)].map(m => m[1]);
  const names = [...payload.matchAll(/<key>DeviceName<\/key>\s*<string>([^<]+)<\/string>/g)].map(m => m[1]);
  console.log('设备数 =', udids.length);
  udids.forEach((u, i) => console.log(`  #${i + 1} ${names[i] || '?'}  ${u}`));
  sock.end();
});

sock.on('error', (e) => {
  console.error('连接 usbmuxd 失败:', e.message);
  process.exit(1);
});

setTimeout(() => {
  console.error('超时：usbmuxd 无响应');
  process.exit(2);
}, 8000);
