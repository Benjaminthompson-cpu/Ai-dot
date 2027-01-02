import SwiftUI
import Foundation

@MainActor final class AppStudioModel:ObservableObject{
    @Published var spec=StudioSpec.starter
    @Published var prompt=""
    @Published var platform:StudioPlatform = .both
    @Published private(set) var store=StudioStorage.load()
    @Published private(set) var status="Design a local app, review its public blueprint and build when ready."
    @Published private(set) var busy=false
    @Published private(set) var tokenLocation=StudioVault.location
    @Published private(set) var exportedFile:URL?
    private var projectID:UUID?
    private var operation:Task<Void,Never>?
    var hasToken:Bool{tokenLocation != "No factory token"}
    func cancel(){operation?.cancel()}
    func report(_ message:String){status=message}
    private func persist()throws{try StudioStorage.save(store)}
    private func start(_ message:String,work:@escaping @MainActor () async throws->Void){
        guard !busy else{return};busy=true;status=message
        operation=Task{
            defer{busy=false;operation=nil}
            do{try await work()}catch{status=Task.isCancelled ? "Operation cancelled. A submitted build may still be running; refresh its exact build ID.":error.localizedDescription}
        }
    }
    func chooseTemplate(_ kind:StudioKind){
        guard !busy else{return};spec=StudioCore.template(kind);projectID=nil;status="Manual template loaded. Edit every screen before building."
    }
    func generate(revise:Bool=false,cloud:DotModel?=nil){
        let idea=prompt
        let current=revise ? spec:nil
        start(cloud == nil ? "Designing a native app on this iPhone…":"Designing with the explicitly selected free cloud model…"){
            let generated:StudioSpec
            if let cloud{generated=try await cloud.designStudio(idea,current:current)}else{generated=try await AppStudioService.generate(idea,current:current)}
            try Task.checkCancellation();self.spec=generated;if !revise{self.projectID=nil}
            self.status="Design ready. Test the real native preview, then refine or build. Nothing published."
        }
    }
    func saveProject(){
        guard !busy else{return}
        do{
            _=try StudioCore.json(spec)
            let id=projectID ?? UUID(),old=store
            store.projects.removeAll{$0.id==id};store.projects.insert(StudioProject(id:id,spec:spec,updated:Date()),at:0)
            store.projects=Array(store.projects.prefix(20))
            do{try persist()}catch{store=old;throw error};projectID=id;status="Project saved locally. Nothing published."
        }catch{status=error.localizedDescription}
    }
    func openProject(_ project:StudioProject){guard !busy else{return};spec=project.spec;projectID=project.id;status="Local project loaded."}
    func deleteProject(_ id:UUID){
        guard !busy else{return};let old=store
        store.projects.removeAll{$0.id==id}
        do{try persist();if projectID==id{projectID=nil};status="Local saved project removed."}catch{store=old;status="Could not remove saved project."}
    }
    func saveToken(_ token:String,allowFallback:Bool)->Bool{
        guard !busy else{return false}
        do{status=try StudioVault.store(token,allowFallback:allowFallback);tokenLocation=StudioVault.location;return true}
        catch{status=error.localizedDescription;tokenLocation=StudioVault.location;return false}
    }
    func forgetToken(){
        guard !busy else{return}
        do{try StudioVault.forget();status="Token removed from this iPhone. Revoke it separately in GitHub if needed."}
        catch{status=error.localizedDescription}
        tokenLocation=StudioVault.location
    }
    func testToken(){
        let token=StudioVault.load()
        start("Checking GitHub's fixed public factory (read-only)…"){
            self.status=try await AppStudioService.test(token)
        }
    }
    func draft()->StudioDispatchDraft?{
        guard !busy else{return nil}
        guard hasToken else{status="Connect your fine-grained factory token first.";return nil}
        do{return try StudioDispatchDraft(spec:spec,platform:platform)}
        catch{status=error.localizedDescription;return nil}
    }
    func dispatch(_ draft:StudioDispatchDraft){
        guard !busy,!store.builds.contains(where:{$0.id==draft.id}) else{return}
        let token=StudioVault.load()
        guard StudioCore.validToken(token) else{status="Store a valid factory token first.";return}
        guard StudioFactory.pinConfigured else{status="Trusted factory pin is not configured. Build blocked.";return}
        let old=store
        let build=StudioBuild(id:draft.id,spec:draft.spec,platform:draft.platform,created:Date(),runID:nil,status:"dispatch_pending",conclusion:nil,checked:nil,message:"Local request saved. GitHub has not confirmed dispatch.")
        store.builds.insert(build,at:0);store.builds=Array(store.builds.prefix(50))
        do{try persist()}catch{store=old;status="Could not safely save a build record. Nothing sent.";return}
        start("Verifying pinned factory and sending this one approved build…"){
            do{
                try await AppStudioService.dispatch(draft,token:token)
                self.updateBuild(draft.id){record in record.status="dispatch_accepted";record.message="GitHub accepted dispatch. Refresh to find the exact matching run."}
                self.status="Dispatch accepted by GitHub. Refresh this build to check real progress."
            }catch{
                self.updateBuild(draft.id){record in record.status="dispatch_unconfirmed";record.message=error.localizedDescription+" No automatic retry."}
                throw error
            }
        }
    }
    private func updateBuild(_ id:String,change:(inout StudioBuild)->Void){
        if let index=store.builds.firstIndex(where:{$0.id==id}){
            change(&store.builds[index]);do{try persist()}catch{status="Could not save latest build metadata; use Refresh to recover it."}
        }
    }
    func refresh(_ build:StudioBuild){
        let token=StudioVault.load()
        start("Reading GitHub metadata for build "+String(build.id.prefix(8))+"…"){
            let refreshed=try await AppStudioService.refresh(build,token:token)
            try Task.checkCancellation();self.updateBuild(build.id){$0=refreshed}
            self.status=refreshed.message ?? ("Verified GitHub status: "+refreshed.status.replacingOccurrences(of:"_",with:" ")+(refreshed.conclusion.map{" · "+$0} ?? ""))
        }
    }
    func download(_ artifact:StudioArtifact,build:StudioBuild,filename:String){
        guard !busy,build.status=="completed",build.conclusion=="success",!artifact.expired,
              let run=build.runID,let runID=Int(exactly:run),let artifactID=Int(exactly:artifact.id),
              StudioFactory.artifactMatches(artifact.name,build:build.id,platform:build.platform) else{status="Artifact is not verified and ready.";return}
        let token=StudioVault.load()
        start("Downloading and validating "+filename+"…"){
            let url=try await StudioArtifactDownload.file(artifactID:artifactID,runID:runID,expectedArtifact:artifact.name,filename:filename,token:token)
            try Task.checkCancellation()
            if let old=self.exportedFile{try? FileManager.default.removeItem(at:old)}
            self.exportedFile=url;self.status="Verified file extracted. Use Share to save to Files or sideload."
        }
    }
    func clearExport(){
        if let old=exportedFile{try? FileManager.default.removeItem(at:old)}
        exportedFile=nil
    }
}
private extension StudioTheme {
    var colors:[Color]{
        switch self{
        case .aurora:return [.indigo,.purple,.cyan]
        case .midnight:return [.black,.blue,.indigo]
        case .emerald:return [.black,.green,.mint]
        case .rose:return [.purple,.pink,.red]
        case .amber:return [.brown,.orange,.yellow]
        }
    }
}
@MainActor struct AppStudioView:View{
    @StateObject private var model=AppStudioModel()
    @EnvironmentObject private var dot:DotModel
    @State private var useCloud=false
    @State private var simulator=false
    @Environment(\.scenePhase) private var scenePhase
    @State private var section=0
    @State private var review:StudioDispatchDraft?
    @State private var token=""
    @State private var fallback=false
    @State private var deleteProject:StudioProject?
    @State private var expandedFailure:Set<String>=[]
    private let columns=[GridItem(.adaptive(minimum:112),spacing:10)]
    var body:some View{
        NavigationStack{
            ScrollView{
                VStack(alignment:.leading,spacing:16){
                    hero
                    Picker("Studio workspace",selection:$section){Text("Designer").tag(0);Text("Builds").tag(1);Text("Connection").tag(2)}.pickerStyle(.segmented)
                    statusCard
                    if section==0{designer}else if section==1{builds}else{connection}
                }.padding(16).padding(.bottom,20)
            }.background(Color.black.opacity(0.06))
                .navigationTitle("App Studio").navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented:$simulator){
            if let json=try? StudioCore.json(model.spec),let data=json.data(using:.utf8),let native=try? JSONDecoder().decode(PreviewAppSpec.self,from:data),native.valid{
                VStack(spacing:0){
                    HStack{Label("Interactive preview",systemImage:"play.rectangle").font(.headline);Spacer();Button("Done"){simulator=false}}.padding()
                    Text("Real iOS renderer · test data is temporary · links disabled").font(.caption2).foregroundStyle(.secondary).padding(.bottom,6)
                    PreviewStudioRoot(spec:native,persist:false).environment(\.openURL,OpenURLAction{_ in .discarded})
                }
            }else{Text("Fix invalid blueprint fields before previewing.")}
        }
        .sheet(item:$review){draft in
            StudioReviewSheet(draft:draft){model.dispatch(draft);section=1;review=nil}
        }
        .alert(item:$deleteProject){project in
            Alert(title:Text("Remove saved project?"),message:Text(project.spec.name+" will be removed from this device. GitHub builds are not changed."),primaryButton:.destructive(Text("Remove")){model.deleteProject(project.id)},secondaryButton:.cancel())
        }
        .onChange(of:scenePhase){new in if new != .active{model.cancel()}}
        .onDisappear{model.cancel()}
        .onReceive(NotificationCenter.default.publisher(for:ProcessInfo.thermalStateDidChangeNotification)){_ in if ProcessInfo.processInfo.thermalState != .nominal{model.cancel()}}
    }
    private var hero:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{
                ZStack{
                    RoundedRectangle(cornerRadius:17).fill(.white.opacity(0.12)).frame(width:52,height:52)
                    Image(systemName:"cube.transparent.fill").font(.system(size:28,weight:.semibold)).foregroundStyle(.white)
                }
                VStack(alignment:.leading,spacing:2){
                    Text("APP STUDIO").font(.caption.weight(.bold)).tracking(4).foregroundStyle(.white.opacity(0.75))
                    Text("Idea to installable").font(.title2.weight(.bold)).foregroundStyle(.white)
                }
                Spacer()
                Image(systemName:"sparkles").foregroundStyle(.cyan).font(.title2)
            }
            Text("Studio Pro · Custom data, real interactive preview and iterative AI design. Build a native app for free.").font(.subheadline).foregroundStyle(.white.opacity(0.9))
            HStack(spacing:8){badge("Local AI",icon:"brain.head.profile");badge("IPA / APK",icon:"shippingbox");badge("Free factory",icon:"lock.shield")}
        }.padding(18).background(LinearGradient(colors:[.black,.indigo.opacity(0.95),.teal.opacity(0.8)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:26)).overlay(RoundedRectangle(cornerRadius:26).strokeBorder(.white.opacity(0.2))).shadow(color:.indigo.opacity(0.25),radius:14,y:8)
    }
    private func badge(_ label:String,icon:String)->some View{
        Label(label,systemImage:icon).font(.caption2.weight(.semibold)).lineLimit(1).padding(7).background(.white.opacity(0.13),in:Capsule()).foregroundStyle(.white)
    }
    private var statusCard:some View{
        HStack(alignment:.top,spacing:10){
            if model.busy{ProgressView().tint(.cyan)}else{Image(systemName:"info.circle").foregroundStyle(.cyan)}
            Text(model.status).font(.callout).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
            if model.busy{Button("Stop"){model.cancel()}.font(.caption)}
        }.padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:16))
    }
    private func card<Content:View>(_ title:String,icon:String,@ViewBuilder content:()->Content)->some View{
        VStack(alignment:.leading,spacing:11){Label(title,systemImage:icon).font(.headline);content()}
            .padding(15).frame(maxWidth:.infinity,alignment:.leading).background(.thinMaterial,in:RoundedRectangle(cornerRadius:20))
    }
    private var designer:some View{
        VStack(alignment:.leading,spacing:14){
            card("AI brief",icon:"sparkles"){
                Text("Describe the specific screens, fields and features. Studio can create editable databases, habits, quizzes and more. Preview and refine before building.").font(.caption).foregroundStyle(.secondary)
                TextEditor(text:$model.prompt).frame(minHeight:85,maxHeight:140).padding(6).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                Toggle("Use stronger free OpenRouter AI",isOn:$useCloud).disabled(model.busy || !dot.available(.router))
                Text(useCloud ? "Only this generic brief and, for a revision, the public draft are sent. Requires verified $0 key cap and free-only routes.":"On-device AI. No app idea leaves your phone until you approve the public build.").font(.caption2).foregroundStyle(.secondary)
                HStack{Text("\(model.prompt.count)/1200").font(.caption2).foregroundStyle(.secondary);Spacer();Button("Design new app"){model.generate(cloud:useCloud ? dot:nil)}.buttonStyle(.borderedProminent).disabled(model.busy||model.prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty||model.prompt.count>1200)}
                Button("Refine current app"){model.generate(revise:true,cloud:useCloud ? dot:nil)}.buttonStyle(.bordered).disabled(model.busy||model.prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty||model.prompt.count>1200)
            }
            card("Manual starter templates",icon:"square.stack.3d.up"){
                LazyVGrid(columns:columns,spacing:9){
                    ForEach(StudioKind.allCases){kind in
                        Button{model.chooseTemplate(kind)}label:{VStack(spacing:7){Image(systemName:kind.icon).font(.title3);Text(kind.label).font(.caption.weight(.semibold))}.frame(maxWidth:.infinity).padding(.vertical,11).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain).disabled(model.busy)
                    }
                }
            }
            card("Blueprint editor",icon:"slider.horizontal.3"){
                Text("App identity").font(.subheadline.weight(.semibold))
                TextField("App name",text:$model.spec.name).textFieldStyle(.roundedBorder)
                HStack{TextField("Lowercase slug",text:$model.spec.slug).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder);Button("Auto"){model.spec.slug=StudioCore.slug(model.spec.name)}.buttonStyle(.bordered)}
                TextField("Public app summary",text:$model.spec.summary,axis:.vertical).textFieldStyle(.roundedBorder)
                Picker("Design theme",selection:$model.spec.theme){ForEach(StudioTheme.allCases){Text($0.label).tag($0)}}
                Divider()
                ForEach($model.spec.screens){$screen in
                    VStack(alignment:.leading,spacing:8){
                        HStack{Label(screen.kind.label,systemImage:screen.kind.icon).font(.subheadline.weight(.semibold));Spacer()
                            Button(role:.destructive){let id=screen.id;model.spec.screens.removeAll{$0.id==id}}label:{Image(systemName:"minus.circle")}.disabled(model.spec.screens.count<=1||model.busy)
                        }
                        TextField("Screen title",text:$screen.title).textFieldStyle(.roundedBorder)
                        Picker("Screen type",selection:$screen.kind){ForEach(StudioKind.allCases){Text($0.label).tag($0)}}
                        TextField("Description",text:$screen.description,axis:.vertical).textFieldStyle(.roundedBorder)
                        Text(screen.kind.itemGuide).font(.caption).foregroundStyle(.secondary)
                        TextEditor(text:Binding(get:{screen.items.joined(separator:"\n")},set:{screen.items=$0.split(separator:"\n",omittingEmptySubsequences:true).map(String.init)})).frame(minHeight:70,maxHeight:110).padding(5).background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:10))
                    }.padding(10).background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:13))
                }
                HStack{Text("\(model.spec.screens.count) / 5 screens").font(.caption).foregroundStyle(.secondary);Spacer()
                    Button("Add screen"){model.spec.screens.append(StudioScreen(title:"New screen",kind:.notes,description:"",items:[]))}.buttonStyle(.bordered).disabled(model.spec.screens.count>=5||model.busy)
                }
            }.disabled(model.busy)
            card("Blueprint preview",icon:"iphone"){
                Text("Test the exact iOS renderer before building. Android uses equivalent native components; neither preview replaces testing an installed app.").font(.caption).foregroundStyle(.secondary)
                StudioBlueprintPreview(spec:model.spec)
                Button{simulator=true}label:{Label("Run interactive preview",systemImage:"play.circle.fill").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).disabled(model.busy || (try? StudioCore.json(model.spec)) == nil)
                if let json=try? StudioCore.json(model.spec,pretty:true){
                    DisclosureGroup("View exact spec JSON"){Text(json).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(8)}
                    ShareLink(item:json){Label("Share blueprint JSON",systemImage:"square.and.arrow.up")}.buttonStyle(.bordered)
                }else{Text("Resolve invalid fields to review the JSON.").font(.caption).foregroundStyle(.orange)}
                Link(destination:StudioFactory.sourceURL){Label("Open public factory source templates",systemImage:"chevron.left.forwardslash.chevron.right")}
            }
            card("Deliverable",icon:"shippingbox"){
                Picker("Build target",selection:$model.platform){ForEach(StudioPlatform.allCases){Text($0.label).tag($0)}}.pickerStyle(.segmented)
                Text("iPhone IPA is unsigned for your own sideloading signer. Android APK is a test build. No App Store publishing or installation is automatic.").font(.caption).foregroundStyle(.secondary)
                HStack{
                    Button("Save locally"){model.saveProject()}.buttonStyle(.bordered).disabled(model.busy)
                    Spacer()
                    Button("Review public build"){review=model.draft();if !model.hasToken{section=2}}.buttonStyle(.borderedProminent).disabled(model.busy)
                }
            }
            card("Saved projects",icon:"folder"){
                if model.store.projects.isEmpty{Text("No locally saved projects.").font(.caption).foregroundStyle(.secondary)}
                ForEach(model.store.projects){project in
                    HStack{
                        VStack(alignment:.leading,spacing:3){Text(project.spec.name).font(.subheadline.weight(.semibold));Text(project.updated.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)}
                        Spacer();Button("Open"){model.openProject(project)}.buttonStyle(.bordered).disabled(model.busy)
                        Button(role:.destructive){deleteProject=project}label:{Image(systemName:"trash")}.disabled(model.busy)
                    }.padding(.vertical,3)
                }
            }
        }
    }
    private var connection:some View{
        VStack(alignment:.leading,spacing:14){
            card("Fixed GitHub factory",icon:"lock.shield"){
                LabeledContent("Repository",value:StudioFactory.fullName)
                LabeledContent("Visibility",value:"Public")
                LabeledContent("Workflow",value:"App Studio · Studio Pro")
                LabeledContent("Credential",value:model.tokenLocation)
                Text("This dedicated public repository accepts only a reviewed template blueprint. Never use real credentials or personal data in a project. Keep standard public GitHub-hosted Actions; do not add paid runners or billing.").font(.caption).foregroundStyle(.secondary)
                Link("Create fine-grained GitHub token",destination:StudioFactory.tokenURL)
                Text("In GitHub choose only Benjaminthompson-cpu/Dot, repository permissions Actions: Read and write; Metadata: Read. Set an expiry. No Contents write or account-wide access. Classic tokens are rejected.").font(.callout)
                SecureField("github_pat_…",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Toggle("Allow protected app-storage fallback only if Keychain fails",isOn:$fallback).font(.caption)
                HStack{
                    Button("Save token"){if model.saveToken(token,allowFallback:fallback){token="";fallback=false}}.buttonStyle(.borderedProminent).disabled(model.busy||token.isEmpty)
                    Button("Read-only test"){model.testToken()}.buttonStyle(.bordered).disabled(model.busy || !model.hasToken)
                }
                Button("Forget local token",role:.destructive){model.forgetToken();token=""}.disabled(model.busy || !model.hasToken)
                Link("Manage / revoke GitHub token",destination:URL(string:"https://github.com/settings/personal-access-tokens")!)
            }
            card("How builds are protected",icon:"checkmark.shield"){
                Text("Each dispatch uses a fresh UUID, exact public payload review and a trusted factory revision. The app never creates repositories, modifies source code on GitHub, enables paid features or retries a build automatically.").font(.callout).foregroundStyle(.secondary)
                Text(StudioFactory.pinConfigured ? "Factory revision pinned in this release.":"Factory pin not yet configured; dispatch blocked.").font(.caption.weight(.semibold))
            }
        }
    }
    private var builds:some View{
        VStack(alignment:.leading,spacing:14){
            if let exported=model.exportedFile{
                card("Verified download",icon:"checkmark.seal"){
                    Text(exported.lastPathComponent).font(.headline).textSelection(.enabled)
                    ShareLink(item:exported){Label("Share / Save to Files",systemImage:"square.and.arrow.up")}.buttonStyle(.borderedProminent)
                    Button("Clear local download",role:.destructive){model.clearExport()}.font(.caption)
                }
            }
            if model.store.builds.isEmpty{card("No builds yet",icon:"hammer"){Text("Create a blueprint, review its public payload and explicitly dispatch from Designer.").font(.callout).foregroundStyle(.secondary)}}
            ForEach(model.store.builds){build in
                card(build.spec.name,icon:"hammer"){
                    HStack{
                        Text(build.platform.label).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(build.status.replacingOccurrences(of:"_",with:" ").capitalized).font(.caption.weight(.semibold)).padding(7).background(statusColor(build.status,build.conclusion).opacity(0.2),in:Capsule()).foregroundStyle(statusColor(build.status,build.conclusion))
                    }
                    if let conclusion=build.conclusion{Text("GitHub conclusion: "+conclusion).font(.caption.weight(.semibold))}
                    Text("Build ID: "+build.id).font(.caption2.monospaced()).textSelection(.enabled)
                    Text("Requested "+build.created.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                    if let checked=build.checked{Text("Last checked "+checked.formatted(date:.omitted,time:.shortened)).font(.caption2).foregroundStyle(.secondary)}
                    if let message=build.message{Text(message).font(.caption).foregroundStyle(.secondary)}
                    HStack{
                        Button("Refresh status"){model.refresh(build)}.buttonStyle(.borderedProminent).disabled(model.busy || !model.hasToken)
                        if let run=build.runID,let url=StudioFactory.runURL(run){Link("GitHub run",destination:url).buttonStyle(.bordered)}
                    }
                    if !build.jobs.isEmpty{
                        Divider();Text("Actual workflow jobs").font(.subheadline.weight(.semibold))
                        ForEach(build.jobs){job in
                            DisclosureGroup{
                                VStack(alignment:.leading,spacing:6){ForEach(job.steps){step in
                                    HStack(alignment:.top,spacing:7){Image(systemName:stepIcon(step.status,step.conclusion)).foregroundStyle(statusColor(step.status,step.conclusion));Text(step.name).font(.caption);Spacer();Text(step.conclusion ?? step.status).font(.caption2).foregroundStyle(.secondary)}
                                }}
                            }label:{
                                HStack{Image(systemName:stepIcon(job.status,job.conclusion)).foregroundStyle(statusColor(job.status,job.conclusion));Text(job.name).font(.subheadline);Spacer();Text(job.conclusion ?? job.status).font(.caption)}
                            }
                        }
                    }
                    if let conclusion=build.conclusion,["failure","timed_out","cancelled","action_required"].contains(conclusion){
                        Button(expandedFailure.contains(build.id) ? "Hide failure summary":"Explain build failure"){
                            if expandedFailure.contains(build.id){expandedFailure.remove(build.id)}else{expandedFailure.insert(build.id)}
                        }.buttonStyle(.bordered)
                        if expandedFailure.contains(build.id){Text(failureSummary(build)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)}
                    }
                    if !build.artifacts.isEmpty{
                        Divider();Text("Verified artifacts").font(.subheadline.weight(.semibold))
                        ForEach(build.artifacts){artifact in artifactRow(artifact,build:build)}
                    }
                }
            }
        }
    }
    private func artifactRow(_ artifact:StudioArtifact,build:StudioBuild)->some View{
        VStack(alignment:.leading,spacing:7){
            let ios=artifact.name.hasPrefix("studio-ios-")
            let filename=build.spec.slug+(ios ? "-unsigned.ipa":"-test.apk")
            Text(ios ? "iPhone IPA + source":"Android APK + source").font(.subheadline.weight(.semibold))
            Text(artifact.name+" · "+ByteCountFormatter.string(fromByteCount:artifact.size,countStyle:.file)+(artifact.expired ? " · expired":"")).font(.caption2).foregroundStyle(.secondary)
            if !artifact.expired,build.status=="completed",build.conclusion=="success"{
                HStack{
                    Button("Download "+(ios ? "IPA":"APK")){model.download(artifact,build:build,filename:filename)}.buttonStyle(.borderedProminent)
                    Button("Source ZIP"){model.download(artifact,build:build,filename:build.spec.slug+(ios ? "-ios-source.zip":"-android-source.zip"))}.buttonStyle(.bordered)
                }.disabled(model.busy || !model.hasToken)
            }
            if !artifact.expired,let run=build.runID,let url=StudioFactory.artifactURL(run:run,artifact:artifact.id){
                HStack{Link("GitHub artifact ZIP",destination:url);ShareLink(item:url){Image(systemName:"square.and.arrow.up")}}.font(.caption)
                Text("The GitHub link downloads an archive containing binary and source; sign-in may be required.").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(10).background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
    }
    private func failureSummary(_ build:StudioBuild)->String{
        let failed=build.jobs.flatMap{job in job.steps.filter{["failure","timed_out","cancelled","action_required"].contains($0.conclusion ?? "")}.map{job.name+" → "+$0.name+" ("+($0.conclusion ?? $0.status)+")"}}
        let failedJobs=build.jobs.filter{["failure","timed_out","cancelled","action_required"].contains($0.conclusion ?? "")}.map{$0.name+" ("+($0.conclusion ?? $0.status)+")"}
        let detail=failed.isEmpty ? failedJobs:failed
        return (detail.isEmpty ? "GitHub reported "+(build.conclusion ?? "a problem")+", but no failing step metadata was returned.":detail.joined(separator:"\n"))+"\nOpen the verified GitHub run for the exact compiler logs. Studio has not downloaded or sent logs to an AI and won't change or retry the build automatically."
    }
    private func statusColor(_ status:String,_ conclusion:String?)->Color{
        if conclusion=="success"{return .green}
        if let conclusion,["failure","timed_out","action_required"].contains(conclusion){return .red}
        if conclusion=="cancelled"{return .orange}
        if status=="in_progress"{return .cyan}
        return .secondary
    }
    private func stepIcon(_ status:String,_ conclusion:String?)->String{
        if conclusion=="success"{return "checkmark.circle.fill"}
        if let conclusion,["failure","timed_out","action_required"].contains(conclusion){return "xmark.circle.fill"}
        if conclusion=="cancelled"{return "minus.circle"}
        return status=="in_progress" ? "hourglass":"circle"
    }
}
private struct StudioBlueprintPreview:View{
    let spec:StudioSpec
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            HStack{Image(systemName:"app.fill").font(.title);VStack(alignment:.leading){Text(spec.name.isEmpty ? "Untitled":spec.name).font(.headline);Text(spec.summary).font(.caption).lineLimit(2)};Spacer()}
            ForEach(spec.screens){screen in
                HStack(alignment:.top,spacing:10){
                    Image(systemName:screen.kind.icon).font(.title3).frame(width:36,height:36).background(.white.opacity(0.14),in:RoundedRectangle(cornerRadius:10))
                    VStack(alignment:.leading,spacing:4){Text(screen.title).font(.subheadline.weight(.semibold));Text(screen.description).font(.caption2).lineLimit(2)
                        ForEach(Array(screen.items.prefix(2).enumerated()),id:\.offset){_,item in Text("• "+item).font(.caption2).lineLimit(1)}
                    };Spacer()
                }.padding(9).background(.black.opacity(0.2),in:RoundedRectangle(cornerRadius:12))
            }
        }.foregroundStyle(.white).padding(15).background(LinearGradient(colors:spec.theme.colors,startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
    }
}
private struct StudioReviewSheet:View{
    let draft:StudioDispatchDraft
    let confirm:()->Void
    @State private var approved=false
    @Environment(\.dismiss) private var dismiss
    var body:some View{
        NavigationStack{
            ScrollView{
                VStack(alignment:.leading,spacing:15){
                    Label("Public build review",systemImage:"exclamationmark.shield").font(.title2.bold())
                    Text("This one dispatch goes to the public Benjaminthompson-cpu/Dot GitHub repository. The exact payload below, job results and artifacts may be publicly visible. Remove all personal information, secrets and private details. No App Store publication or signing is included.").font(.callout)
                    LabeledContent("App",value:draft.spec.name);LabeledContent("Target",value:draft.platform.label)
                    Text("Exact public blueprint JSON").font(.headline)
                    Text(draft.specJSON).font(.system(.caption,design:.monospaced)).textSelection(.enabled).padding(12).frame(maxWidth:.infinity,alignment:.leading).background(.thinMaterial,in:RoundedRectangle(cornerRadius:12))
                    DisclosureGroup("Exact workflow request body"){
                        Text(draft.payloadJSON).font(.system(.caption2,design:.monospaced)).textSelection(.enabled)
                    }
                    Toggle("I reviewed the exact payload and approve this one public build.",isOn:$approved)
                    Button("Confirm & dispatch once"){confirm()}.buttonStyle(.borderedProminent).frame(maxWidth:.infinity).disabled(!approved)
                    Text("GitHub may queue or reject the run. Success is reported only after verified status; no automatic retry.").font(.caption).foregroundStyle(.secondary)
                }.padding(20)
            }.navigationTitle("Review").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}}
        }
    }
}
