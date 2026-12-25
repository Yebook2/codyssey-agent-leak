#!/bin/bash
# 멈춘 agent-leak-app의 스레드별 스택을 남긴다. (sudo apt install gdb 필요)
# gdb가 붙어 있는 동안 앱이 잠깐 멈추지만 끝나면 원래대로 돌아간다.
# 우분투 기본 설정에서는 남의 프로세스에 gdb를 붙이지 못하게 막혀 있어서 sudo로 돌려야 할 수 있다.
# 사용법: ./scripts/thread_dump.sh <이름>
cd "$(dirname "$0")/.." || exit 1
app=agent-leak-app
pid=$(pgrep -x $app -P "$(pgrep -ox $app)")

{
    echo "# $(date '+%F %T') PID $pid"
    gdb -p "$pid" -batch -ex 'set width 0' -ex 'thread apply all bt' 2>/dev/null | grep -E '^(Thread|#)'
} > "logs/$1.stack.log"
if grep -q "^Thread" "logs/$1.stack.log"; then
    echo "스레드 덤프 저장: logs/$1.stack.log"
else
    echo "스레드 덤프 실패: gdb가 있는지 확인하고 sudo로 다시 실행"
    exit 1
fi
