#!/bin/bash
# 사용법: ./scripts/run.sh <이름> <MEMORY_LIMIT> <CPU_MAX_OCCUPY> <MULTI_THREAD_ENABLE> [최대 실행 시간(초)]
# 예시:   ./scripts/run.sh oom_256 256 50 false
cd "$(dirname "$0")/.." || exit 1

name=$1
export MEMORY_LIMIT=$2 CPU_MAX_OCCUPY=$3 MULTI_THREAD_ENABLE=$4
limit=${5:-0}   # 0이면 시간 제한 없음

export AGENT_HOME=$PWD
export AGENT_PORT=15034
export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files
export AGENT_KEY_PATH=$AGENT_HOME/api_keys
export AGENT_LOG_DIR=$AGENT_HOME/logs/app
mkdir -p "$AGENT_UPLOAD_DIR" "$AGENT_KEY_PATH" "$AGENT_LOG_DIR"
[ -f "$AGENT_KEY_PATH/secret.key" ] || printf agent_api_key_test > "$AGENT_KEY_PATH/secret.key"

# 그냥 파일로 넘기면(>) 종료 직전 메시지가 버퍼에 남은 채 사라진다.
# script로 터미널에서 돌리는 것처럼 만들어야 SELF-TERMINATED, WATCHDOG 줄까지 남는다.
start=$(date +%s)
script -qefc "timeout --foreground $limit bin/agent-leak-app" "logs/$name.console.log"
code=$?
echo "[run.sh] $name 종료코드=$code 실행시간=$(( $(date +%s) - start ))초" | tee -a "logs/$name.console.log"
