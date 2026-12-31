namespace KlarWin;
public partial class App:System.Windows.Application {
    protected override void OnStartup(System.Windows.StartupEventArgs e){
        if(e.Args is ["--klar-av-worker"]){Antivirus.Serve();Shutdown();return;}
        base.OnStartup(e);
        new Main().Show();
    }
}
