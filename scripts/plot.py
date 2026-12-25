"""logs/에 있는 관제 로그로 Before/After 그래프를 그린다. (python3 scripts/plot.py)"""
import re
from datetime import datetime
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent.parent
LOGS, IMAGES = ROOT / "logs", ROOT / "images"
RED, BLUE = "#c0392b", "#2c6fbb"
plt.rcParams.update({"font.family": ["Noto Sans CJK KR", "Malgun Gothic", "AppleGothic"],
                     "axes.unicode_minus": False, "axes.grid": True, "grid.alpha": 0.3,
                     "axes.spines.top": False, "axes.spines.right": False})


def seconds(times):
    return [(t - times[0]).total_seconds() for t in times]


def monitor(name, field):
    """monitor.sh 로그에서 (경과 시간, 값) 목록을 꺼낸다."""
    rows = re.findall(rf"\[(.+?)\].*? {field}:([\d.]+)", (LOGS / f"{name}.monitor.log").read_text())
    times = [datetime.strptime(t, "%Y-%m-%d %H:%M:%S.%f") for t, _ in rows]
    return seconds(times), [float(v) for _, v in rows]


def app_load(name):
    """앱 로그의 Current Load"""
    rows = re.findall(r"^(\S+ \S+) .*Current Load: ([\d.]+)%", (LOGS / f"{name}.app.log").read_text(), re.M)
    times = [datetime.strptime(t, "%Y-%m-%d %H:%M:%S,%f") for t, _ in rows]
    return seconds(times), [float(v) for _, v in rows]


def finish(ax, title, ylabel, filename):
    ax.set_title(title, pad=30)
    ax.set(xlabel="경과 시간(초)", ylabel=ylabel)
    ax.set_ylim(bottom=0)
    ax.legend(frameon=False, loc="lower center", bbox_to_anchor=(0.5, 1.0), ncol=2)
    ax.figure.tight_layout()
    ax.figure.savefig(IMAGES / filename, dpi=120)


fig, ax = plt.subplots(figsize=(9, 4))
x, y = monitor("oom_512", "RSS")
ax.plot(x, y, color=BLUE, label="After: MEMORY_LIMIT=512")
x, y = monitor("oom_256_1", "RSS")
ax.plot(x, y, color=RED, label="Before: MEMORY_LIMIT=256")
ax.plot(x[-1], y[-1], "x", color=RED, ms=10, mew=2.5)
ax.annotate("강제 종료", (x[-1], y[-1]), xytext=(8, -14), textcoords="offset points", color=RED)
finish(ax, "agent-leak-app 물리 메모리(RSS)", "RSS(MB)", "graph_oom.png")

fig, ax = plt.subplots(figsize=(9, 4))
x, y = app_load("cpu_50")
ax.plot(x, y, "o-", ms=3, color=BLUE, label="After: CPU_MAX_OCCUPY=50")
x, y = app_load("cpu_100_2")
ax.plot(x, y, "o-", ms=3, color=RED, label="Before: CPU_MAX_OCCUPY=100")
ax.plot(x[-1], y[-1], "x", color=RED, ms=10, mew=2.5)
ax.annotate("Watchdog 종료", (x[-1], y[-1]), xytext=(8, 4), textcoords="offset points", color=RED)
finish(ax, "앱 로그의 CPU Current Load", "Load(%)", "graph_cpu.png")

fig, ax = plt.subplots(figsize=(9, 4))
x, y = monitor("deadlock_false", "RSS")
ax.plot(x, y, color=BLUE, label="After: MULTI_THREAD_ENABLE=false")
x, y = monitor("deadlock_true", "RSS")
ax.plot(x, y, color=RED, label="Before: MULTI_THREAD_ENABLE=true (멈춤)")
finish(ax, "agent-leak-app 물리 메모리(RSS)", "RSS(MB)", "graph_deadlock.png")
