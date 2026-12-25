#!/bin/bash
# 멈춘 것처럼 보이는 agent-leak-app의 상태를 60초 간격으로 두 번 찍어서 비교한다.
# 사용법: ./scripts/deadlock_check.sh <이름>
cd "$(dirname "$0")/.." || exit 1
app=agent-leak-app
pid=$(pgrep -x $app -P "$(pgrep -ox $app)")

snap() {
    echo "##### $1 ($(date '+%F %T')) #####"
    echo "\$ ps -ef | grep $app"
    ps -ef | grep "[a]gent-leak-app$"
    echo
    echo "\$ ps -L -p $pid -o pid,tid,stat,time,pcpu,rss,wchan:20,comm"
    ps -L -p "$pid" -o pid,tid,stat,time,pcpu,rss,wchan:20,comm
    echo
    echo "\$ top -H -b -n 1 -p $pid"
    top -H -b -n 1 -p "$pid" | sed -n '1,/COMMAND/p;/agent/p'
    echo
    echo "스레드별 누적 CPU 시간(ns) / 대기 중인 시스템 콜 번호와 첫 번째 인자"
    for t in /proc/$pid/task/*; do
        echo "TID ${t##*/}  $(cut -d' ' -f1 "$t/schedstat")  $(cut -d' ' -f1,2 "$t/syscall" 2>/dev/null)"
    done
    echo
    echo "\$ stat -c '%y %s bytes' logs/app/agent_app.log"
    stat -c '%y %s bytes' logs/app/agent_app.log
    echo
}
{ snap "1차"; sleep 60; snap "2차 (60초 뒤)"; } | tee "logs/$1.check.log"
