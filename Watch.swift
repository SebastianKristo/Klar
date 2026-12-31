import Foundation

// One serial owner per session. Rust retains the previous state, never Swift pointers.
actor WatchedChanges {
    private let state=klar_watch_new()
    private final class Batch {var files=[URL]()}
    deinit {klar_watch_free(state)}
    func poll(_ roots:[URL])->(files:[URL],missing:Int,count:Int){
        let batch=Batch()
        var missing=0, count=0
        for root in roots {
            guard root.resolvingSymlinksInPath().path==root.path else {missing+=1;continue}
            let n=root.withUnsafeFileSystemRepresentation {path in
                klar_watch_poll(state,path,Unmanaged.passUnretained(batch).toOpaque()){ctx,raw in
                    guard let ctx,let raw else{return}
                    let batch=Unmanaged<Batch>.fromOpaque(ctx).takeUnretainedValue()
                    batch.files.append(URL(fileURLWithFileSystemRepresentation:raw,isDirectory:false,relativeTo:nil))
                }
            }
            if n<0 {missing+=1} else {count+=Int(n)}
        }
        return (batch.files,missing,count)
    }
    func acknowledge(_ files:[URL]){
        for file in files {file.withUnsafeFileSystemRepresentation{klar_watch_ack(state,$0)}}
    }
}
