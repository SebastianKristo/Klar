namespace KlarWin;
public partial class App:System.Windows.Application {
    protected override void OnStartup(System.Windows.StartupEventArgs e){
        if(e.Args is ["--klar-av-worker"]){Antivirus.Serve();Shutdown();return;}
        if(System.IO.File.Exists(global::KlarWin.Main.GuardPath))
            _=System.Threading.Tasks.Task.Run(Antivirus.Prepare);
        base.OnStartup(e);
        new Main().Show();
    }
}
