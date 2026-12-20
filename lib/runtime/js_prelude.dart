/// Venera 源运行时的 JS 前置代码。
///
/// 这些源文件只声明一个 `class X extends ComicSource`，不自己实例化；
/// 装载时我们把它包进 IIFE 并 `new` 出来（与 Venera 自己的做法一致）。
///
/// 所有能力最终都落到同一个同步入口 `__native(payload)`：
/// 简单取值（DOM、cookie）同步返回，网络请求返回 Promise。
const String kJsPrelude = r'''
globalThis.__native = null;

class Comic {
  constructor(o) { Object.assign(this, o || {}); }
}

// 源脚本会直接 new 这三个类（Venera 的 js_api 里是全局构造器）。
// 之前缺了它们，凡是走详情/评论路径的源都会 ReferenceError。
class ComicDetails {
  constructor(o) { Object.assign(this, o || {}); }
}

class Comment {
  constructor(o) { Object.assign(this, o || {}); }
}

class ImageLoadingConfig {
  constructor(o) { Object.assign(this, o || {}); }
}

class Cookie {
  constructor(o) {
    o = o || {};
    this.name = o.name;
    this.value = o.value;
    this.domain = o.domain;
    this.path = o.path || "/";
  }
}

class ComicSource {
  constructor() {
    this.name = "";
    this.key = "";
    this.version = "1.0.0";
    this.minAppVersion = "1.0.0";
    this.url = "";
  }
  loadData(k) { return __native({ op: "data.get", key: k }); }
  saveData(k, v) { __native({ op: "data.set", key: k, value: v }); }
  deleteData(k) { __native({ op: "data.del", key: k }); }
  loadSetting(k) { return __native({ op: "setting.get", key: k }); }
}

function __el(h) { return (h === null || h === undefined || h < 0) ? null : new HtmlElement(h); }

class HtmlElement {
  constructor(h) { this._h = h; }
  querySelector(s) { return __el(__native({ op: "qs", h: this._h, sel: s })); }
  querySelectorAll(s) { return ((__native({ op: "qsa", h: this._h, sel: s })) || []).map(__el); }
  getElementById(id) { return __el(__native({ op: "byid", h: this._h, id: id })); }
  get text() { return __native({ op: "text", h: this._h }); }
  get attributes() { return __native({ op: "attrs", h: this._h }) || {}; }
  get innerHtml() { return __native({ op: "html", h: this._h }); }
  get outerHtml() { return __native({ op: "outer", h: this._h }); }
  get children() { return ((__native({ op: "children", h: this._h })) || []).map(__el); }
  get nodes() { return ((__native({ op: "children", h: this._h })) || []).map(__el); }
  get classNames() { return __native({ op: "class", h: this._h }) || []; }
  get id() { return __native({ op: "id", h: this._h }); }
  get localName() { return __native({ op: "name", h: this._h }); }
  get parent() { return __el(__native({ op: "parent", h: this._h })); }
  get previousSibling() { return __el(__native({ op: "prev", h: this._h })); }
  get nextSibling() { return __el(__native({ op: "next", h: this._h })); }
}

class HtmlDocument extends HtmlElement {
  constructor(html) { super(__native({ op: "doc", html: html })); }
  dispose() { __native({ op: "dispose", h: this._h }); }
}

const Network = {
  get: (url, headers) => __native({ op: "http", method: "GET", url: url, headers: headers }),
  post: (url, headers, data) => __native({ op: "http", method: "POST", url: url, headers: headers, data: data }),
  put: (url, headers, data) => __native({ op: "http", method: "PUT", url: url, headers: headers, data: data }),
  delete: (url, headers) => __native({ op: "http", method: "DELETE", url: url, headers: headers }),
  patch: (url, headers, data) => __native({ op: "http", method: "PATCH", url: url, headers: headers, data: data }),
  sendRequest: (method, url, headers, data) =>
    __native({ op: "http", method: method, url: url, headers: headers, data: data }),
  fetchBytes: (method, url, headers, data) =>
    __native({ op: "httpBytes", method: method, url: url, headers: headers, data: data }),
  setCookies: (url, cookies) => __native({ op: "cookie.set", url: url, cookies: cookies }),
  getCookies: (url) => __native({ op: "cookie.get", url: url }) || [],
  deleteCookies: (url) => __native({ op: "cookie.clear", url: url }),
};

const Convert = {
  encodeUtf8: (s) => __native({ op: "utf8.encode", s: s }),
  decodeUtf8: (b) => __native({ op: "utf8.decode", s: b }),
  encodeBase64: (s) => __native({ op: "b64.encode", s: s }),
  decodeBase64: (s) => __native({ op: "b64.decode", s: s }),
  // 旧命名，兼容早期源
  base64Encode: (s) => __native({ op: "b64.encode", s: s }),
  base64Decode: (s) => __native({ op: "b64.decode", s: s }),
  hexEncode: (s) => __native({ op: "hex.encode", s: s }),
  // 返回的是原始字节（ArrayBuffer），不是十六进制字符串
  md5: (s) => __native({ op: "hash", alg: "md5", s: s }),
  sha1: (s) => __native({ op: "hash", alg: "sha1", s: s }),
  sha256: (s) => __native({ op: "hash", alg: "sha256", s: s }),
  sha512: (s) => __native({ op: "hash", alg: "sha512", s: s }),
  decryptAesEcb: (value, key) => __native({ op: "aes.decrypt", mode: "ecb", value: value, key: key }),
  decryptAesCbc: (value, key, iv) => __native({ op: "aes.decrypt", mode: "cbc", value: value, key: key, iv: iv }),
  decryptAesCfb: (value, key, iv) => __native({ op: "aes.decrypt", mode: "cfb", value: value, key: key, iv: iv }),
  decryptAesOfb: (value, key, iv) => __native({ op: "aes.decrypt", mode: "ofb", value: value, key: key, iv: iv }),
};

const UI = {
  showMessage: (m) => __native({ op: "ui.msg", msg: "" + m }),
  launchUrl: (u) => __native({ op: "ui.url", url: "" + u }),
  showLoading: () => 0,
  cancelLoading: () => {},
  showDialog: (t, c) => __native({ op: "ui.msg", msg: t + ": " + c }),
  showInputDialog: () => null,
  showSelectDialog: () => null,
};

const console = {
  log: (...a) => __native({ op: "log", msg: a.map(String).join(" ") }),
  info: (...a) => __native({ op: "log", msg: a.map(String).join(" ") }),
  warn: (...a) => __native({ op: "log", msg: a.map(String).join(" ") }),
  error: (...a) => __native({ op: "log", msg: a.map(String).join(" ") }),
};

// 不少源直接用浏览器的 fetch（例如禁漫天堂在 init 里拉域名列表），
// 这里按标准的 Response 形状包一层。
globalThis.fetch = async (url, opts) => {
  opts = opts || {};
  const r = await __native({
    op: "http",
    method: (opts.method || "GET").toUpperCase(),
    url: url,
    headers: opts.headers,
    data: opts.body,
  });
  const text = r.body == null ? "" : r.body;
  return {
    status: r.status,
    ok: r.status >= 200 && r.status < 300,
    headers: r.headers || {},
    url: url,
    body: text,
    text: async () => text,
    json: async () => JSON.parse(text),
  };
};

function createUuid() { return __native({ op: "uuid" }); }
function randomInt(a, b) { return Math.floor(Math.random() * (b - a + 1)) + a; }
function randomDouble(a, b) { return Math.random() * (b - a) + a; }
''';
