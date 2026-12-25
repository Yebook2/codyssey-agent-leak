#!/bin/bash
# 앱이 죽거나 멈추기 전에 알려 준다. 앱과 같이 켜 둔다.
# 사용법: ./scripts/watch.sh <이름> <MEMORY_LIMIT>
#
# CPU와 메모리는 0.1초마다 잰다. 평소에는 1초에 한 줄(그 사이 최댓값)만 남기고,
# 경보가 켜져 있으면 잴 때마다 남긴다.
cd "$(dirname "$0")/.." || exit 1

name=$1
limit_mb=$2
MEM_WARN=80     # MEMORY_LIMIT의 몇 %부터 알릴지
CPU_WARN=40     # Watchdog이 50%에서 끄니까 그보다 조금 앞
HANG_SEC=30     # 로그와 CPU 시간이 이만큼 안 변하면 멈춘 것으로 본다
BOOT_SEC=5      # 켜질 때 CPU를 잠깐 많이 쓴다. 이 동안은 CPU 경보를 내지 않는다

app=agent-leak-app
applog=logs/app/agent_app.log
out=logs/$name.watch.log
: > "$out"

until pid=$(pgrep -x $app -P "$(pgrep -ox $app)" 2>/dev/null); do sleep 0.1; done

say() { printf '[%(%F %T)T] %s\n' -1 "$*" | tee -a "$out"; }

# 0.1초마다 부르기 때문에 다른 명령을 띄우지 않고 bash로만 읽는다
read_usage() {
    local ns rest f pages
    cpu=0
    for f in /proc/$pid/task/*/schedstat; do
        read -r ns rest < "$f" && cpu=$((cpu + ns))
    done 2>/dev/null
    read -r rest pages rest < /proc/$pid/statm 2>/dev/null || return 1
    rss=$((pages * 4 / 1024))
    now=${EPOCHREALTIME/./}
}

mem_on=0 cpu_on=0 hang_on=0 peak=0 n=0 last_log=0 last_cpu=0
begin=$SECONDS
read_usage; old_cpu=$cpu; old_now=$now; changed=$SECONDS; cpu_seen=0

while sleep 0.1; read_usage; do
    use=$(( (cpu - old_cpu) / 10 / (now - old_now) ))
    old_cpu=$cpu; old_now=$now
    ((use > peak)) && peak=$use
    ((mem_on || cpu_on)) && say "  상세 CPU:${use}% RSS:${rss}MB"

    if ((mem_on == 0 && rss * 100 >= limit_mb * MEM_WARN)); then
        mem_on=1; say "[경보] 메모리 ${rss}MB, 한도 ${limit_mb}MB의 ${MEM_WARN}% 넘음"
    elif ((mem_on && rss * 100 < limit_mb * (MEM_WARN - 10))); then
        mem_on=0; say "[해제] 메모리 ${rss}MB"
    fi

    ((++n % 10)) && continue    # 아래는 1초에 한 번

    # CPU를 쓰는 순간이 측정 구간 두 개에 걸치면 값이 반으로 쪼개진다. 그래서 앱 로그의 Load도 같이 본다.
    load=$(tail -n 5 "$applog" 2>/dev/null | grep -oP 'Current Load: \K\d+' | tail -1)
    top=$((peak > ${load:-0} ? peak : ${load:-0}))
    ((SECONDS - begin < BOOT_SEC)) && top=0
    if ((top >= CPU_WARN)); then
        ((cpu_on)) || say "[경보] CPU ${top}%, 기준 ${CPU_WARN}% 넘음"
        cpu_on=1; cpu_seen=$SECONDS
    elif ((cpu_on && SECONDS - cpu_seen >= 5)); then
        cpu_on=0; say "[해제] CPU ${top}%"
    fi

    size=$(stat -c %s "$applog" 2>/dev/null)
    if [ "$size" != "$last_log" ] || ((cpu - last_cpu > 1000000)); then
        changed=$SECONDS; hang_on=0
    elif ((hang_on == 0 && SECONDS - changed >= HANG_SEC)); then
        hang_on=1; say "[경보] ${HANG_SEC}초 동안 로그와 CPU 시간이 그대로, PID $pid 는 살아 있음"
        say "$(./scripts/thread_dump.sh "$name")"
    fi
    last_log=$size; last_cpu=$cpu

    ((mem_on || cpu_on)) || say "CPU최대:${peak}% RSS:${rss}MB"
    peak=0
done 2>/dev/null
say "PID $pid 종료됨"
