// 多线程分段下载器（断点续传）。只依赖 Node 内置模块。
// 用法：node tools/fetch.js <url> <目标文件> [并发数]
// 存在的部分文件会被当作已下载前缀，从末尾继续。
const https = require('https');
const http = require('http');
const fs = require('fs');
const url = require('url');

const [, , target, outPath, concArg] = process.argv;
if (!target || !outPath) {
  console.error('usage: node tools/fetch.js <url> <out> [concurrency=8]');
  process.exit(1);
}
const CONC = Number(concArg || 8);
const CHUNK = 8 * 1024 * 1024;
const u = new URL(target);

function request(opts) {
  return new Promise((resolve, reject) => {
    const mod = u.protocol === 'http:' ? http : https;
    const req = mod.request({ ...opts, rejectUnauthorized: false }, resolve);
    req.on('error', reject);
    req.setTimeout(60000, () => req.destroy(new Error('timeout')));
    req.end();
  });
}

async function head() {
  const res = await request({
    hostname: u.hostname,
    path: u.pathname + u.search,
    method: 'HEAD',
    headers: { 'User-Agent': 'Mozilla/5.0' },
  });
  res.resume();
  return Number(res.headers['content-length']);
}

function downloadRange(start, end) {
  return new Promise(async (resolve, reject) => {
    for (let attempt = 0; attempt < 5; attempt++) {
      try {
        const res = await request({
          hostname: u.hostname,
          path: u.pathname + u.search,
          method: 'GET',
          headers: { 'User-Agent': 'Mozilla/5.0', Range: `bytes=${start}-${end}` },
        });
        if (res.statusCode !== 206 && res.statusCode !== 200) {
          throw new Error('status ' + res.statusCode);
        }
        const fd = fs.openSync(outPath, 'r+');
        let written = start;
        let idx = 0;
        let done = false;
        res.on('data', (buf) => {
          if (done) return;
          if (res.statusCode === 200 && idx < start) {
            // 服务器忽略了 Range，丢弃前缀
            const skip = Math.min(buf.length, start - idx);
            idx += skip;
            if (skip === buf.length) return;
            buf = buf.subarray(skip);
          }
          fs.writeSync(fd, buf, 0, buf.length, written);
          written += buf.length;
          received += buf.length;
        });
        await new Promise((ok, bad) => {
          res.on('end', ok);
          res.on('error', bad);
        });
        fs.closeSync(fd);
        done = true;
        if (written < end) throw new Error(`short read: ${written} < ${end}`);
        return resolve();
      } catch (e) {
        if (attempt === 4) return reject(e);
        await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
      }
    }
  });
}

let received = 0;
let total = 0;
let base = 0;

(async () => {
  total = await head();
  base = fs.existsSync(outPath) ? fs.statSync(outPath).size : 0;
  if (base > 0) {
    const fd = fs.openSync(outPath, 'r+');
    fs.ftruncateSync(fd, base);
    fs.closeSync(fd);
  } else {
    fs.writeFileSync(outPath, '');
    fs.truncateSync(outPath, total);
  }
  console.log(`total=${(total / 1048576).toFixed(0)}MB resume from ${(base / 1048576).toFixed(0)}MB`);

  const jobs = [];
  for (let pos = base; pos < total; pos += CHUNK) {
    jobs.push([pos, Math.min(pos + CHUNK - 1, total - 1)]);
  }
  let cursor = 0;
  const started = Date.now();
  const timer = setInterval(() => {
    const done = base + received;
    const speed = received / 1024 / 1024 / ((Date.now() - started) / 1000);
    process.stdout.write(`\r${(done / 1048576).toFixed(0)}MB / ${(total / 1048576).toFixed(0)}MB  ${speed.toFixed(1)}MB/s   `);
  }, 2000);

  async function worker() {
    while (cursor < jobs.length) {
      const [s, e] = jobs[cursor++];
      await downloadRange(s, e);
    }
  }
  try {
    await Promise.all(Array.from({ length: CONC }, worker));
    clearInterval(timer);
    const size = fs.statSync(outPath).size;
    console.log(`\ndone: ${(size / 1048576).toFixed(0)}MB / ${(total / 1048576).toFixed(0)}MB`);
    process.exit(size === total ? 0 : 2);
  } catch (e) {
    clearInterval(timer);
    console.error('\nfailed: ' + e.message);
    process.exit(3);
  }
})();
