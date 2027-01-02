import Foundation
@main struct WebChecks {
    static func main(){
        precondition(WebCore.shouldAutoSearch("latest iPhone news"))
        precondition(!WebCore.shouldAutoSearch("write me a poem"))
        precondition(!WebCore.safeQuery("my API key is sk-or-secret"))
        precondition(!WebCore.safeQuery("email me at person@example.com"))
        precondition(!WebCore.safeQuery("my credit card 1234567890123456"))
        precondition(WebCore.publicURL("https://example.com/document") != nil)
        precondition(WebCore.publicURL("http://example.com")==nil)
        precondition(WebCore.publicURL("https://192.168.0.1/") == nil)
        precondition(WebCore.publicURL("https://localhost.local/") == nil)
        precondition(WebCore.publicURL("https://example.com/?access_token=secret") == nil)
        precondition(WebCore.publicURL("https://user:pass@example.com") == nil)
        precondition(WebCore.suppliedURL("Read https://example.com/info.")?.path=="/info")
        let body=WebCore.tavilyBody("Test");precondition(body["search_depth"] as? String=="basic");precondition(body["auto_parameters"] as? Bool==false)
        var budget=WebQuota();let now=Date(timeIntervalSince1970:0)
        for _ in 0..<20{precondition(budget.reserve(now))}
        precondition(!budget.reserve(now));precondition(budget.reserve(now.addingTimeInterval(86400)))
        print("Passed bounded web quota, safe public URL and query filters, free search configuration")
    }
}
