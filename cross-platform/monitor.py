#!/usr/bin/env python3
"""
MacMonitor Cross-Platform Edition (Beta v0.9)
Runs on Windows PC, Windows/Linux Notebooks, and macOS.
Serves a lightweight local web dashboard on http://127.0.0.1:8765
"""

import json
import platform
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

try:
    import psutil
except ImportError:
    psutil = None

PORT = 8765
_prev_disk = None
_prev_net = None
_prev_time = None


def collect_metrics():
    global _prev_disk, _prev_net, _prev_time
    now = time.time()

    if psutil is None:
        return {
            "error": "psutil not installed. Run: pip install -r requirements.txt",
            "platform": platform.platform(),
            "machine": platform.machine(),
        }

    cpu_total = psutil.cpu_percent(interval=None)
    per_core = psutil.cpu_percent(interval=None, percpu=True)
    mem = psutil.virtual_memory()
    swap = psutil.swap_memory()
    disk = psutil.disk_usage("/")

    disk_io = psutil.disk_io_counters()
    net_io = psutil.net_io_counters()
    read_bps = write_bps = down_bps = up_bps = 0.0
    if _prev_time is not None and (now - _prev_time) > 0.1:
        dt = now - _prev_time
        if _prev_disk and disk_io:
            read_bps = max(0.0, (disk_io.read_bytes - _prev_disk.read_bytes) / dt)
            write_bps = max(0.0, (disk_io.write_bytes - _prev_disk.write_bytes) / dt)
        if _prev_net and net_io:
            down_bps = max(0.0, (net_io.bytes_recv - _prev_net.bytes_recv) / dt)
            up_bps = max(0.0, (net_io.bytes_sent - _prev_net.bytes_sent) / dt)

    _prev_disk = disk_io
    _prev_net = net_io
    _prev_time = now

    battery_info = None
    batt = psutil.sensors_battery()
    if batt is not None:
        battery_info = {"percent": round(batt.percent, 1), "charging": bool(batt.power_plugged)}

    temp_c = None
    if hasattr(psutil, "sensors_temperatures"):
        try:
            temps = psutil.sensors_temperatures()
            for entries in (temps or {}).values():
                if entries:
                    temp_c = round(entries[0].current, 1)
                    break
        except Exception:
            pass

    procs = []
    for p in psutil.process_iter(["pid", "name", "cpu_percent", "memory_info"]):
        try:
            info = p.info
            rss = info["memory_info"].rss if info.get("memory_info") else 0
            procs.append({
                "pid": info["pid"],
                "name": info.get("name") or "unknown",
                "cpu": round(info.get("cpu_percent") or 0.0, 1),
                "rss_mb": round(rss / (1024 * 1024), 1),
            })
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue

    top_cpu = sorted(procs, key=lambda x: x["cpu"], reverse=True)[:8]
    top_ram = sorted(procs, key=lambda x: x["rss_mb"], reverse=True)[:8]

    swap_gb = swap.used / (1024 ** 3)
    if swap_gb >= 6.0 or mem.percent >= 92:
        doctor = {"severity": "critical", "headline": f"RAM ตึงตัวหนัก — Swap {swap_gb:.1f} GB"}
    elif cpu_total >= 85:
        doctor = {"severity": "warning", "headline": f"CPU ทำงานหนัก ({cpu_total:.1f}%)"}
    else:
        doctor = {"severity": "healthy", "headline": "สุขภาพระบบปกติ"}

    return {
        "os": f"{platform.system()} {platform.release()}",
        "machine": platform.machine(),
        "cpu_total": round(cpu_total, 1),
        "per_core": [round(c, 1) for c in per_core],
        "ram_used_gb": round(mem.used / (1024 ** 3), 2),
        "ram_total_gb": round(mem.total / (1024 ** 3), 2),
        "ram_percent": round(mem.percent, 1),
        "swap_used_gb": round(swap_gb, 2),
        "disk_free_gb": round(disk.free / (1024 ** 3), 1),
        "disk_total_gb": round(disk.total / (1024 ** 3), 1),
        "disk_read_bps": read_bps,
        "disk_write_bps": write_bps,
        "net_down_bps": down_bps,
        "net_up_bps": up_bps,
        "battery": battery_info,
        "temp_c": temp_c,
        "doctor": doctor,
        "top_cpu": top_cpu,
        "top_ram": top_ram,
    }


HTML_PAGE = """<!doctype html>
<html lang="th">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>MacMonitor Cross-Platform (Beta v0.9)</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #111318; color: #eef2f7; margin: 0; padding: 20px; }
  .wrap { max-width: 980px; margin: 0 auto; display: grid; gap: 14px; }
  .card { background: #1a1d24; border: 1px solid #2b303b; border-radius: 12px; padding: 16px; }
  .row { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 14px; }
  .badge { background: rgba(255,159,10,0.18); color: #ff9f0a; padding: 2px 8px; border-radius: 999px; font-size: 11px; font-weight: 700; }
  .big { font-size: 28px; font-weight: 700; font-variant-numeric: tabular-nums; }
  .muted { color: #9aa4b2; font-size: 12px; }
  .green { color: #34c759; } .orange { color: #ff9f0a; } .red { color: #ff453a; }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  td, th { text-align: left; padding: 6px 8px; border-bottom: 1px solid #262b35; }
</style>
</head>
<body>
<div class="wrap">
  <div class="card" style="display:flex;justify-content:space-between;align-items:center;">
    <div>
      <strong style="font-size:20px;">MacMonitor Cross-Platform</strong>
      <span class="badge">BETA v0.9</span>
      <div class="muted" id="sys">Loading...</div>
    </div>
    <div id="doctor" class="muted"></div>
  </div>
  <div class="row">
    <div class="card"><div class="muted">CPU Total</div><div class="big green" id="cpu">--%</div><div class="muted" id="cores"></div></div>
    <div class="card"><div class="muted">RAM & Swap</div><div class="big" id="ram">--%</div><div class="muted" id="swap"></div></div>
    <div class="card"><div class="muted">Disk & I/O</div><div class="big" id="disk">-- GB</div><div class="muted" id="diskio"></div></div>
    <div class="card"><div class="muted">Network / Power</div><div class="big" style="font-size:20px;" id="net">--</div><div class="muted" id="extra"></div></div>
  </div>
  <div class="card">
    <div style="font-weight:600;margin-bottom:8px;">Top Processes (CPU)</div>
    <table><thead><tr><th>Process</th><th>PID</th><th>CPU %</th><th>RAM (MB)</th></tr></thead><tbody id="procs"></tbody></table>
  </div>
</div>
<script>
const fmt = b => b >= 1048576 ? (b/1048576).toFixed(1)+' MB/s' : (b/1024).toFixed(0)+' KB/s';
async function tick() {
  const r = await fetch('/api/metrics');
  const d = await r.json();
  if (d.error) { document.getElementById('sys').textContent = d.error; return; }
  document.getElementById('sys').textContent = `${d.os} (${d.machine})`;
  document.getElementById('doctor').textContent = d.doctor.headline;
  document.getElementById('cpu').textContent = d.cpu_total + '%';
  document.getElementById('cores').textContent = d.per_core.map((v,i)=>`C${i+1}:${v}%`).join(' ');
  document.getElementById('ram').textContent = `${d.ram_percent}% (${d.ram_used_gb}/${d.ram_total_gb} GB)`;
  document.getElementById('swap').textContent = `Swap: ${d.swap_used_gb} GB`;
  document.getElementById('disk').textContent = `Free ${d.disk_free_gb} / ${d.disk_total_gb} GB`;
  document.getElementById('diskio').textContent = `R: ${fmt(d.disk_read_bps)} | W: ${fmt(d.disk_write_bps)}`;
  document.getElementById('net').textContent = `↓ ${fmt(d.net_down_bps)}  ↑ ${fmt(d.net_up_bps)}`;
  document.getElementById('extra').textContent = (d.battery ? `Battery: ${d.battery.percent}% ` : '') + (d.temp_c ? `Temp: ${d.temp_c}°C` : '');
  document.getElementById('procs').innerHTML = d.top_cpu.map(p=>`<tr><td>${p.name}</td><td>${p.pid}</td><td>${p.cpu}%</td><td>${p.rss_mb} MB</td></tr>`).join('');
}
tick(); setInterval(tick, 1500);
</script>
</body>
</html>
"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/metrics":
            payload = json.dumps(collect_metrics()).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(payload)
        else:
            body = HTML_PAGE.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(body)

    def log_message(self, format, *args):
        pass


if __name__ == "__main__":
    if psutil:
        psutil.cpu_percent(interval=None)
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print(f"MacMonitor Cross-Platform running at http://127.0.0.1:{PORT}")
    webbrowser.open(f"http://127.0.0.1:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.server_close()
