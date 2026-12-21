"""Read local kernel counters while the command window exists."""
import json
from pathlib import Path
import shutil
import time

def read(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ""

def cpu():
    values = list(map(int, read("/proc/stat").splitlines()[0].split()[1:9]))
    return sum(values), values[3] + values[4]

def status():
    mem = {s.split(":")[0]: int(s.split()[1]) for s in read("/proc/meminfo").splitlines()}
    disk = shutil.disk_usage("/")
    battery = next((p for p in Path("/sys/class/power_supply").glob("*")
                    if read(p/"type") == "Battery" and (p/"capacity").exists()), None)
    charge = read(battery/"capacity") if battery else ""
    charging = battery and read(battery/"status") == "Charging"
    temp = next((read(p/"temp1_input") for p in Path("/sys/class/hwmon").glob("hwmon*")
                 if read(p/"name") in ("coretemp", "k10temp")), "")
    wifi = [p for p in Path("/sys/class/net").iterdir() if (p/"wireless").exists() or p.name.startswith("wl")]
    connected = any(read(p/"operstate") == "up" for p in wifi)
    hours, minutes = divmod(int(float(read("/proc/uptime").split()[0]))//60,60)
    return dict(memory=round(100*(1-mem["MemAvailable"]/mem["MemTotal"])),
                disk=round(100*disk.used/disk.total),
                battery=(("⚡ " if charging else "")+charge+"%") if charge else "AC",
                temp=f"{round(int(temp)/1000)}°C" if temp.isdigit() else "—",
                wifi="Connected" if connected else "Offline" if wifi else "Unavailable",
                uptime=f"{hours}h {minutes:02}m")

if __name__ == "__main__":
    prev, idle = cpu()
    time.sleep(.18)
    while True:
        total, now = cpu()
        load = round(100*(1-(now-idle)/max(1,total-prev)))
        print(json.dumps(dict(cpu=max(0,min(100,load)), **status())), flush=True)
        prev, idle = total, now
        time.sleep(2)
