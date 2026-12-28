import Foundation

/// 轻量配置的范围：只有自己添加的资源（片源、采集站、网盘扩展、猫影视插件包、书源、洛雪音源）和它们的订阅地址。
/// 用白名单而不是黑名单：以后新加的数据文件默认不会进轻量配置，免得把登录信息带出去。
/// 只依赖 Foundation，规则都是纯函数
enum LightBackup {
    static let kind = "light"

    static let ruleList = "rules.json"
    static let uzList = "uz/extensions.json"
    static let catState = "Cat/state.json"
    static let catScript = "Cat/package/index.js"
    static let catConfig = "Cat/package/index.config.js"
    static let bookSourceList = "Novel/book-sources.json"
    static let musicSourceList = "Music/lx-sources.json"

    private static let files: Set<String> = [
        ruleList, uzList, catState, catScript, catConfig, bookSourceList, musicSourceList,
    ]
    /// 扩展和音源的脚本：只取目录下的 .js
    private static let scriptFolders = ["uz/scripts/", "Music/sources/"]

    /// 书源订阅地址、书源来自哪个订阅、正在用的音源
    static let defaultsKeys: Set<String> = ["bookSourceSubscriptions", "bookSourceOrigins", "lxActiveSource"]

    static func includes(_ relative: String) -> Bool {
        if files.contains(relative) { return true }
        return scriptFolders.contains { folder in
            guard relative.hasPrefix(folder), relative.hasSuffix(".js") else { return false }
            return !relative.dropFirst(folder.count).contains("/")
        }
    }

    /// 只留白名单里的文件；去掉地址里的账号密码；没添加过的那一类整个不要（否则导入时会把对方已有的清空）
    static func clean(_ source: [String: Data]) -> [String: Data] {
        var result = source.filter { includes($0.key) }

        // 书源地址本身可以带 @（用来区分同站的不同书源），不能当成账号密码处理，所以不在这里面
        for path in [ruleList, uzList, catState, musicSourceList] {
            guard let data = result[path] else { continue }
            guard let json = try? JSONSerialization.jsonObject(with: data),
                  let cleaned = try? JSONSerialization.data(withJSONObject: strippingCredentials(json)) else {
                result[path] = nil
                continue
            }
            result[path] = cleaned
        }

        for path in [ruleList, bookSourceList, musicSourceList] where count(result[path]) == 0 {
            result[path] = nil
        }
        if count(result[uzList], key: "extensions") == 0, count(result[uzList], key: "subscriptions") == 0 {
            result[uzList] = nil
        }
        if result[catScript] == nil {
            result[catState] = nil
            result[catConfig] = nil
        }
        if result[uzList] == nil { result = result.filter { !$0.key.hasPrefix("uz/") } }
        if result[musicSourceList] == nil { result = result.filter { !$0.key.hasPrefix("Music/") } }
        return result
    }

    static func clean(defaults: [String: Any]) -> [String: Any] {
        var result = defaults.filter { defaultsKeys.contains($0.key) }
        if let list = result["bookSourceSubscriptions"] {
            result["bookSourceSubscriptions"] = strippingCredentials(list)
        }
        if let origins = result["bookSourceOrigins"] {
            result["bookSourceOrigins"] = strippingCredentials(origins)
        }
        return result
    }

    /// http://用户:密码@域名/… → http://域名/…（只处理值，不动字典的键）
    static func strippingCredentials(_ value: Any) -> Any {
        switch value {
        case let text as String:
            return text.replacingOccurrences(
                of: #"^(\s*https?://)[^/?#\s]*@"#, with: "$1", options: [.regularExpression, .caseInsensitive]
            )
        case let list as [Any]: return list.map(strippingCredentials)
        case let dict as [String: Any]: return dict.mapValues(strippingCredentials)
        default: return value
        }
    }

    /// JSON 数组（或者对象里某个数组字段）有几项
    static func count(_ data: Data?, key: String? = nil) -> Int {
        guard let data, let json = try? JSONSerialization.jsonObject(with: data) else { return 0 }
        if let key { return ((json as? [String: Any])?[key] as? [Any])?.count ?? 0 }
        return (json as? [Any])?.count ?? 0
    }
}
