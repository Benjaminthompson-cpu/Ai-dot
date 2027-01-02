import Foundation
import Security

enum DotError: LocalizedError {
    case message(String)
    var errorDescription:String? {switch self{case .message(let s):return s}}
}
enum Vault {
    static func query(_ b:Brain)->[String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.thompson.dot.next",kSecAttrAccount as String:b.keyName] }
    static func keychain(_ b:Brain)->(String,OSStatus) {
        var q=query(b);q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        guard status==errSecSuccess,let d=result as? Data else{return ("",status)}
        return (String(data:d,encoding:.utf8) ?? "",status)
    }
    // Only used if the owner explicitly selects the fallback; a separate device-protected
    // app-sandbox file is never included in notebook exports or backups.
    static func fallbackURL(_ b:Brain)->URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("ThompsonDotPrivateKeys",isDirectory:true).appendingPathComponent(b.keyName+".key")
    }
    static func fallback(_ b:Brain)->String {
        guard let data=try? Data(contentsOf:fallbackURL(b)), data.count<1024 else{return ""}
        return String(data:data,encoding:.utf8) ?? ""
    }
    static func load(_ b:Brain)->String {
        let k=keychain(b).0
        return k.isEmpty ? fallback(b):k
    }
    static func location(_ b:Brain)->String {
        let (k,status)=keychain(b)
        if !k.isEmpty{return "Key stored in device Keychain"}
        if !fallback(b).isEmpty{return "Key stored in protected app storage"}
        return "No key stored (Keychain status "+String(status)+")"
    }
    static func store(_ b:Brain,_ value:String,allowFallback:Bool=false) throws -> String {
        let key=value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard AgentCore.validKey(key,for:b) else{throw DotError.message("Paste the complete "+(b == .router ? "sk-or-":"gsk_")+" API key, not its name or masked preview.")}
        let q=query(b)
        let data=Data(key.utf8)
        var status=SecItemUpdate(q as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status==errSecItemNotFound {
            var payload=q;payload[kSecValueData as String]=data;payload[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status=SecItemAdd(payload as CFDictionary,nil)
        }
        if status==errSecSuccess,keychain(b).0==key {
            try? FileManager.default.removeItem(at:fallbackURL(b))
            return "Key saved and read back from Keychain"
        }
        guard allowFallback else{throw DotError.message("Keychain could not persist this key (code "+String(status)+"). For sideloading, enable protected app storage fallback and connect again.")}
        // Never prefer a fallback over another readable Keychain key.
        if !keychain(b).0.isEmpty {throw DotError.message("Existing Keychain key could not be replaced. Forget that key before saving another.")}
        var directory=fallbackURL(b).deletingLastPathComponent()
        var wrote=false
        do{
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
            var excluded=URLResourceValues();excluded.isExcludedFromBackup=true;try directory.setResourceValues(excluded)
            var file=fallbackURL(b)
            try data.write(to:file,options:[.atomic,.completeFileProtection]);wrote=true;try file.setResourceValues(excluded)
            let attributes=try FileManager.default.attributesOfItem(atPath:file.path)
            let protection=attributes[.protectionKey]
            let complete=(protection as? FileProtectionType) == .complete || (protection as? String) == FileProtectionType.complete.rawValue
            guard complete,fallback(b)==key else{throw DotError.message("Protected storage check failed.")}
            return "Key saved and read back from device-protected app storage"
        }catch{
            if wrote{try? FileManager.default.removeItem(at:fallbackURL(b))}
            throw DotError.message("Protected key storage unavailable. No new key was saved.")
        }
    }
    static func forget(_ b:Brain)->Bool {
        let status=SecItemDelete(query(b) as CFDictionary)
        try? FileManager.default.removeItem(at:fallbackURL(b))
        return (status==errSecSuccess||status==errSecItemNotFound||keychain(b).0.isEmpty)&&load(b).isEmpty
    }
    static func save(_ b:Brain,_ value:String)->Bool {
        value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? forget(b) : ((try? store(b,value)) != nil)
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
    // Read-only authentication probe: no model generation, no credits consumed.
    static func validate(_ brain:Brain,key:String) async throws -> String {
        let endpoint=brain == .router ? "https://openrouter.ai/api/v1/key":"https://api.groq.com/openai/v1/models"
        var req=URLRequest(url:URL(string:endpoint)!);req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization");req.httpMethod="GET"
        let (data,http)=try await request(req)
        switch http.statusCode {
        case 200: break
        case 401:throw DotError.message("HTTP 401: key invalid, incomplete or revoked.")
        case 403:throw DotError.message("HTTP 403: account or key access blocked.")
        case 402:throw DotError.message("HTTP 402: account requires credits. Do not add payment details.")
        case 429:throw DotError.message("HTTP 429: provider rate limit. Try later.")
        default:throw DotError.message("HTTP "+String(http.statusCode)+": provider unavailable.")
        }
        guard let object=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw DotError.message("Unexpected provider metadata.")}
        if brain == .router {
            guard let keyInfo=object["data"] as? [String:Any] else{throw DotError.message("OpenRouter did not return key metadata.")}
            if let limit=keyInfo["limit"] as? Double, limit != 0 {return "Key accepted; spending cap is not zero. Use free models only and set the key cap to $0."}
            if let quota=keyInfo["free_model_daily_requests"] as? [String:Any],let remaining=quota["remaining"] as? Int{return "Key accepted · "+String(max(0,remaining))+" free provider requests remaining."}
            return "Key accepted by OpenRouter."
        }
        guard let list=object["data"] as? [[String:Any]],list.contains(where:{$0["id"] as? String == brain.model}) else{throw DotError.message("Key accepted, but GPT-OSS 120B unavailable on this account.")}
        return "Key accepted by Groq; GPT-OSS 120B listed."
    }
    static func ask(_ brain:Brain,key:String,messages:[[String:String]]) async throws -> (String,Int) {
        guard !key.isEmpty,let url=URL(string:brain.endpoint) else{throw DotError.message("Add a free API key in Settings.")}
        var req=URLRequest(url:url);req.httpMethod="POST";req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization");req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody=try JSONSerialization.data(withJSONObject:brain.body(messages))
        let (data,http)=try await request(req)
        guard http.statusCode==200 else{
            switch http.statusCode {
            case 401:throw DotError.message("HTTP 401: provider key invalid or revoked.")
            case 403:throw DotError.message("HTTP 403: free access or key budget blocked.")
            case 400:throw DotError.message("HTTP 400: provider rejected the free model request.")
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
    // Official Fantasy Premier League public endpoints, only for a matching fixture question.
    // No user query, key, account information, or personal data is sent to either endpoint.
    static func fixtures(_ question:String) async throws -> (String,[Source])? {
        guard FixtureCore.requested(question) else{return nil}
        async let teamsResponse=request(URLRequest(url:URL(string:"https://fantasy.premierleague.com/api/bootstrap-static/")!))
        async let fixturesResponse=request(URLRequest(url:URL(string:"https://fantasy.premierleague.com/api/fixtures/")!))
        let (td,th)=try await teamsResponse
        let (fd,fh)=try await fixturesResponse
        guard th.statusCode==200,fh.statusCode==200 else{throw DotError.message("Official Premier League data currently unavailable.")}
        let teams=try JSONDecoder().decode(PLBootstrap.self,from:td).teams
        let fixtures=try JSONDecoder().decode([PLFixture].self,from:fd)
        let team=FixtureCore.team(question,teams)
        let all=question.lowercased().contains("premier league") && team==nil
        guard team != nil || all else{return nil}
        let now=Date()
        let lines=FixtureCore.matches(team,all:all,teams:teams,fixtures:fixtures,now:now)
        let heading=team.map{"Upcoming "+$0.name+" Premier League fixtures"} ?? "Upcoming Premier League fixtures"
        let answer=lines.isEmpty ? heading+" — no confirmed future kickoff returned." : heading+":"+lines.joined()+"\n\nUK times, league matches only; schedules can change. Checked "+now.formatted(date:.abbreviated,time:.shortened)+"."
        return (answer,[Source(title:"Official Premier League / FPL fixture data",url:"https://fantasy.premierleague.com/api/fixtures/",excerpt:answer,checked:now)])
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
