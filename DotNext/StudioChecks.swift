import Foundation
@main struct StudioChecks{
    static func main()throws{
        func expect(_ value:Bool,_ label:String){if !value{fatalError(label)}}
        let spec=StudioSpec.starter
        let compact=try StudioCore.json(spec)
        let roundtrip=try StudioCore.decode(compact)
        expect(try StudioCore.json(roundtrip)==compact,"strict canonical round trip")
        expect(!compact.contains("\"id\""),"editor UUID not in public schema")
        let pretty=try StudioCore.json(spec,pretty:true)
        let fenced="```json\n"+pretty+"\n```"
        expect(try StudioCore.json(StudioCore.decode(fenced))==compact,"single fenced local response")
        expect(StudioCore.validSlug("abc") && StudioCore.validSlug("finance2"),"slugs")
        expect(!StudioCore.validSlug("a") && !StudioCore.validSlug("Aba") && !StudioCore.validSlug("foo-bar") && !StudioCore.validSlug("abc\n"),"unsafe slugs")
        expect(StudioCore.validSlug(StudioCore.slug("12 MY App!")),"slug normalisation")
        expect(StudioCore.validToken("github_pat_example_01234567890123456789"),"fine-grained prefix")
        expect(!StudioCore.validToken("ghp_example_01234567890123456789"),"classic rejected")
        expect(StudioCore.privacyIssue("Contact name@example.com"),"email rejected")
        expect(StudioCore.privacyIssue("api_key: abcdef"),"key assignment rejected")
        expect(StudioCore.privacyIssue("github_pat_example01234567890123456789"),"token rejected")
        expect(!StudioCore.privacyIssue("Public sample tasks and budget"),"ordinary content")
        var bad=spec;bad.name="";do{try StudioCore.validate(bad);fatalError("empty name accepted")}catch{}
        bad=spec;bad.screens=[];do{try StudioCore.validate(bad);fatalError("zero screens accepted")}catch{}
        bad=spec;bad.screens=Array(repeating:spec.screens[0],count:6);do{try StudioCore.validate(bad);fatalError("too many screens accepted")}catch{}
        bad=spec;bad.screens[0].items=Array(repeating:"item",count:13);do{try StudioCore.validate(bad);fatalError("too many items accepted")}catch{}
        bad=spec;bad.screens[0].description=String(repeating:"x",count:241);do{try StudioCore.validate(bad);fatalError("oversized text accepted")}catch{}
        bad=spec;bad.summary="My email test@example.com";do{try StudioCore.validate(bad);fatalError("private content accepted")}catch{}
        let extra=String(compact.dropLast())+",\"code\":\"import os\"}"
        do{_=try StudioCore.decode(extra);fatalError("additional field accepted")}catch{}
        let draft=try StudioDispatchDraft(spec:spec,platform:.both)
        let object=try JSONSerialization.jsonObject(with:Data(draft.payloadJSON.utf8)) as? [String:Any]
        let inputs=object?["inputs"] as? [String:String]
        expect(object?["ref"] as? String==StudioFactory.ref && inputs?["build_id"]==draft.id && inputs?["platform"]=="both" && inputs?["spec_json"]==draft.specJSON,"exact reviewed payload")
        expect(StudioCore.validID(draft.id),"lowercase UUID")
        expect(StudioFactory.artifactMatches("studio-ios-"+draft.id,build:draft.id,platform:.both),"expected iOS artifact")
        expect(!StudioFactory.artifactMatches("studio-android-"+draft.id,build:draft.id,platform:.ios),"wrong platform blocked")
        expect(!StudioFactory.artifactMatches("studio-ios-"+draft.id+"/evil",build:draft.id,platform:.both),"unexpected artifact blocked")
        expect(!StudioFactory.runMatches(id:draft.id,title:"App Studio "+draft.id,path:StudioFactory.workflowPath,branch:"main",event:"workflow_dispatch",headSHA:"bad-commit",workflowID:1,expectedWorkflowID:1),"wrong revision")
        expect(StudioFactory.pinConfigured,"trusted factory pin must be configured"); if StudioFactory.pinConfigured{
            expect(StudioFactory.runMatches(id:draft.id,title:"App Studio "+draft.id,path:StudioFactory.workflowPath,branch:StudioFactory.ref,event:"workflow_dispatch",headSHA:StudioFactory.trustedCommit,workflowID:1,expectedWorkflowID:1),"pinned exact run")
        }
        expect(StudioFactory.runURL(123)?.absoluteString=="https://github.com/Benjaminthompson-cpu/Dot/actions/runs/123","fixed run URL")
        for kind in [StudioKind.records,.quiz,.habits]{_=try StudioCore.json(StudioCore.template(kind))}
        bad=StudioCore.template(.records);bad.screens[0].items=["Invalid | shell"];do{_=try StudioCore.json(bad);fatalError("invalid record field accepted")}catch{}
        bad=StudioCore.template(.quiz);bad.screens[0].items=["Q | same | same | nope"];do{_=try StudioCore.json(bad);fatalError("duplicate answers accepted")}catch{}
        expect(StudioFactory.runMatches(id:draft.id,title:"App Studio "+draft.id,path:StudioFactory.workflowPath,branch:"main",event:"workflow_dispatch",headSHA:StudioFactory.legacyCommit,workflowID:1,expectedWorkflowID:1),"legacy build still trusted")
        print("Studio checks passed: schema, privacy, exact public payload, run and artifact policy")
    }
}
