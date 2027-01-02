import Foundation

enum StudioTheme:String,CaseIterable,Codable,Identifiable {
    case aurora,midnight,emerald,rose,amber
    var id:String{rawValue}
    var label:String{rawValue.capitalized}
}
enum StudioKind:String,CaseIterable,Codable,Identifiable {
    case dashboard,notes,checklist,counter,timer,calculator,links,journal,budget,records,quiz,habits
    var id:String{rawValue}
    var label:String{rawValue.capitalized}
    var itemGuide:String{
        switch self{
        case .records:return "1–6 fields: Label | text, number, date or status (one per line)."
        case .quiz:return "Question | correct answer | wrong answer | wrong answer (one per line)."
        case .habits:return "Daily habit names, one per line (maximum 12)."
        case .links:return "Label | public HTTPS link (one per line)."
        default:return "Starter items · one per line (maximum 12)"
        }
    }
    var icon:String{
        switch self{case .dashboard:return "rectangle.grid.2x2.fill";case .notes:return "note.text";case .checklist:return "checklist";case .counter:return "number.circle";case .timer:return "timer";case .calculator:return "plus.forwardslash.minus";case .links:return "link";case .journal:return "book.closed";case .budget:return "sterlingsign.circle";case .records:return "tablecells.fill";case .quiz:return "questionmark.bubble.fill";case .habits:return "calendar.badge.checkmark"}
    }
}
enum StudioPlatform:String,CaseIterable,Codable,Identifiable{
    case ios,android,both
    var id:String{rawValue}
    var label:String{switch self{case .ios:return "iPhone · IPA";case .android:return "Android · APK";case .both:return "Both platforms"}}
    var artifactPrefixes:[String]{switch self{case .ios:return ["studio-ios-"];case .android:return ["studio-android-"];case .both:return ["studio-ios-","studio-android-"]}}
}
struct StudioScreen:Codable,Identifiable,Equatable{
    var id=UUID()
    var title:String
    var kind:StudioKind
    var description:String
    var items:[String]
    enum CodingKeys:String,CodingKey{case title,kind,description,items}
}
struct StudioSpec:Codable,Equatable{
    var name:String
    var slug:String
    var summary:String
    var theme:StudioTheme
    var screens:[StudioScreen]
    static let starter=StudioSpec(name:"My App",slug:"myapp",summary:"A personal local workspace.",theme:.aurora,screens:[StudioScreen(title:"Dashboard",kind:.dashboard,description:"Your personal workspace at a glance.",items:["Welcome","Quick overview"]),StudioScreen(title:"Notes",kind:.notes,description:"Keep your own notes on this device.",items:[])])
}
enum StudioError:LocalizedError{
    case message(String)
    var errorDescription:String?{switch self{case .message(let message):return message}}
}
enum StudioCore{
    static let maxJSON=24*1024
    private static let slugPattern="^[a-z][a-z0-9]{2,29}$"
    private static func matches(_ value:String,_ regex:String)->Bool{value.range(of:regex,options:.regularExpression) != nil}
    static func validSlug(_ value:String)->Bool{value.unicodeScalars.count>=3 && value.unicodeScalars.count<=30 && matches(value,slugPattern) && !value.contains(where:{$0.isNewline})}
    static func validID(_ value:String)->Bool{value==value.lowercased() && matches(value,"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$") && UUID(uuidString:value) != nil}
    static func slug(_ value:String)->String{
        var output=String(value.lowercased().unicodeScalars.filter{(97...122).contains($0.value)||(48...57).contains($0.value)}.map{Character(String($0))})
        if let first=output.first,!first.isLetter{output="app"+output}
        if output.count<3{output="app"+output}
        return String(output.prefix(30))
    }
    static func validToken(_ token:String)->Bool{
        token.hasPrefix("github_pat_") && (25...255).contains(token.count) && matches(token,"^[A-Za-z0-9_]+$") && !token.contains(where:{$0.isWhitespace || $0.isNewline})
    }
    static func privacyIssue(_ value:String)->Bool{
        let patterns=[
            "(?i)(?:github_pat_|gh[pousr]_|gsk_|sk-or-|sk-proj-|AKIA)[A-Za-z0-9_-]{6,}",
            "(?i)-----BEGIN[^\\n]{0,45}PRIVATE KEY-----",
            "(?i)\\b(?:password|passwd|api[-_ ]?key|access[-_ ]?token|secret)\\s*[:=]\\s*[^\\s]{3,}",
            "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}",
            "(?i)https?://[^/\\s:@]+:[^/\\s@]+@",
            "(?i)(?:\\+44|\\+1)\\s*[0-9 ()-]{8,18}"
        ]
        return patterns.contains{matches(value,$0)}
    }
    private static func text(_ value:String,max:Int,min:Int=0)->Bool{
        value.unicodeScalars.count<=max && value.trimmingCharacters(in:.whitespacesAndNewlines).unicodeScalars.count>=min &&
        !value.unicodeScalars.contains{scalar in scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .format}
    }
    static func validate(_ spec:StudioSpec)throws{
        guard text(spec.name,max:60,min:1),validSlug(spec.slug),text(spec.summary,max:240),(1...5).contains(spec.screens.count) else{throw StudioError.message("Use a 1–60 character app name, a lowercase 3–30 character slug, summary ≤240 characters and 1–5 screens.")}
        for (index,page) in spec.screens.enumerated(){
            guard text(page.title,max:50,min:1),text(page.description,max:240),page.items.count<=12,page.items.allSatisfy({text($0,max:240,min:1)}) else{throw StudioError.message("Screen \(index+1): title ≤50, description ≤240, up to 12 items of ≤240 characters.")}
            let parts=page.items.map{$0.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}}
            if page.kind == .records {
                guard (1...6).contains(parts.count),parts.allSatisfy({$0.count==2 && (1...40).contains($0[0].count) && ["text","number","date","status"].contains($0[1])}),Set(parts.map{$0[0].lowercased()}).count==parts.count else{throw StudioError.message("Records needs 1–6 uniquely named fields, each Label | text, number, date or status.")}
            }
            if page.kind == .quiz {
                guard !parts.isEmpty,parts.allSatisfy({$0.count==4 && $0.allSatisfy{!$0.isEmpty} && Set($0.dropFirst()).count==3}) else{throw StudioError.message("Quiz needs Question | correct answer | wrong answer | wrong answer, all answers distinct.")}
            }
            if page.kind == .habits && page.items.isEmpty{throw StudioError.message("Add at least one daily habit.")}
            if page.kind == .links && !page.items.allSatisfy(validLink){throw StudioError.message("Links must be valid public HTTPS URLs without credentials.")}
        }
        let all=[spec.name,spec.slug,spec.summary]+spec.screens.flatMap{[$0.title,$0.description]+$0.items}
        guard !all.contains(where:privacyIssue) else{throw StudioError.message("Possible credential, email address or private contact data found. Remove it before creating a public build.")}
    }
    static func validLink(_ item:String)->Bool {
        let raw=item.components(separatedBy:"|").last?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        guard let u=URLComponents(string:raw),u.scheme=="https",u.user==nil,u.password==nil,u.fragment==nil,u.port==nil||u.port==443,
              let h=u.host?.lowercased(),matches(h,"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$"),
              let ext=h.split(separator:".").last,matches(String(ext),"^[a-z]{2,63}$"),!["local","localhost","internal","home","lan","onion","test","invalid","example","arpa"].contains(String(ext)),!h.hasPrefix("localhost.") else{return false}
        let forbidden=["token","secret","signature","password","credential","auth","api_key","apikey","session","email","jwt","sig","refresh","x-amz","x-goog"]
        return !raw.contains("\\") && (u.queryItems ?? []).allSatisfy{q in !forbidden.contains(where:{q.name.lowercased().contains($0)})}
    }
    static func json(_ spec:StudioSpec,pretty:Bool=false)throws->String{
        try validate(spec)
        let encoder=JSONEncoder();encoder.outputFormatting=pretty ? [.sortedKeys,.prettyPrinted,.withoutEscapingSlashes]:[.sortedKeys,.withoutEscapingSlashes]
        let data=try encoder.encode(spec)
        guard data.count<=maxJSON,let text=String(data:data,encoding:.utf8) else{throw StudioError.message("The blueprint exceeds 24 KiB.")}
        return text
    }
    static func decode(_ raw:String)throws->StudioSpec{
        var input=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if input.hasPrefix("```json\n"),input.hasSuffix("\n```"){input=String(input.dropFirst(8).dropLast(4))}
        else if input.hasPrefix("```\n"),input.hasSuffix("\n```"){input=String(input.dropFirst(4).dropLast(4))}
        guard let data=input.data(using:.utf8),data.count<=maxJSON,
              let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(object.keys)==Set(["name","slug","summary","theme","screens"]),
              let screens=object["screens"] as? [[String:Any]],(1...5).contains(screens.count),
              screens.allSatisfy({Set($0.keys)==Set(["title","kind","description","items"])}) else{throw StudioError.message("Blueprint JSON must match the supported schema exactly.")}
        let spec:StudioSpec
        do{spec=try JSONDecoder().decode(StudioSpec.self,from:data)}
        catch{throw StudioError.message("Invalid blueprint field or unsupported screen/theme type.")}
        try validate(spec);_=try json(spec);return spec
    }
    static func template(_ kind:StudioKind)->StudioSpec{
        StudioSpec(name:kind.label+" Studio",slug:slug(kind.rawValue+"studio"),summary:"A local, personal "+kind.rawValue+" app.",theme:.aurora,screens:[StudioScreen(title:kind.label,kind:kind,description:"Designed for local use with no accounts or online services.",items:kind == .checklist ? ["First task","Second task"]:kind == .dashboard ? ["Overview","Today"]:kind == .records ? ["Name | text","Quantity | number","Status | status"]:kind == .quiz ? ["What is 7 × 8? | 56 | 64 | 54"]:kind == .habits ? ["Read","Walk","Plan tomorrow"]:[])])
    }
}
struct StudioDispatchDraft:Identifiable{
    let id:String
    let platform:StudioPlatform
    let spec:StudioSpec
    let specJSON:String
    let payloadJSON:String
    init(spec:StudioSpec,platform:StudioPlatform)throws{
        id=UUID().uuidString.lowercased();self.platform=platform;self.spec=spec;specJSON=try StudioCore.json(spec)
        let body:[String:Any]=["ref":StudioFactory.ref,"inputs":["build_id":id,"platform":platform.rawValue,"spec_json":specJSON]]
        let data=try JSONSerialization.data(withJSONObject:body,options:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes])
        guard let payload=String(data:data,encoding:.utf8) else{throw StudioError.message("Could not encode build payload.")}
        payloadJSON=payload
    }
}
struct StudioProject:Identifiable,Codable{
    let id:UUID
    let spec:StudioSpec
    let updated:Date
}
struct StudioBuildStep:Codable,Identifiable{
    let number:Int
    let name:String
    let status:String
    let conclusion:String?
    var id:Int{number}
}
struct StudioBuildJob:Codable,Identifiable{
    let id:Int64
    let name:String
    let status:String
    let conclusion:String?
    let steps:[StudioBuildStep]
}
struct StudioArtifact:Codable,Identifiable{
    let id:Int64
    let name:String
    let size:Int64
    let expired:Bool
}
struct StudioBuild:Identifiable,Codable{
    let id:String
    let spec:StudioSpec
    let platform:StudioPlatform
    let created:Date
    var runID:Int64?
    var status:String
    var conclusion:String?
    var checked:Date?
    var message:String?
    var jobs:[StudioBuildJob]=[]
    var artifacts:[StudioArtifact]=[]
}
struct StudioLocalStore:Codable{
    var projects:[StudioProject]=[]
    var builds:[StudioBuild]=[]
}
enum StudioFactory{
    static let owner="Benjaminthompson-cpu"
    static let repo="Dot"
    static let fullName=owner+"/"+repo
    static let ref="studio-pro"
    static let defaultBranch="main"
    static let legacyCommit="daf32df14645a65056bb2539dd8daa3408627452"
    static func trustedRevision(_ sha:String)->Bool{sha==trustedCommit||sha==legacyCommit}
    static let workflowPath=".github/workflows/app-studio.yml"
    static let workflowName="App Studio"
    // Root pins the exact reviewed Git blob before release.
    static let trustedCommit="8d347b1fe102dd94ff9bc915f48048a48a1ed25c"
    static let apiBase="https://api.github.com/repos/"+fullName
    static let webBase="https://github.com/"+fullName
    static var tokenURL:URL{URL(string:"https://github.com/settings/personal-access-tokens/new")!}
    static var sourceURL:URL{URL(string:webBase+"/tree/"+ref)!}
    static func runURL(_ id:Int64)->URL?{guard id>0 else{return nil};return URL(string:webBase+"/actions/runs/"+String(id))}
    static func artifactURL(run:Int64,artifact:Int64)->URL?{guard run>0,artifact>0 else{return nil};return URL(string:webBase+"/actions/runs/"+String(run)+"/artifacts/"+String(artifact))}
    static func runMatches(id:String,title:String,path:String,branch:String,event:String,headSHA:String,workflowID:Int64,expectedWorkflowID:Int64)->Bool{
        pinConfigured && StudioCore.validID(id) && title=="App Studio "+id && (path==workflowPath || path==workflowPath+"@refs/heads/"+branch) && ((branch==ref && headSHA==trustedCommit)||(branch==defaultBranch && headSHA==legacyCommit)) && event=="workflow_dispatch" && workflowID>0 && workflowID==expectedWorkflowID
    }
    static var pinConfigured:Bool{
        trustedCommit.count==40 && trustedCommit==trustedCommit.lowercased() && trustedCommit.range(of:"^[a-f0-9]{40}$",options:.regularExpression) != nil
    }
    static func artifactMatches(_ name:String,build:String,platform:StudioPlatform)->Bool{
        StudioCore.validID(build) && platform.artifactPrefixes.contains{ name==$0+build }
    }
}
