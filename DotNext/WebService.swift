import Foundation
import Security

enum WebSearchKey {
    static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.thompson.dot.next.web",kSecAttrAccount as String:"tavily"]
    static var protectedURL:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
          .appendingPathComponent("ThompsonDotWebKey",isDirectory:true).appendingPathComponent("tavily.key")
    }
    static func keychain()->String{
        var q=query;q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let d=result as? Data,let s=String(data:d,encoding:.utf8){return s}
        return ""
    }
    static func fetch()->String {
        let value=keychain()
        if !value.isEmpty{return value}
        return (try? String(contentsOf:protectedURL,encoding:.utf8)) ?? ""
    }
    static func save(_ key:String,allowFallback:Bool=false)throws{
        let value=key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard WebCore.validKey(value) else{throw DotError.message("Paste the full Tavily API key (tvly-…).")}
        let d=Data(value.utf8)
        var result=SecItemUpdate(query as CFDictionary,[kSecValueData as String:d] as CFDictionary)
        if result==errSecItemNotFound{var payload=query;payload[kSecValueData as String]=d;payload[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly;result=SecItemAdd(payload as CFDictionary,nil)}
        if result==errSecSuccess,keychain()==value {try? FileManager.default.removeItem(at:protectedURL);return}
        guard allowFallback,keychain().isEmpty else{throw DotError.message("Tavily Keychain storage failed (code "+String(result)+"). Enable protected storage or use keyless research.")}
        var wrote=false
        do{
            var dir=protectedURL.deletingLastPathComponent();try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
            var attrs=URLResourceValues();attrs.isExcludedFromBackup=true;try dir.setResourceValues(attrs)
            var file=protectedURL;try d.write(to:file,options:[.atomic,.completeFileProtection]);wrote=true;try file.setResourceValues(attrs)
            let protection=try FileManager.default.attributesOfItem(atPath:file.path)[.protectionKey]
            guard (protection as? FileProtectionType) == .complete || (protection as? String) == FileProtectionType.complete.rawValue else{throw DotError.message("Complete file protection not verified.")}
            guard fetch()==value else{throw DotError.message("Key readback failed.")}
        }catch{if wrote{try? FileManager.default.removeItem(at:protectedURL)};throw DotError.message("Protected key storage failed. Keyless research remains available.")}

    }
    static func forget(){SecItemDelete(query as CFDictionary);try? FileManager.default.removeItem(at:protectedURL)}
}
enum WebService {
    // Published free keyless endpoint; optional user-owned key only with explicit consent.
    // No paid depth, automatic parameter upgrade, extraction plugin, crawl or billing.
    static func search(_ query:String,key:String?) async throws -> [Source] {
        guard WebCore.safeQuery(query) else{throw DotError.message("Private or credential-like text not sent to web search.")}
        var r=URLRequest(url:URL(string:"https://api.tavily.com/search")!)
        r.httpMethod="POST";r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if let key,WebCore.validKey(key){r.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
        else{r.setValue("keyless",forHTTPHeaderField:"X-Tavily-Access-Mode")}
        r.httpBody=try JSONSerialization.data(withJSONObject:WebCore.tavilyBody(query))
        let(data,http)=try await DotService.request(r)
        switch http.statusCode {
        case 200:break
        case 429:throw DotError.message("Tavily free search is rate-limited. Try later or use a free Tavily key.")
        case 401,403:throw DotError.message("Tavily free access/key not accepted.")
        case 402:throw DotError.message("Tavily requested payment; stopped.")
        default:throw DotError.message("Web search unavailable (HTTP "+String(http.statusCode)+").")
        }
        guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let results=json["results"] as? [[String:Any]] else{throw DotError.message("Search did not return usable results.")}
        let now=Date()
        return Array(results.prefix(4)).compactMap { row in
            guard let title=row["title"] as? String,let u=row["url"] as? String,let url=WebCore.publicURL(u),let content=row["content"] as? String,!content.isEmpty else{return nil}
            return Source(title:AgentCore.bounded(title,160),url:url.absoluteString,excerpt:AgentCore.bounded(content,1300),checked:now)
        }
    }
    // Free Jina Reader URL conversion: only a user-supplied public HTTPS page; no credentials,
    // cookies, login sessions, private address or automatic traversal. No key or account.
    static func read(_ url:URL) async throws -> [Source] {
        guard let safe=WebCore.publicURL(url.absoluteString),let endpoint=URL(string:"https://r.jina.ai/"+safe.absoluteString) else{throw DotError.message("Only public HTTPS URLs without credentials can be read.")}
        var r=URLRequest(url:endpoint);r.setValue("application/json",forHTTPHeaderField:"Accept");r.setValue("direct",forHTTPHeaderField:"X-Engine")
        let (data,http)=try await DotService.request(r)
        guard http.statusCode==200 else{throw DotError.message("Public page reader unavailable (HTTP "+String(http.statusCode)+").")}
        guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],let result=json["data"] as? [String:Any],
              let content=result["content"] as? String,!content.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw DotError.message("No readable public text returned.")}
        let returned=result["url"] as? String ?? safe.absoluteString
        guard let verified=WebCore.publicURL(returned) else{throw DotError.message("Reader returned an unsupported URL.")}
        return [Source(title:AgentCore.bounded(result["title"] as? String ?? verified.host ?? "Public webpage",160),url:verified.absoluteString,excerpt:AgentCore.bounded(content,3000),checked:Date())]
    }
}
