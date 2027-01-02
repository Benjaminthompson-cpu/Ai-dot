import Foundation

struct VoiceContact: Codable, Identifiable, Equatable {
    var id = UUID()
    var alias: String
    var phone: String
}
struct VoiceRoutine: Codable, Identifiable, Equatable {
    var id = UUID()
    var phrase: String
    var shortcut: String
}
struct SearchContext: Codable, Equatable {
    var query: String
    var days: Int?
}
enum VoiceAction: Equatable {
    case message(VoiceContact, String)
    case youtube(SearchContext)
    case routine(VoiceRoutine, String)
    case webSearch(String)
}
enum VoiceProblem: LocalizedError {
    case problem(String)
    var errorDescription: String? { if case let .problem(s)=self{return s};return nil }
}
enum VoiceCore {
    static func trim(_ s:String)->String {s.trimmingCharacters(in:.whitespacesAndNewlines)}
    static func match(_ s:String,_ pattern:String)->[String]?{
        guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]),let m=re.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) else{return nil}
        return (0..<m.numberOfRanges).map{i in guard let r=Range(m.range(at:i),in:s) else{return ""};return String(s[r])}
    }
    static func normalize(_ s:String)->String {trim(s).folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_GB")).lowercased()}
    static func phone(_ text:String)->String? {
        let cleaned=trim(text)
        guard !cleaned.isEmpty,cleaned.unicodeScalars.allSatisfy({("0123456789+ -().".unicodeScalars).contains($0)}) else{return nil}
        var digits=String(cleaned.filter{$0.isASCII && $0.isNumber})
        if cleaned.hasPrefix("00"){digits=String(digits.dropFirst(2))}
        else if digits.hasPrefix("0") && !cleaned.hasPrefix("+"){digits="44"+digits.dropFirst()}
        guard (8...15).contains(digits.count),!digits.hasPrefix("0") else{return nil}
        return digits
    }
    static func cleanAlias(_ s:String)->Bool{
        (1...60).contains(trim(s).count) && !s.unicodeScalars.contains(where:{$0.properties.generalCategory == .control || $0.properties.generalCategory == .format})
    }
    static func parse(_ raw:String,contacts:[VoiceContact],routines:[VoiceRoutine],context:SearchContext?) throws -> VoiceAction{
        var command=trim(raw)
        guard (1...1200).contains(command.count) else{throw VoiceProblem.problem("Say or type a command of up to 1,200 characters.")}
        if let wake=match(command,"^(?:hey dot|hey thompson)[, :]+(.+)$"){command=trim(wake[1])}
        if let polite=match(command,"^please\\s+(.+)$"){command=trim(polite[1])}
        let whats="what['’]?s[\\s'’]*app"
        // Match exact contact aliases, longest first; never guess a recipient.
        let messagePattern="^(?:open\\s+"+whats+"\\s+(?:and|then)\\s+)?(?:(?:send\\s+(?:a\\s+)?(?:"+whats+"\\s+)?message(?:\\s+to)?|text|message|tell|"+whats+")\\s+)(.+)$"
        if let m=match(command,messagePattern) {
            let remaining=trim(m[1])
            let sorted=contacts.sorted{$0.alias.count>$1.alias.count}
            for contact in sorted {
                let escaped=NSRegularExpression.escapedPattern(for:trim(contact.alias))
                guard let c=match(remaining,"^"+escaped+"(?=$|[\\s:,(])([\\s\\S]*)$") else{continue}
                var body=trim(c[1])
                if let route=match(body,"^(?:on|via|using)\\s+"+whats+"(?:\\s+|$)([\\s\\S]*)$"){body=trim(route[1])}
                if let marker=match(body,"^(?:(?:saying|say|that says|message says)\\s+|[:,]\\s*)([\\s\\S]*)$"){body=trim(marker[1])}
                if body.hasPrefix("("),body.hasSuffix(")"){body=trim(String(body.dropFirst().dropLast()))}
                if body.hasPrefix("\""),body.hasSuffix("\""){body=String(body.dropFirst().dropLast())}
                guard !body.isEmpty,body.count<=1000 else{throw VoiceProblem.problem("Include the exact message after the contact name.")}
                guard phone(contact.phone)==contact.phone else{throw VoiceProblem.problem("Fix this contact’s international phone number first.")}
                return .message(contact,body)
            }
            if !routines.contains(where:{normalize($0.phrase)==normalize(command)}){throw VoiceProblem.problem("No exact saved contact alias matched. Add the recipient in People, then repeat the command.")}
        }
        // Contextual refinement works only on a search launched from this app.
        let low=normalize(command)
        if match(low,"^(?:(?:now|please)\\s+)?(?:refine|filter|sort|show|find|make|only)\\b") != nil &&
            ["newest","latest","recent","this week","today","this month","last month","last 7 days","last 30 days"].contains(where:{low.contains($0)}) {
            guard let previous=context else{throw VoiceProblem.problem("Start a YouTube search first, then ask for newer videos.")}
            let days=low.contains("today") ? 1 : (low.contains("month")||low.contains("30 days") ? 30:7)
            return .youtube(SearchContext(query:previous.query,days:days))
        }
        if ["newest videos","latest videos","only newest","newest first","newest","latest","this week","today"].contains(low) {
            guard let previous=context else{throw VoiceProblem.problem("Start a YouTube search first.")}
            return .youtube(SearchContext(query:previous.query,days:low=="today" ? 1:7))
        }
        let patterns=[
            "^(?:open|launch)\\s+you[\\s]*tube\\s+(?:and|then)\\s+(?:search(?:\\s+for)?|find|look for)\\s+(.+)$",
            "^search\\s+you[\\s]*tube\\s+(?:for\\s+)?(.+)$",
            "^you[\\s]*tube\\s+(?:search\\s+(?:for\\s+)?)?(.+)$",
            "^(?:find|search(?:\\s+for)?)\\s+(.+?)\\s+on\\s+you[\\s]*tube$"
        ]
        for p in patterns {
            if let m=match(command,p){
                var query=trim(m[1]);var days:Int?=nil
                if let refinement=match(query,"^(.+?)\\s+(?:and|then)\\s+(?:show|filter(?: to)?|sort(?: by)?|refine(?: to)?)\\s+(?:the\\s+)?(?:newest|latest|recent)(?:\\s+(?:videos|ones|first))?$"){query=trim(refinement[1]);days=7}
                if let recent=match(query,"^(?:the\\s+)?(?:latest|newest|recent)\\s+(.+)$"){query=trim(recent[1]);days=7}
                guard (1...240).contains(query.count) else{throw VoiceProblem.problem("Use a shorter YouTube search.")}
                return .youtube(SearchContext(query:query,days:days))
            }
        }
        // Exact saved phrases or optional free-form text after an explicit 'with'.
        var routineCommand=command
        if let run=match(command,"^(?:run|execute)\\s+(.+)$"){routineCommand=trim(run[1])}
        for routine in routines.sorted(by:{$0.phrase.count>$1.phrase.count}) {
            let escaped=NSRegularExpression.escapedPattern(for:trim(routine.phrase))
            if normalize(routineCommand)==normalize(routine.phrase){return .routine(routine,"")}
            if let m=match(routineCommand,"^"+escaped+"\\s+with\\s+([\\s\\S]+)$"){return .routine(routine,trim(m[1]))}
        }
        if let web=match(command,"^(?:search (?:the )?web for|google|search safari for)\\s+(.+)$"){return .webSearch(trim(web[1]))}
        throw VoiceProblem.problem("I haven’t learned that command yet. Add an exact phrase linked to your own iPhone Shortcut, or try a WhatsApp message or YouTube search.")
    }
    static func encodedURL(scheme:String,host:String,path:String,query:[URLQueryItem])->URL?{
        var c=URLComponents();c.scheme=scheme;c.host=host;c.path=path;c.queryItems=query
        // URLComponents leaves literal plus signs unescaped; form-style decoders can read them as spaces.
        c.percentEncodedQuery=c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return c.url
    }
    static func whatsapp(_ contact:VoiceContact,_ body:String)->URL?{
        guard phone(contact.phone)==contact.phone,!trim(body).isEmpty,body.count<=1000 else{return nil}
        return encodedURL(scheme:"https",host:"wa.me",path:"/"+contact.phone,query:[URLQueryItem(name:"text",value:body)])
    }
    static func youtube(_ search:SearchContext,now:Date=Date())->URL?{
        var query=search.query
        if let days=search.days {
            let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat="yyyy-MM-dd"
            let date=now.addingTimeInterval(-Double(days)*86400)
            query += " after:"+f.string(from:date)
        }
        return encodedURL(scheme:"https",host:"www.youtube.com",path:"/results",query:[URLQueryItem(name:"search_query",value:query)])
    }
    static func shortcut(_ routine:VoiceRoutine,input:String)->URL?{
        guard cleanAlias(routine.shortcut),input.count<=1000 else{return nil}
        var q=[URLQueryItem(name:"name",value:routine.shortcut)]
        if !input.isEmpty {q += [URLQueryItem(name:"input",value:"text"),URLQueryItem(name:"text",value:input)]}
        return encodedURL(scheme:"shortcuts",host:"run-shortcut",path:"",query:q)
    }
    static func web(_ query:String)->URL?{encodedURL(scheme:"https",host:"www.google.com",path:"/search",query:[URLQueryItem(name:"q",value:query)])}
}
