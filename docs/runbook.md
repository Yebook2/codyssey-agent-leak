# 경보가 울렸을 때

[watch.sh](../scripts/watch.sh)가 경보를 냈거나 앱이 이상할 때 보는 문서다. 어떤 경우든 재시작은 맨 마지막에 한다. 껐다 켜면 증거가 없어진다.

## 먼저 확인

```bash
pgrep -a agent-leak-app                 # 살아 있나
tail -20 logs/app/agent_app.log         # 마지막에 뭘 하고 있었나
free -m                                 # 서버 메모리가 남아 있나
```

| 상태 | 의심할 것 |
|---|---|
| 죽었고 종료 코드 137 | 메모리. 로그에 `MemoryGuard`가 없으면 `dmesg`에서 커널 OOM Killer를 찾는다 |
| 죽었고 종료 코드 143 | 로그에 `WATCHDOG`이 있으면 CPU, 없으면 누가 kill 한 것 |
| 살아 있는데 로그가 안 늘어남 | 교착상태 |

## 메모리

경보부터 종료까지 10초쯤이라 사람이 손댈 시간은 거의 없다. 로그를 챙기고 `MEMORY_LIMIT`를 256보다 크게 해서 다시 켠다. `free -m`의 available이 새 한도보다 적으면 올리지 말고 앱을 꺼 둔다.

## CPU

`CPU_MAX_OCCUPY`를 50으로 내려서 다시 켠다. 60도 소용없었다.

## 교착상태

기다린다고 풀리지 않는다. watch.sh를 안 켜 놨으면 덤프부터 뜬다.

```bash
sudo ./scripts/thread_dump.sh 이름
./scripts/deadlock_check.sh 이름        # 1분 걸림
```

둘 다 저장됐으면 앱을 끄고 `MULTI_THREAD_ENABLE=false`로 다시 켠다.

## 끝나고

[이슈 템플릿](../.github/ISSUE_TEMPLATE/bug_report.md)에 맞춰 리포트를 쓴다. 이 문서에 없던 상황이었으면 여기에도 적는다.
