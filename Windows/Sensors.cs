using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace KlarWin;
public partial class Main {
    bool readingSensors;
    string sensorText="";
    static string Sensors(){
        // Read-only local WMI. Do not start any vendor service.
        var lines=new List<string>();
        try{
            var type=Type.GetTypeFromProgID("WbemScripting.SWbemLocator");
            if(type==null)return "";
            dynamic locator=Activator.CreateInstance(type)!;
            try{
                dynamic battery=locator.ConnectServer(".", @"root\wmi");
                string? instance=null;
                long? Read(string table,string field){
                    try{
                        foreach(dynamic row in battery.ExecQuery($"SELECT InstanceName, {field} FROM {table}")){
                            string name=(string)row.Properties_.Item("InstanceName").Value;
                            if(instance!=null&&instance!=name)continue;
                            object? value=row.Properties_.Item(field).Value;
                            if(value==null)continue;
                            long result=Convert.ToInt64(value);
                            if(result<0||result>=int.MaxValue)continue;
                            instance=name;
                            return result;
                        }
                    }catch(Exception){ /* not all drivers implement every class */ }
                    return null;
                }
                var design=Read("BatteryStaticData","DesignedCapacity");
                var full=Read("BatteryFullChargedCapacity","FullChargedCapacity");
                if(design>0&&full>0&&full<=design*1.2)lines.Add($"Batterihelse  {100.0*full/design:0} %");
                if(Read("BatteryCycleCount","CycleCount") is long cycles)lines.Add($"Ladesykluser  {cycles}");
                if(Read("BatteryStatus","DischargeRate") is long draw && draw>0&&draw<500000)lines.Add($"Forbruk  {draw/1000.0:0.0} W");
                else if(Read("BatteryStatus","ChargeRate") is long power&&power>0&&power<500000)lines.Add($"Lading  {power/1000.0:0.0} W");
            }catch(Exception){ /* no battery provider */ }
            try{
                dynamic monitor=locator.ConnectServer(".", @"root\LibreHardwareMonitor");
                foreach(dynamic sensor in monitor.ExecQuery("SELECT Name, Value FROM Sensor WHERE SensorType='Fan'")){
                    object? value=sensor.Properties_.Item("Value").Value;
                    if(value==null)continue;
                    double speed=Convert.ToDouble(value);
                    if(speed is >=0 and <30000){
                        string name=Convert.ToString(sensor.Properties_.Item("Name").Value);
                        lines.Add($"{name}  {speed:0} RPM");
                        if(lines.Count>=5)break;
                    }
                }
            }catch(Exception){ /* optional monitor not running */ }
        }catch(Exception){return "";}
        return string.Join("\n",lines);
    }
    async void RefreshSensors(){
        if(readingSensors||panel==null||extraMode!=2)return;
        readingSensors=true;
        var owner=panel;
        try{
            var result=await Task.Run(Sensors);
            if(panel!=owner||extraMode!=2)return;
            sensorText=result;
            UpdateExtra();
        }finally{readingSensors=false;}
    }
}
