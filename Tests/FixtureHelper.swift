// Offline pipe fixture for test_workflows.sh. No network, account or
// Workshop content. Downloads copy only the test's own silent sample.
import Foundation

typealias Object = [String: Any]
let args = CommandLine.arguments
guard let home = ProcessInfo.processInfo.environment["HOME"], home.contains("/local.openwallpaperengine.workflowtests/"),
      args.count > 1 else { exit(20) }
if args[1] == "download" {
    guard let line = readLine(), line.contains("OFFLINE_TEST"),
          let m = args.firstIndex(of: "-pubfile"), let d = args.firstIndex(of: "-dir"),
          args.indices.contains(m + 1), args.indices.contains(d + 1) else { exit(2) }
    let name = args[m+1]
    guard name.hasPrefix("900000"), name.count == 7 else { exit(21) }
    let root = URL(fileURLWithPath: args[d+1], isDirectory: true)
    let file = URL(fileURLWithPath: home).appendingPathComponent("Documents/Sample-0/test.mp4")
    print("43.00% sample.mp4")
    fflush(stdout)
    usleep(320_000)
    if name == "9000005" { exit(15) }
    try FileManager.default.copyItem(at: file, to: root.appendingPathComponent("test.mp4"))
    try Data(#"{"file":"test.mp4","type":"video","title":"Sample","preview":""}"#.utf8)
        .write(to:root.appendingPathComponent("project.json"))
    print("100.00% sample.mp4")
    exit(0)
}
guard args[1] == "serve" else { exit(10) }
while let line = readLine() {
    guard let object = try JSONSerialization.jsonObject(with:Data(line.utf8)) as? Object,
          let id = object["id"] as? Int, let method = object["method"] as? String else { exit(4) }
    let result: Object
    switch method {
    case "logOn":
        guard line.contains("OFFLINE_TEST") else { exit(19) }
        result = ["steamID":"10000000000000001"]
    case "ownsApp": result = ["owned":true]
    case "call":
        let files: [Object] = (1...7).map { index in
            ["publishedfileid":"900000\(index)", "consumer_app_id":431960, "title":"Fixture \(index)",
             "tags":[["tag":"Video"],["tag":"Everyone"]], "file_size":"16000"]
        }
        result = ["total":files.count, "publishedfiledetails":files]
    default: exit(12)
    }
    var data = try JSONSerialization.data(withJSONObject:["id":id, "result":result])
    data.append(10)
    try FileHandle.standardOutput.write(contentsOf:data)
}
