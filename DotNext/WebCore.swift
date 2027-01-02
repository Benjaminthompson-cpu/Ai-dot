import Foundation

enum WebCore {
    static func isCurrent(_ q:String)->Bool {
        let t=q.lowercased()
        return ["latest","today","tonight","tomorrow","right now","current","this week","this month","recent","live score","fixture","result","weather","forecast","news","price of","how much is","opening times","champions league","fa cup"].contains{t.contains($0)}
    }
    static func shouldAutoSearch(_ q:String)->Bool {
        guard safeQuery(q) else{return false}
        let t=q.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if t.contains("https://") || t.contains("http://") || t.contains(" my ") || t.contains(" our ") || t.hasPrefix("my ") || t.hasPrefix("our "){return false}
        return isCurrent(t) || ["search ","research ","look up ","find information about ","who is ","what is ","when is ","where is ","how does ","how do i ","compare "].contains{t.hasPrefix($0)}
    }
    // Keep plainly private queries out of automatic and explicit third-party research.
    static func safeQuery(_ q:String)->Bool {
        let t=q.lowercased()
        if q.isEmpty || q.count>700 || q.contains("@") || q.contains("https://") || q.contains("http://") || q.contains("sk-or-") || q.contains("gsk_") || q.contains("tvly-"){return false}
        let secrets=["my password","my pin","my api key","my access token","my bank account","my bank balance","my credit card","my email inbox","my private messages","my medical record","my national insurance","my passport","my home address","my phone number","my location","my gps","verification code","private key","secret key","bearer "]
        if secrets.contains(where:{t.contains($0)}){return false}
        if t.range(of:"\\b(?:[0-9][ -]?){13,19}\\b",options:.regularExpression) != nil{return false}
        return true
    }
    static func publicURL(_ text:String)->URL? {
        guard text.count<=1500,let c=URLComponents(string:text),c.scheme?.lowercased()=="https",
              let host=c.host?.lowercased(),host.contains("."),c.user==nil,c.password==nil,
              c.port==nil||c.port==443 else{return nil}
        guard !host.hasSuffix(".local"),!host.hasSuffix(".internal"),!host.hasSuffix(".onion"),!host.hasSuffix(".localhost"),!host.hasSuffix(".lan"),!host.hasSuffix(".invalid"),!host.hasSuffix(".test"),
              host.range(of:"[a-z]",options:.regularExpression) != nil,!host.contains(":"),!host.allSatisfy({$0.isNumber||$0=="."}) else{return nil}
        let prohibited=["token","secret","signature","password","credential","auth","api_key","apikey","code","session","email","key","jwt","sig","access","refresh","x-amz","x-goog"]
        if let items=c.queryItems,items.contains(where:{item in prohibited.contains{item.name.lowercased().contains($0)}}){return nil}
        var clean=c;clean.fragment=nil
        return clean.url
    }
    static func suppliedURL(_ text:String)->URL? {
        let pattern="https://[^\\s<>]+"
        guard let range=text.range(of:pattern,options:.regularExpression) else{return nil}
        let raw=String(text[range]).trimmingCharacters(in:CharacterSet(charactersIn:".,;)]}"))
        return publicURL(raw)
    }
    static func validKey(_ s:String)->Bool {
        let v=s.trimmingCharacters(in:.whitespacesAndNewlines)
        return v.hasPrefix("tvly-") && v.count>=20 && v.count<=512 && !v.contains(where:{$0.isWhitespace||$0.isNewline}) && !v.contains("…") && !v.contains("*") && !v.contains("•")
    }
    static func tavilyBody(_ query:String)->[String:Any] {
        ["query":AgentCore.bounded(query,500),"search_depth":"basic","max_results":4,"chunks_per_source":2,"include_answer":false,"include_raw_content":false,"auto_parameters":false,"include_usage":true,"topic":"general"]
    }
}
struct WebQuota: Codable {
    var month="",day="",monthCount=0,dayCount=0
    mutating func reserve(_ date:Date=Date())->Bool {
        let today=Notebook.day(date),currentMonth=String(today.prefix(7))
        if currentMonth != month{month=currentMonth;monthCount=0}
        if today != day{day=today;dayCount=0}
        guard dayCount<20,monthCount<600 else{return false}
        dayCount+=1;monthCount+=1;return true
    }
}
