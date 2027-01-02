import Foundation
import Security

enum DotError: LocalizedError {
    case message(String)
    var errorDescription:String? {switch self{case .message(let s):return s}}
}
enum Vault {
    static func query(_ b:Brain)->[String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.thompson.dot.next",kSecAttrAccount as String:b.keyName] }
    static func load(_ b:Brain)->String {
        var q=query(b);q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let d=result as? Data else{return ""}
        return String(data:d,encoding:.utf8) ?? ""
    }
    static func save(_ b:Brain,_ value:String)->Bool {
        let s=value.trimmingCharacters(in:.whitespacesAndNewlines)
        let q=query(b); SecItemDelete(q as CFDictionary)
        guard !s.isEmpty else{return true}
        var payload=q;payload[kSecValueData as String]=Data(s.utf8);payload[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(payload as CFDictionary,nil)==errSecSuccess
    }
}
final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
enum DotService {
    // Fixed HTTPS providers, ephemeral sessions, no cookies or redirects, no paid model choice.
    static func request(_ r:URLRequest) async throws -> (Data,HTTPURLResponse) {
        let cfg=URLSessionConfiguration.ephemeral;cfg.timeoutIntervalForRequest=25;cfg.timeoutIntervalForResource=35;cfg.httpShouldSetCookies=false
        let session=URLSession(configuration:cfg,delegate:NoRedirect(),delegateQueue:nil);defer{session.invalidateAndCancel()}
        let (data,response)=try await session.data(for:r)
        guard let http=response as? HTTPURLResponse, data.count<2_500_000 else{throw DotError.message("Unexpected response or size limit.")}
        return (data,http)
    }
    static func ask(_ brain:Brain,key:String,messages:[[String:String]]) async throws -> (String,Int) {
        guard !key.isEmpty,let url=URL(string:brain.endpoint) else{throw DotError.message("Add a free API key in Settings.")}
        var req=URLRequest(url:url);req.httpMethod="POST";req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization");req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody=try JSONSerialization.data(withJSONObject:brain.body(messages))
        let (data,http)=try await request(req)
        guard http.statusCode==200 else{
            switch http.statusCode {
            case 401,403:throw DotError.message("Provider key rejected or free access not available.")
            case 402:throw DotError.message("Provider asks for payment. Blocked.")
            case 429:throw DotError.message("Free provider quota reached. Wait for reset.")
            default:throw DotError.message("Provider unavailable (HTTP \(http.statusCode)).")
            }
        }
        let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        if brain == .router,let usage=obj?["usage"] as? [String:Any], let cost=usage["cost"] as? Double,cost>0 {throw DotError.message("Unexpected nonzero provider cost reported; stop and check your plan.")}
        guard let choice=(obj?["choices"] as? [[String:Any]])?.first,let message=choice["message"] as? [String:Any],let raw=message["content"] as? String,!raw.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw DotError.message("No valid answer returned.")}
        let usage=obj?["usage"] as? [String:Any]
        return (AgentCore.bounded(raw,12000), usage?["total_tokens"] as? Int ?? 2000)
    }
    // Read-only, no account or keys: Wikipedia search via fixed public MediaWiki API.
    // The user deliberately enables research for this request; no conversation or memory is sent to the search endpoint.
    static func research(_ query:String) async throws -> [Source] {
        var components=URLComponents(string:"https://en.wikipedia.org/w/api.php")!
        components.queryItems=[.init(name:"action",value:"query"),.init(name:"generator",value:"search"),.init(name:"gsrsearch",value:AgentCore.bounded(query,180)),.init(name:"gsrlimit",value:"4"),.init(name:"prop",value:"extracts|info"),.init(name:"exintro",value:"1"),.init(name:"explaintext",value:"1"),.init(name:"exchars",value:"950"),.init(name:"inprop",value:"url"),.init(name:"format",value:"json"),.init(name:"formatversion",value:"2")]
        guard let url=components.url else{throw DotError.message("Invalid research query.")}
        var r=URLRequest(url:url);r.setValue("ThompsonDot/1.0 (personal iOS reference tool)",forHTTPHeaderField:"User-Agent")
        let (data,http)=try await request(r);guard http.statusCode==200 else{throw DotError.message("Public reference search unavailable.")}
        let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        let q=obj?["query"] as? [String:Any];let pages=q?["pages"] as? [[String:Any]] ?? []
        return pages.sorted{($0["index"] as? Int ?? 99)<($1["index"] as? Int ?? 99)}.compactMap { p in
            guard let title=p["title"] as? String,let url=p["fullurl"] as? String,let u=URL(string:url),u.scheme=="https",u.host=="en.wikipedia.org",let extract=p["extract"] as? String,!extract.isEmpty else{return nil}
            return Source(title:title,url:url,excerpt:AgentCore.bounded(extract,950),checked:Date())
        }
    }
}
