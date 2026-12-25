#!/bin/bash
# agent-leak-app의 CPU, 메모리를 일정 간격으로 기록한다. 프로세스가 사라지면 끝난다.
# 사용법: ./scripts/monitor.sh <이름> [간격(초), 기본 1]
cd "$(dirname "$0")/.." || exit 1

out=logs/$1.monitor.log
gap=${2:-1}
app=agent-leak-app
total_kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
: > "$out"

# 실행하면 부모(로더)와 자식(실제 앱) 두 개가 뜬다. 부모가 있는 쪽이 진짜라서 그걸 찾는다.
until pid=$(pgrep -x $app -P "$(pgrep -ox $app)" 2>/dev/null); do sleep 0.1; done

# 스레드별 CPU 사용 시간(ns)을 전부 더한다
cpu_ns() {
    local sum=0 ns rest f
    for f in /proc/$pid/task/*/schedstat; do
        read -r ns rest < "$f" && sum=$((sum + ns))
    done 2>/dev/null
    echo $sum
}

old_cpu=$(cpu_ns); old_time=$(date +%s%N)
while sleep "$gap"; [ -r /proc/$pid/status ]; do
    new_cpu=$(cpu_ns); new_time=$(date +%s%N)
    state=$(awk '/^State/ {s=$2} /^VmRSS/ {r=$2} /^Threads/ {t=$2} END {print s, r, t}' /proc/$pid/status 2>/dev/null)
    read -r st rss th <<< "$state"
    [ -z "$th" ] && break   # 읽는 사이에 종료됨
    awk -v ts="$(date '+%F %T.%1N')" -v p=$app -v pid="$pid" -v c=$((new_cpu - old_cpu)) -v d=$((new_time - old_time)) \
        -v rss="$rss" -v tot="$total_kb" -v th="$th" -v st="$st" \
        'BEGIN {printf "[%s] PROCESS:%s PID:%s CPU:%.1f%% MEM:%.1f%% RSS:%.1fMB THREADS:%s STATE:%s\n", ts, p, pid, c*100/d, rss*100/tot, rss/1024, th, st}' | tee -a "$out"
    old_cpu=$new_cpu; old_time=$new_time
done
echo "[$(date '+%F %T.%1N')] PROCESS:$app PID:$pid 프로세스 없음" | tee -a "$out"
