import Foundation
import CryptoKit

/// Download the exact official artifact for a verified App Studio build, never an arbitrary URL.
enum StudioArtifactDownload {
    static func file(artifactID:Int,runID:Int,expectedArtifact:String,filename:String,token:String) async throws -> URL {
        guard artifactID>0,runID>0,!token.isEmpty,
              expectedArtifact.range(of:"^studio-(ios|android)-[a-f0-9-]{36}$",options:.regularExpression) != nil,
              filename.range(of:"^[a-z][a-z0-9]{2,29}-(unsigned\\.ipa|test\\.apk|ios-source\\.zip|android-source\\.zip)$",options:.regularExpression) != nil else{throw StudioArchiveError.bad("Unexpected artifact identity.")}
        let base="https://api.github.com/repos/Benjaminthompson-cpu/Dot/actions/"
        func authorized(_ path:String)->URLRequest {
            var r=URLRequest(url:URL(string:base+path)!);r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
            r.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept");r.setValue("ThompsonAppStudio",forHTTPHeaderField:"User-Agent")
            r.setValue("2022-11-28",forHTTPHeaderField:"X-GitHub-Api-Version")
            return r
        }
        let (info,metadata)=try await DotService.request(authorized("artifacts/"+String(artifactID)))
        guard metadata.statusCode==200,let a=try JSONSerialization.jsonObject(with:info) as? [String:Any],
              a["id"] as? Int==artifactID,a["name"] as? String==expectedArtifact,a["expired"] as? Bool==false,
              let size=a["size_in_bytes"] as? Int,size>0,size<=StudioZip.cap,
              let run=a["workflow_run"] as? [String:Any],run["id"] as? Int==runID,
              let sha=run["head_sha"] as? String,StudioFactory.trustedRevision(sha) else{throw StudioArchiveError.bad("Artifact is expired, oversized, or does not match the verified factory run.")}
        let cfg=URLSessionConfiguration.ephemeral;cfg.timeoutIntervalForRequest=30;cfg.timeoutIntervalForResource=60;cfg.httpShouldSetCookies=false;cfg.urlCache=nil
        let s=URLSession(configuration:cfg,delegate:NoRedirect(),delegateQueue:nil)
        defer{s.invalidateAndCancel()}
        let (_,redirect)=try await s.data(for:authorized("artifacts/"+String(artifactID)+"/zip"))
        guard let r=redirect as? HTTPURLResponse,[302,303,307].contains(r.statusCode),
              let location=r.value(forHTTPHeaderField:"Location"),let u=URL(string:location),u.scheme=="https",
              let host=u.host?.lowercased(),u.user==nil,u.password==nil,(u.port==nil||u.port==443),
              host.hasSuffix(".blob.core.windows.net")||host.hasSuffix(".actions.githubusercontent.com")||host.hasSuffix(".githubusercontent.com") else{throw StudioArchiveError.bad("GitHub did not provide a supported download redirect. Use the run page instead.")}
        // New request to pre-signed storage URL only. No GitHub token, cookies, or headers forwarded.
        var download=URLRequest(url:u);download.httpMethod="GET"
        let (temp,response)=try await s.download(for:download)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              let length=try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize,length>0,length<=StudioZip.cap else{throw StudioArchiveError.bad("Download failed or exceeded the artifact size limit.")}
        let zip=try Data(contentsOf:temp)
        if let digest=a["digest"] as? String,digest.hasPrefix("sha256:"){
            let sha=SHA256.hash(data:zip).map{String(format:"%02x",$0)}.joined()
            guard "sha256:"+sha==digest.lowercased() else{throw StudioArchiveError.bad("GitHub artifact SHA-256 mismatch.")}
        }
        let file=try StudioZip.extract(zip,filename:filename)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("StudioExport-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let output=dir.appendingPathComponent(filename)
        try file.write(to:output,options:.atomic)
        return output
    }
}
