// 极简静态服务器：只依赖 Node 内置模块，用来把 Flutter Web 产物端给局域网里的 iPhone / iPad。
// 用法：node tools/serve.js [端口] [目录]
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');

const port = Number(process.argv[2] || 8080);
const root = path.resolve(process.argv[3] || 'build/web');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.map': 'application/json; charset=utf-8',
  '.bin': 'application/octet-stream',
};

if (!fs.existsSync(root)) {
  console.error(`目录不存在：${root}\n先执行 flutter build web --release`);
  process.exit(1);
}

http
  .createServer((req, res) => {
    let urlPath = decodeURIComponent(req.url.split('?')[0]);
    if (urlPath === '/') urlPath = '/index.html';
    let file = path.join(root, urlPath);

    // 防目录穿越
    if (!path.resolve(file).startsWith(root)) {
      res.writeHead(403).end('forbidden');
      return;
    }

    // SPA 回退：找不到且无扩展名时给 index.html
    if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      if (path.extname(urlPath) === '') {
        file = path.join(root, 'index.html');
      } else {
        res.writeHead(404).end('not found');
        return;
      }
    }

    const headers = {
      'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
      'Cache-Control': 'no-cache',
    };
    // Flutter Web 需要这几个头才能启用跨源隔离特性
    headers['Cross-Origin-Opener-Policy'] = 'same-origin';
    headers['Cross-Origin-Embedder-Policy'] = 'credentialless';

    res.writeHead(200, headers);
    fs.createReadStream(file).pipe(res);
  })
  .listen(port, '0.0.0.0', () => {
    const nets = os.networkInterfaces();
    console.log(`\n  栞 · Web 预览已启动\n`);
    console.log(`  本机:      http://localhost:${port}`);
    for (const [name, addrs] of Object.entries(nets)) {
      for (const a of addrs || []) {
        if (a.family === 'IPv4' && !a.internal) {
          console.log(`  局域网(${name}): http://${a.address}:${port}`);
        }
      }
    }
    console.log(`\n  iPhone/iPad 用 Safari 打开上面那个局域网地址，`);
    console.log(`  分享 → 添加到主屏幕，即可当成 App 图标使用。\n  Ctrl+C 停止。\n`);
  });
