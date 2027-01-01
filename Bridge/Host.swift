import Foundation
#if os(Linux)
import Glibc
#else
import Darwin
#endif

if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--manifest" {
    let manifest:[String:Any] = ["name":"local.voxa.links","description":"Voxa visible YouTube link reader","type":"stdio","allowed_origins":["chrome-extension://"+CommandLine.arguments[2]+"/"],"path":CommandLine.arguments[3]]
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:manifest))
    exit(0)
}

// Chrome owns this process and the pipes. No server or network access.
#if os(Linux)
let root = URL(fileURLWithPath:CommandLine.arguments[1])
#else
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Voxa/Links")
#endif
let request = root.appendingPathComponent("request")
let response = root.appendingPathComponent("response")
umask(0o077)
func bytes(_ n:Int) -> Data {
    var data = Data()
    while data.count < n {
        let more = FileHandle.standardInput.readData(ofLength:n-data.count)
        if more.isEmpty { exit(0) }
        data.append(more)
    }
    return data
}
// Confirm the native executable launched before showing a connected badge.
let hello = Data(#"{"state":"ready"}"#.utf8)
var helloSize = UInt32(hello.count).littleEndian
FileHandle.standardOutput.write(Data(bytes:&helloSize,count:4)+hello)
DispatchQueue.global().async {
    var last = ""
    while true {
        if let raw = try? String(contentsOf:request,encoding:.utf8), raw != last,
           let nonce = raw.split(separator:"|").first.map(String.init), UUID(uuidString:nonce) != nil {
            last = raw
            var fields = ["nonce":nonce]
            if raw != nonce {
                let parts = raw.components(separatedBy:"|")
                let pause = parts.count == 4 && parts[1] == "pause"
                guard parts.count == 3 || pause else { continue }
                let index = pause ? 2 : 1
                guard parts[index].range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil,
                      let expiry = Double(parts[index+1]), expiry > Date().timeIntervalSince1970 else { continue }
                fields[pause ? "pause" : "play"] = parts[index]
                fields["expiry"] = parts[index+1]
            }
            guard let msg = try? JSONEncoder().encode(fields) else { continue }
            var size = UInt32(msg.count).littleEndian
            FileHandle.standardOutput.write(Data(bytes:&size,count:4)+msg)
        }
        Thread.sleep(forTimeInterval:0.065)
    }
}
while true {
    let length = bytes(4).enumerated().reduce(0) { $0 | (Int($1.element) << ($1.offset*8)) }
    guard length > 0, length <= 8192 else { exit(1) }
    let data = bytes(length)
    guard let result = try? JSONDecoder().decode([String:String].self,from:data),
          let raw = try? String(contentsOf:request,encoding:.utf8), let nonce = raw.components(separatedBy:"|").first, result["nonce"] == nonce,
          UUID(uuidString:nonce) != nil else { continue }
    try? data.write(to:response,options:.atomic)
}
