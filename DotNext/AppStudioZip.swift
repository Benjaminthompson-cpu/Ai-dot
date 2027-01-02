import Foundation
import Compression

enum StudioArchiveError:LocalizedError {
    case bad(String)
    var errorDescription:String?{switch self{case .bad(let s):return s}}
}

/// Extract exactly one validated expected file from a small GitHub artifact ZIP.
/// No path traversal, archive-wide unpacking, encryption, ZIP64 or nested expansion.
enum StudioZip {
    static let cap=25*1024*1024
    static func extract(_ zip:Data,filename:String)throws->Data {
        guard zip.count>=22,zip.count<=cap,filename.utf8.count<=80,
              !filename.contains("/"),!filename.contains("\\"),!filename.contains("..") else{throw StudioArchiveError.bad("Artifact or filename exceeds the safe limit.")}
        let bytes=[UInt8](zip)
        func u16(_ o:Int)->Int? {guard o>=0,o+2<=bytes.count else{return nil};return Int(bytes[o])|Int(bytes[o+1])<<8}
        func u32(_ o:Int)->Int? {guard o>=0,o+4<=bytes.count else{return nil};return Int(bytes[o])|Int(bytes[o+1])<<8|Int(bytes[o+2])<<16|Int(bytes[o+3])<<24}
        var eocd:Int?
        let lower=max(0,bytes.count-65_557)
        for i in stride(from:bytes.count-22,through:lower,by:-1) {
            if u32(i)==0x06054b50,let comment=u16(i+20),i+22+comment==bytes.count {eocd=i;break}
        }
        guard let e=eocd,u16(e+4)==0,u16(e+6)==0,
              let entries=u16(e+10),entries>0,entries<=32,u16(e+8)==entries,
              let length=u32(e+12),let start=u32(e+16),start<=e,length<=e-start,start+length==e else{throw StudioArchiveError.bad("Unsupported or damaged ZIP directory.")}
        var selected:Data?
        var p=start
        let target=Array(filename.utf8)
        for _ in 0..<entries {
            guard p+46<=e,u32(p)==0x02014b50,
                  let flags=u16(p+8),let method=u16(p+10),let crc=u32(p+16),let packed=u32(p+20),let unpacked=u32(p+24),
                  let n=u16(p+28),let extra=u16(p+30),let comment=u16(p+32),let offset=u32(p+42),
                  p+46+n+extra+comment<=e else{throw StudioArchiveError.bad("Malformed ZIP entry.")}
            let name=Array(bytes[(p+46)..<(p+46+n)])
            if name==target {
                guard selected==nil,flags&1==0,(method==0||method==8),packed>0,unpacked>0,packed<=cap,unpacked<=cap,
                      offset+30<=start,u32(offset)==0x04034b50,u16(offset+8)==method,
                      let localFlags=u16(offset+6),localFlags&1==0,
                      let ln=u16(offset+26),let le=u16(offset+28),
                      offset+30+ln+le<=start,Array(bytes[(offset+30)..<(offset+30+ln)])==target else{throw StudioArchiveError.bad("Unexpected duplicate, encrypted or unsafe artifact entry.")}
                let begin=offset+30+ln+le
                guard packed<=start-begin else{throw StudioArchiveError.bad("Truncated artifact entry.")}
                let input=Array(bytes[begin..<(begin+packed)])
                let output:Data
                if method==0{
                    guard packed==unpacked else{throw StudioArchiveError.bad("Stored ZIP size mismatch.")}
                    output=Data(input)
                }else{
                    var dest=[UInt8](repeating:0,count:unpacked+1)
                    let capacity=dest.count
                    let count=dest.withUnsafeMutableBufferPointer{d in input.withUnsafeBufferPointer{s in
                        compression_decode_buffer(d.baseAddress!,capacity,s.baseAddress!,input.count,nil,COMPRESSION_ZLIB)
                    }}
                    guard count==unpacked else{throw StudioArchiveError.bad("ZIP decompression size mismatch.")}
                    output=Data(dest.prefix(count))
                }
                guard crc32(output)==UInt32(crc) else{throw StudioArchiveError.bad("Artifact checksum mismatch.")}
                selected=output
            }
            p+=46+n+extra+comment
        }
        guard p==e,let selected else{throw StudioArchiveError.bad("Expected file not present in GitHub artifact.")}
        return selected
    }
    static func crc32(_ data:Data)->UInt32 {
        let table:[UInt32]=(0..<256).map{index in
            var n=UInt32(index)
            for _ in 0..<8{n=(n&1 != 0) ? (0xedb88320^(n>>1)) : n>>1}
            return n
        }
        var crc:UInt32=0xffffffff
        for b in data{crc=table[Int((crc^UInt32(b))&0xff)]^(crc>>8)}
        return crc^0xffffffff
    }
}
