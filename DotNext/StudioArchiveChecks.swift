import Foundation
@main struct StudioArchiveChecks {
 static func main() throws {
    let stored=Data(base64Encoded:"UEsDBBQAAAAAAEJ9Il5QP22cFAAAABQAAAARAAAAZGVtby11bnNpZ25lZC5pcGF0ZXN0IG5hdGl2ZSBhcHAgZGF0YVBLAQIUAxQAAAAAAEJ9Il5QP22cFAAAABQAAAARAAAAAAAAAAAAAACAAQAAAABkZW1vLXVuc2lnbmVkLmlwYVBLBQYAAAAAAQABAD8AAABDAAAAAAA=")!
    let deflated=Data(base64Encoded:"UEsDBBQAAAAIAEJ9Il5QP22cFgAAABQAAAARAAAAZGVtby11bnNpZ25lZC5pcGErSS0uUchLLMksS1VILChQSEksSQQAUEsBAhQDFAAAAAgAQn0iXlA/bZwWAAAAFAAAABEAAAAAAAAAAAAAAIABAAAAAGRlbW8tdW5zaWduZWQuaXBhUEsFBgAAAAABAAEAPwAAAEUAAAAAAA==")!
    let wrong=Data(base64Encoded:"UEsDBBQAAAAIAEJ9Il5QP22cFgAAABQAAAAUAAAALi4vZGVtby11bnNpZ25lZC5pcGErSS0uUchLLMksS1VILChQSEksSQQAUEsBAhQDFAAAAAgAQn0iXlA/bZwWAAAAFAAAABQAAAAAAAAAAAAAAIABAAAAAC4uL2RlbW8tdW5zaWduZWQuaXBhUEsFBgAAAAABAAEAQgAAAEgAAAAAAA==")!
    let expected=Data("test native app data".utf8)
    let a=try StudioZip.extract(stored,filename:"demo-unsigned.ipa")
    let b=try StudioZip.extract(deflated,filename:"demo-unsigned.ipa")
    precondition(a==expected && b==expected)
    precondition((try? StudioZip.extract(wrong,filename:"demo-unsigned.ipa"))==nil)
    precondition((try? StudioZip.extract(stored,filename:"../demo-unsigned.ipa"))==nil)
    var corrupted=stored; corrupted[47] ^= 0x11
    precondition((try? StudioZip.extract(corrupted,filename:"demo-unsigned.ipa"))==nil)
    print("Verified stored/deflate artifact extraction, exact names, CRC and traversal rejection")
 }
}
