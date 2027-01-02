import Foundation
@main struct Checks {
    static func main() throws{
        let contact=VoiceContact(alias:"Alex",phone:"447700900000")
        let long=VoiceContact(alias:"Alex Smith",phone:"447700900001")
        let routine=VoiceRoutine(phrase:"open camera",shortcut:"Camera Launch")
        func check(_ v:Bool,_ text:String){if !v{fatalError(text)}}
        func plan(_ s:String,_ ctx:SearchContext?=nil)throws->VoiceAction{try VoiceCore.parse(s,contacts:[contact,long],routines:[routine],context:ctx)}
        check(try plan("Open what's app and text Alex (what are you up to?)") == .message(contact,"what are you up to?"),"compound exact body")
        check(try plan("Hey Dot, send a WhatsApp message to Alex Smith saying Hello + welcome!") == .message(long,"Hello + welcome!"),"longest name")
        check(try plan("Message Alex on WhatsApp saying Hi") == .message(contact,"Hi"),"app route")
        do{_=try plan("Text Alexander saying hello");fatalError("partial contact matched")}catch{}
        do{_=try plan("Text Alex");fatalError("missing message")}catch{}
        let first=SearchContext(query:"coding videos",days:nil)
        check(try plan("open YouTube and search coding videos") == .youtube(first),"compound search")
        check(try plan("open YouTube and search coding videos and filter to newest videos") == .youtube(SearchContext(query:"coding videos",days:7)),"single-step recent search")
        check(try plan("now refine search to newest videos",first) == .youtube(SearchContext(query:"coding videos",days:7)),"contextual refine")
        do{_=try plan("show newest videos");fatalError("missing context accepted")}catch{}
        check(try plan("run open camera") == .routine(routine,""),"routine")
        check(try plan("run open camera with demo") == .routine(routine,"demo"),"routine input")
        check(VoiceCore.phone("07700 900000")=="447700900000","UK normalisation")
        check(VoiceCore.phone("+44 7700 900000")=="447700900000","international normalisation")
        check(VoiceCore.phone("https://example.org")==nil,"unsafe number")
        let url=VoiceCore.whatsapp(contact,"Hello & + # ?")!
        let q=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems
        check(q?.first?.value=="Hello & + # ?","encoded body")
        check(url.host=="wa.me" && url.path=="/447700900000","exact route")
        check(VoiceCore.youtube(SearchContext(query:"coding & Swift",days:7))?.host=="www.youtube.com","fixed search destination")
        check(VoiceCore.shortcut(routine,input:"Hello & +")?.scheme=="shortcuts","fixed shortcut scheme")
        func decode(_ kind:String,contactName:String="",message:String="",query:String="",days:Int=0,routineName:String="",input:String="",reply:String="")throws->ConversationDecision{
            let obj:[String:Any]=["kind":kind,"contact":contactName,"message":message,"query":query,"days":days,"routine":routineName,"input":input,"reply":reply]
            let data=try JSONSerialization.data(withJSONObject:obj)
            return try VoiceConversation.decode(String(decoding:data,as:UTF8.self),contacts:[contact,long],routines:[routine],youtube:first)
        }
        check(try decode("message",contactName:"Alex",message:"I’m on my way") == .proposed(.message(contact,"I’m on my way")),"validated AI proposal")
        check(try decode("message",contactName:"Al",message:"hello") == .reply("Which saved contact should I use? Add their alias in People if they're not listed.",ask:true),"no invented contact")
        check(try decode("refineYoutube",days:7) == .proposed(.youtube(SearchContext(query:"coding videos",days:7))),"AI contextual refinement")
        check(try decode("clarify",reply:"Which person?") == .reply("Which person?",ask:true),"clarifying question")
        do{_=try decode("execute",routineName:"open camera");fatalError("unsupported action accepted")}catch{}
        do{_=try decode("youtube",query:"x",days:999);fatalError("invalid date range accepted")}catch{}
        check(VoiceConversation.approval("Yeah, go for it!"),"natural approval")
        check(!VoiceConversation.approval("No, go ahead with something else"),"ambiguous approval blocked")
        check(!VoiceConversation.approval("yes but change the message"),"revision is not approval")
        let prompt=try VoiceConversation.input(utterance:"Please tell Alex hello",history:[],contacts:[contact],routines:[routine],youtube:first,pending:nil)
        check(prompt.contains("Alex") && !prompt.contains(contact.phone),"phone numbers excluded from AI input")
        print("Voice command parser, exact aliases, context, messages and safe URL checks passed")
    }
}
