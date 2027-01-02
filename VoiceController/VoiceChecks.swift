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
        print("Voice command parser, exact aliases, context, messages and safe URL checks passed")
    }
}
