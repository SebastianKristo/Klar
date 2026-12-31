import Foundation
@main struct NavigationTest {
    @MainActor static func main() async {
        let m=Model()
        let first=m.token
        let task=Task<Void,Never>{try? await Task.sleep(for:.seconds(120))}
        m.job=task;m.stage = .clean
        defer { task.cancel() }
        m.switchArea(.apps)
        precondition(!task.isCancelled && m.area == .apps && m.stage == nil && m.scanning)
        let second=m.token
        m.stage = .apps
        m.receive(first,stage:.guarding,rows:[])
        m.receive(first,inspected:77,current:"example")
        precondition(m.stage == .apps && m.inspected==0)
        m.switchArea(.smart)
        precondition(m.stage == .guarding && m.inspected==77 && m.token==first)
        m.switchArea(.apps)
        precondition(m.token==second && !task.isCancelled)
        let engine=Scanner()
        engine.rows=[Entry(URL(fileURLWithPath:"/tmp/example"),"Test",100)]
        m.finish(engine,first,"",1)
        precondition(m.area == .apps && m.stage == .apps && m.rows.isEmpty)
        m.switchArea(.smart)
        m.receive(first,stage:.clean,rows:[])
        precondition(m.done && m.rows.count==1 && m.stage==nil)
        m.stopBackground(.apps)
        precondition(!m.scanning && m.done)
        m.reset(.smart)
        precondition(!m.done && m.rows.isEmpty)
        m.stage = .smart
        let cancelled=m.token
        m.switchArea(.apps)
        m.stopBackground(.smart)
        m.finish(engine,cancelled,"",1)
        precondition(m.background.isEmpty && !m.done && m.rows.isEmpty)
        m.switchArea(.smart)
        m.modules=[.speed]
        m.scan()
        let real=m.job!
        m.switchArea(.apps)
        await real.value
        precondition(!real.isCancelled && m.area == .apps && m.stage==nil && !m.done)
        precondition(m.background[.smart] != nil && m.background[.smart]?.stage==nil)
        m.switchArea(.smart)
        precondition(m.done && !m.scanning)
        print("OK: Smart pleie continues, restores results, isolates callbacks and honours Stop")
    }
}
