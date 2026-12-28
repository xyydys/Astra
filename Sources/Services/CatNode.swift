import Foundation
import NodeMobile

/// 内置的 Node.js（nodejs-mobile）：运行猫影视的插件包（index.js）。
/// 插件包会在本机开一个 HTTP 服务（/config、/spider/<站点>/…），App 通过它搜索、取详情和播放地址。
/// Node 一个进程只能启动一次，插件包更新时用启动脚本的控制接口重新加载
final class CatNode: @unchecked Sendable {
    static let shared = CatNode()

    /// 插件包的服务端口（被占用时插件包会自己往后找）和启动脚本的控制端口
    static let catPort = 50_988
    static let controlPort = 50_987

    private let lock = NSLock()
    private var started = false
    private var exitCode: Int32?

    var isStarted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    /// Node 退出了（插件包出了无法恢复的错）：要重启 App 才能再启动
    var hasExited: Bool {
        lock.lock()
        defer { lock.unlock() }
        return exitCode != nil
    }

    func start(boot: URL, dataDir: URL, packageDir: URL) {
        lock.lock()
        guard !started else {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()
        // --security-revert：插件里有的站点要用 RSA PKCS1 v1.5 解密（Node 18.20 起默认禁止）
        let args = [
            "node", "--security-revert=CVE-2023-46809",
            boot.path, dataDir.path, packageDir.path, String(Self.catPort), String(Self.controlPort),
        ]
        let thread = Thread { [weak self] in
            let code = Self.run(args)
            guard let self else { return }
            self.lock.lock()
            self.exitCode = code
            self.lock.unlock()
        }
        thread.name = "astra.node"
        thread.stackSize = 4 << 20
        thread.start()
    }

    /// nodejs-mobile 要求参数放在一块连续内存里（libuv 会就地改写 argv），这块内存一直不释放
    private static func run(_ args: [String]) -> Int32 {
        let total = args.reduce(0) { $0 + $1.utf8.count + 1 }
        let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: total)
        let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: args.count + 1)
        var offset = 0
        for (index, arg) in args.enumerated() {
            let bytes = Array(arg.utf8CString)
            for (position, byte) in bytes.enumerated() { buffer[offset + position] = byte }
            argv[index] = buffer + offset
            offset += bytes.count
        }
        argv[args.count] = nil
        return node_start(Int32(args.count), argv)
    }

    // MARK: 启动脚本

    /// 加载插件包、开控制接口（/status、/logs、/reload），把插件包的日志收集起来
    static let bootScript = #"""
    'use strict';
    const path = require('path');
    const fs = require('fs');
    const http = require('http');
    const [, , dataDir, packagePath, catPort, controlPort] = process.argv;
    fs.mkdirSync(dataDir, { recursive: true });
    // require 用的是真实路径（iOS 上 /var 是 /private/var 的链接），按目录判断时要一致
    const packageDir = fs.realpathSync(packagePath);
    process.chdir(dataDir);
    process.env.NODE_PATH = dataDir;
    process.env.CATVOD_DISABLE_AUTOSTART = '1';
    process.env.HOST = '127.0.0.1';
    process.env.PORT = catPort;
    process.env.NODE_ENV = 'production';

    const logs = [];
    let port = 0;
    let state = 'idle';
    let lastError = '';
    let cat = null;

    // 一行说清楚的错误：SyntaxError 的 stack 开头是「文件:行号」和出错的那行源码（压缩过的包一行有几万字符），
    // 真正的错误信息在后面，所以单独拼出来
    function brief(error) {
      if (!error || !error.stack) return text(error);
      const message = String(error.message || '').split('\n')[0];
      const where = /([^\/\s(]+\.js:\d+)/.exec(message ? String(error.stack).split(message).join(' ') : String(error.stack));
      const line = (error.name || 'Error') + ': ' + (message.length > 300 ? message.slice(0, 300) + '…' : message);
      return where ? line + '（' + where[1] + '）' : line;
    }
    function text(value) {
      if (typeof value === 'string') return value;
      if (value && value.stack) {
        const lines = String(value.stack).split('\n').map((line) => (line.length > 200 ? line.slice(0, 200) + '…' : line));
        return [brief(value), ...lines].join('\n');
      }
      try { return JSON.stringify(value); } catch (e) { return String(value); }
    }
    function note(level, args) {
      const line = '[' + level + '] ' + args.map(text).join(' ');
      const match = /listening on http:\/\/127\.0\.0\.1:(\d+)/.exec(line);
      if (match) port = Number(match[1]);
      logs.push(line.length > 800 ? line.slice(0, 800) + '…' : line);
      if (logs.length > 400) logs.splice(0, logs.length - 400);
    }
    for (const level of ['log', 'info', 'warn', 'error', 'debug']) {
      const original = (console[level] || console.log).bind(console);
      console[level] = (...args) => { note(level, args); original(...args); };
    }
    process.on('uncaughtException', (error) => note('fatal', [error]));
    process.on('unhandledRejection', (error) => note('fatal', [error]));

    // 内置的 Node 编译时没带 ICU，正则里的 \p{P}（标点）、\p{S}（符号）会让整个插件包报语法错误：
    // 加载时换成等价的字符范围（十六进制码点，Unicode 15.0），不改磁盘上的文件，行号也不变
    const unicodeRanges = {
      P: `
        21-23 25-2a 2c-2f 3a-3b 3f-40 5b-5d 5f 7b 7d a1 a7 ab b6-b7 bb bf 37e 387 55a-55f 589-58a 5be 5c0 5c3 5c6
        5f3-5f4 609-60a 60c-60d 61b 61d-61f 66a-66d 6d4 700-70d 7f7-7f9 830-83e 85e 964-965 970 9fd a76 af0 c77 c84
        df4 e4f e5a-e5b f04-f12 f14 f3a-f3d f85 fd0-fd4 fd9-fda 104a-104f 10fb 1360-1368 1400 166e 169b-169c 16eb-16ed
        1735-1736 17d4-17d6 17d8-17da 1800-180a 1944-1945 1a1e-1a1f 1aa0-1aa6 1aa8-1aad 1b5a-1b60 1b7d-1b7e 1bfc-1bff
        1c3b-1c3f 1c7e-1c7f 1cc0-1cc7 1cd3 2010-2027 2030-2043 2045-2051 2053-205e 207d-207e 208d-208e 2308-230b 2329-232a
        2768-2775 27c5-27c6 27e6-27ef 2983-2998 29d8-29db 29fc-29fd 2cf9-2cfc 2cfe-2cff 2d70 2e00-2e2e 2e30-2e4f 2e52-2e5d
        3001-3003 3008-3011 3014-301f 3030 303d 30a0 30fb a4fe-a4ff a60d-a60f a673 a67e a6f2-a6f7 a874-a877 a8ce-a8cf
        a8f8-a8fa a8fc a92e-a92f a95f a9c1-a9cd a9de-a9df aa5c-aa5f aade-aadf aaf0-aaf1 abeb fd3e-fd3f fe10-fe19 fe30-fe52
        fe54-fe61 fe63 fe68 fe6a-fe6b ff01-ff03 ff05-ff0a ff0c-ff0f ff1a-ff1b ff1f-ff20 ff3b-ff3d ff3f ff5b ff5d ff5f-ff65
        10100-10102 1039f 103d0 1056f 10857 1091f 1093f 10a50-10a58 10a7f 10af0-10af6 10b39-10b3f 10b99-10b9c 10ead
        10f55-10f59 10f86-10f89 11047-1104d 110bb-110bc 110be-110c1 11140-11143 11174-11175 111c5-111c8 111cd 111db
        111dd-111df 11238-1123d 112a9 1144b-1144f 1145a-1145b 1145d 114c6 115c1-115d7 11641-11643 11660-1166c 116b9
        1173c-1173e 1183b 11944-11946 119e2 11a3f-11a46 11a9a-11a9c 11a9e-11aa2 11b00-11b09 11c41-11c45 11c70-11c71
        11ef7-11ef8 11f43-11f4f 11fff 12470-12474 12ff1-12ff2 16a6e-16a6f 16af5 16b37-16b3b 16b44 16e97-16e9a 16fe2
        1bc9f 1da87-1da8b 1e95e-1e95f`,
      S: `
        24 2b 3c-3e 5e 60 7c 7e a2-a6 a8-a9 ac ae-b1 b4 b8 d7 f7 2c2-2c5 2d2-2df 2e5-2eb 2ed 2ef-2ff 375 384-385 3f6
        482 58d-58f 606-608 60b 60e-60f 6de 6e9 6fd-6fe 7f6 7fe-7ff 888 9f2-9f3 9fa-9fb af1 b70 bf3-bfa c7f d4f d79
        e3f f01-f03 f13 f15-f17 f1a-f1f f34 f36 f38 fbe-fc5 fc7-fcc fce-fcf fd5-fd8 109e-109f 1390-1399 166d 17db
        1940 19de-19ff 1b61-1b6a 1b74-1b7c 1fbd 1fbf-1fc1 1fcd-1fcf 1fdd-1fdf 1fed-1fef 1ffd-1ffe 2044 2052 207a-207c
        208a-208c 20a0-20c0 2100-2101 2103-2106 2108-2109 2114 2116-2118 211e-2123 2125 2127 2129 212e 213a-213b 2140-2144
        214a-214d 214f 218a-218b 2190-2307 230c-2328 232b-2426 2440-244a 249c-24e9 2500-2767 2794-27c4 27c7-27e5 27f0-2982
        2999-29d7 29dc-29fb 29fe-2b73 2b76-2b95 2b97-2bff 2ce5-2cea 2e50-2e51 2e80-2e99 2e9b-2ef3 2f00-2fd5 2ff0-2fff
        3004 3012-3013 3020 3036-3037 303e-303f 309b-309c 3190-3191 3196-319f 31c0-31e3 31ef 3200-321e 322a-3247 3250
        3260-327f 328a-32b0 32c0-33ff 4dc0-4dff a490-a4c6 a700-a716 a720-a721 a789-a78a a828-a82b a836-a839 aa77-aa79
        ab5b ab6a-ab6b fb29 fbb2-fbc2 fd40-fd4f fdcf fdfc-fdff fe62 fe64-fe66 fe69 ff04 ff0b ff1c-ff1e ff3e ff40 ff5c
        ff5e ffe0-ffe6 ffe8-ffee fffc-fffd 10137-1013f 10179-10189 1018c-1018e 10190-1019c 101a0 101d0-101fc 10877-10878
        10ac8 1173f 11fd5-11ff1 16b3c-16b3f 16b45 1bc9c 1cf50-1cfc3 1d000-1d0f5 1d100-1d126 1d129-1d164 1d16a-1d16c
        1d183-1d184 1d18c-1d1a9 1d1ae-1d1ea 1d200-1d241 1d245 1d300-1d356 1d6c1 1d6db 1d6fb 1d715 1d735 1d74f 1d76f
        1d789 1d7a9 1d7c3 1d800-1d9ff 1da37-1da3a 1da6d-1da74 1da76-1da83 1da85-1da86 1e14f 1e2ff 1ecac 1ecb0 1ed2e
        1eef0-1eef1 1f000-1f02b 1f030-1f093 1f0a0-1f0ae 1f0b1-1f0bf 1f0c1-1f0cf 1f0d1-1f0f5 1f10d-1f1ad 1f1e6-1f202
        1f210-1f23b 1f240-1f248 1f250-1f251 1f260-1f265 1f300-1f6d7 1f6dc-1f6ec 1f6f0-1f6fc 1f700-1f776 1f77b-1f7d9
        1f7e0-1f7eb 1f7f0 1f800-1f80b 1f810-1f847 1f850-1f859 1f860-1f887 1f890-1f8ad 1f8b0-1f8b1 1f900-1fa53 1fa60-1fa6d
        1fa70-1fa7c 1fa80-1fa88 1fa90-1fabd 1fabf-1fac5 1face-1fadb 1fae0-1fae8 1faf0-1faf8 1fb00-1fb92 1fb94-1fbca`,
    };
    for (const key of Object.keys(unicodeRanges)) {
      unicodeRanges[key] = unicodeRanges[key].trim().split(/\s+/)
        .map((range) => range.split('-').map((code) => '\\u{' + code + '}').join('-')).join('');
    }
    // 这个位置是不是在正则的 [...] 里面
    function inCharacterClass(source, index) {
      for (let i = index - 1; i >= 0 && source[i] !== '\n'; i--) {
        const c = source[i];
        if (c !== '[' && c !== ']' && c !== '/') continue;
        let slashes = 0;
        while (source[i - 1 - slashes] === '\\') slashes++;
        if (slashes % 2 === 0) return c === '[';
      }
      return false;
    }
    function patchSource(source) {
      // 字符串里的 "\\p{P}"（前面多一个反斜杠）不动
      return source.replace(/(?<!\\)((?:\\\\)*)\\p\{([PS])\}/g, (all, prefix, name, index) => {
        const ranges = unicodeRanges[name];
        return prefix + (inCharacterClass(source, index) ? ranges : '[' + ranges + ']');
      });
    }
    const loadScript = require.extensions['.js'];
    require.extensions['.js'] = (module, filename) => {
      if (!filename.startsWith(packageDir)) return loadScript(module, filename);
      module._compile(patchSource(fs.readFileSync(filename, 'utf8').replace(/^\uFEFF/, '')), filename);
    };

    async function load() {
      state = 'loading';
      lastError = '';
      try {
        if (cat && typeof cat.stop === 'function') {
          try { await cat.stop(); } catch (error) { note('warn', ['stop', error]); }
        }
        for (const key of Object.keys(require.cache)) {
          if (key.startsWith(packageDir)) delete require.cache[key];
        }
        const entry = path.join(packageDir, 'index.js');
        if (!fs.existsSync(entry)) { state = 'empty'; return; }
        let config;
        const configFile = path.join(packageDir, 'index.config.js');
        if (fs.existsSync(configFile)) {
          try {
            const loaded = require(configFile);
            config = loaded && (loaded.default || loaded);
          } catch (error) { note('warn', ['index.config.js', error]); }
        }
        port = 0;
        cat = require(entry);
        if (config && typeof config === 'object' && Object.keys(config).length > 0) {
          await cat.start(config);
        } else {
          await cat.start();
        }
        if (!port) port = Number(catPort);
        state = 'running';
      } catch (error) {
        state = 'failed';
        lastError = brief(error);
        note('error', ['load', error]);
      }
    }

    http.createServer((req, res) => {
      const send = (body) => {
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify(body));
      };
      const url = req.url || '';
      if (url.startsWith('/status')) return send({ state, port, error: lastError, node: process.version });
      if (url.startsWith('/logs')) return send({ logs });
      if (url.startsWith('/reload')) { load().then(() => send({ state, port, error: lastError })); return; }
      res.writeHead(404);
      res.end();
    }).listen(Number(controlPort), '127.0.0.1');

    load();
    """#
}

// MARK: - 本机请求

enum CatHTTP {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        config.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: config)
    }()

    static func get(_ url: String, timeout: TimeInterval = 10) async throws -> [String: Any] {
        guard let target = URL(string: url) else { throw UZError.message("地址无效") }
        let (data, _) = try await session.data(for: URLRequest(url: target, timeoutInterval: timeout))
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func post(_ url: String, body: [String: Any], timeout: TimeInterval = 40) async throws -> [String: Any] {
        guard let target = URL(string: url) else { throw UZError.message("地址无效") }
        var request = URLRequest(url: target, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if status >= 400 {
            let message = RuleValue.string(object["message"]).isEmpty ? RuleValue.string(object["error"]) : RuleValue.string(object["message"])
            throw UZError.message(message.isEmpty ? "插件返回 \(status)" : message)
        }
        return object
    }
}
