import Foundation
struct Entry{let url:URL,detail:String; init(_ url:URL,_ g:String,_ n:Int,_ d:String){self.url=url;detail=d}}
struct LocalResult {var status:Int32,output:String}
enum Utility {static func binary(_ name:String)->String? {"/opt/homebrew/bin/"+name}}
@main struct Probe {
 static func main() throws {
  let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer {try? FileManager.default.removeItem(at:file)}
  try Data("klar test".utf8).write(to:file)
  DispatchQueue.concurrentPerform(iterations:16) { i in (i%2==0 ? ResidentAV.live : ResidentAV.shared).prepare() }
  ResidentAV.shared.prepare()
  for _ in 0..<300 where ResidentAV.loadStatus != "Kompilerer signaturer …" {Thread.sleep(forTimeInterval:0.01)}
  precondition(ResidentAV.loadStatus=="Kompilerer signaturer …")
  for (i,n) in [0,1,0].enumerated() {
    if n==0 {try Data(UUID().uuidString.utf8).write(to:file)}
    let r=(i==0 ? ResidentAV.live:ResidentAV.shared).scan([file])!
    print(r.summary);fflush(stdout);precondition(r.cached==n && r.files==1-n && r.skipped==0 && r.links==4*n)
  }
  for _ in 0..<100 where ResidentAV.loadStatus != "Motor lastet" {Thread.sleep(forTimeInterval:0.01)}
  precondition(ResidentAV.loadStatus=="Motor lastet")
  precondition(ResidentAV.live.scan([file])?.cached==1)
  precondition(ResidentAV.live.scan([file])?.skipped==1)
  precondition(ResidentAV.live.scan([file])?.local.status==2)
  precondition(ResidentAV.shared.scan([])==nil)
  precondition(ResidentAV.refreshAfterUpdate())
  precondition(ResidentAV.shared.scan([file])?.files==1)
 }
}
