# [Bug] OOM - 실행 33초 만에 메모리 한도를 넘어 강제 종료

## 1. Description (현상 설명)

`MEMORY_LIMIT=256`으로 실행하면 33초 뒤에 `SELF-TERMINATED`가 나오면서 프로세스가 죽는다. 세 번 돌렸는데 세 번 다 33초였다.

- 언제: 2026-12-25 22:08~22:10
- 어디서: Ubuntu 24.04, 일반 계정 `agent`
- 설정: `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`
- 재현: `./scripts/run.sh oom_256_1 256 50 false`
- 심각도: 높음. 다시 켜도 33초마다 또 죽고, 한도가 없었다면 서버 메모리까지 다 썼을 것이다.

## 2. Evidence & Logs (증거 자료)

### 관제 로그

메모리만 계속 오르고 CPU는 거의 0%다. 3초마다 25MB씩 늘고, 한 번도 줄지 않는다. (전체: [oom_256_1.monitor.log](../logs/oom_256_1.monitor.log))

```
[2026-12-25 22:08:59.8] PROCESS:agent-leak-app PID:9595 CPU:0.0% MEM:0.2% RSS:18.0MB THREADS:1 STATE:S
[2026-12-25 22:09:03.8] PROCESS:agent-leak-app PID:9595 CPU:1.1% MEM:0.8% RSS:68.0MB THREADS:1 STATE:S
[2026-12-25 22:09:19.0] PROCESS:agent-leak-app PID:9595 CPU:0.9% MEM:2.4% RSS:193.0MB THREADS:1 STATE:S
[2026-12-25 22:09:25.1] PROCESS:agent-leak-app PID:9595 CPU:1.8% MEM:3.0% RSS:243.0MB THREADS:1 STATE:S
[2026-12-25 22:09:30.1] PROCESS:agent-leak-app PID:9595 CPU:0.0% MEM:3.3% RSS:268.0MB THREADS:1 STATE:S
[2026-12-25 22:09:31.2] PROCESS:agent-leak-app PID:9595 프로세스 없음
```

정리하면 1초에 8MB 정도, 1분이면 약 500MB다. 이 속도면 8GB 서버도 15분쯤이면 꽉 찬다.

| 지난 시간 | RSS | 처음보다 |
|---|---|---|
| 0초 | 18MB | |
| 4초 | 68MB | +50MB |
| 19초 | 193MB | +175MB |
| 30초 | 268MB | +250MB |
| 31초 | 종료 | |

RSS는 프로세스가 실제로 차지한 물리 메모리다. 앱 로그의 Heap보다 18MB 정도 큰데, 앱이 막 켜졌을 때 이미 18MB를 쓰고 있어서 그렇다.

### 실행 로그

```
2026-12-25 22:09:28,049 [INFO] [MemoryWorker] Current Heap: 250MB
2026-12-25 22:09:31,076 [INFO] [MemoryWorker] Current Heap: 275MB
2026-12-25 22:09:31,077 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-12-25 22:09:31,077 [CRITICAL] [MemoryGuard] Self-terminating process 9595 to prevent system instability.

>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<

Killed
[run.sh] oom_256_1 종료코드=137 실행시간=33초
```

### 실행 화면

위쪽이 앱, 아래쪽이 monitor.sh다.

![MEMORY_LIMIT=256 실행 화면](../images/oom_256.png)

## 3. Root Cause Analysis (원인 분석)

### 왜 계속 늘어나나

`MemoryWorker`가 3초마다 힙을 25MB씩 늘리는데 줄어드는 구간이 없다. 쓰고 나서 안 돌려주는 메모리 누수다. 256MB는 언젠가 넘을 수밖에 없고, 실제로 11번째에 275MB가 되면서 걸렸다.

### 누가 죽였나

종료 코드 137은 128 + 9라서 SIGKILL로 죽었다는 뜻이다. 리눅스 커널의 OOM Killer가 죽여도 똑같이 137이라 이것만으로는 모른다. 찾아보니 앱이 스스로 끈 게 맞았다. 근거는 세 가지다.

1. 죽기 직전에 `MemoryGuard`가 자기 PID(9595)를 종료하겠다고 로그를 남겼다.
2. 그때 메모리 사용률이 3.3%였다. 8GB 서버라 커널이 나설 만큼 부족하지 않았다.
3. `dmesg | grep -iE "oom|killed process"`에 아무것도 안 나왔다. 커널이 죽였다면 기록이 남는다.

### 그냥 두면 서버 전체 문제가 된다

프로세스마다 가상 메모리를 따로 갖지만 물리 메모리는 서버 전체가 나눠 쓴다. 한 프로세스가 계속 가져가면 남은 메모리가 줄고, 스왑이 있으면 디스크를 오가느라 다른 프로그램까지 느려진다. 그래도 모자라면 커널이 프로세스를 골라 죽이는데, 꼭 범인을 고른다는 보장이 없어서 엉뚱하게 DB가 죽을 수도 있다. MemoryGuard는 그렇게 되기 전에 앱이 먼저 끝내게 하는 장치다.

## 4. Workaround & Verification (조치 및 검증)

`MEMORY_LIMIT`만 256에서 512로 올리고 나머지는 그대로 뒀다.

| | Before | After |
|---|---|---|
| MEMORY_LIMIT | 256 | 512 |
| 나머지 설정 | CPU 50, 멀티스레드 false | 같음 |
| 실행 시간 | 33초 (3번 모두) | 300초 동안 안 죽음 (직접 종료) |
| 종료 코드 | 137 (SIGKILL) | 124 (`timeout`으로 끔) |
| RSS 최댓값 | 268.0MB | 518.3MB |
| 한도에 닿았을 때 | 강제 종료 | 캐시를 비우고 계속 실행 (4번) |

![메모리 Before / After](../images/graph_oom.png)

512MB에서는 한도에 닿아도 죽지 않고 메모리를 비웠다.

```
2026-12-25 22:24:11,328 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-12-25 22:24:11,344 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

![MEMORY_LIMIT=512 실행 화면](../images/oom_512.png)

### 다른 값도 돌려 봤다

| MEMORY_LIMIT | 결과 |
|---|---|
| 100 | 11초 만에 종료 |
| 256 | 33초 만에 종료 |
| 300 | 180초 동안 안 죽음, 캐시 비우기 4번 |
| 512 | 300초 동안 안 죽음, 캐시 비우기 4번 |

100과 256을 보면 한도가 클수록 늦게 죽는다. 그런데 300은 44MB만 늘렸는데 아예 안 죽었다. 앱이 `Recommend Over 256MB`라고 안내하는 것까지 보면, 256MB를 넘게 줘야 한도에 닿았을 때 메모리를 비우는 동작이 켜지는 것 같다.

### 남은 문제

한도를 올린 건 임시 조치다. 그래프를 보면 두 선의 기울기가 같다. 설정을 바꿔도 쌓이는 속도는 그대로다. 제대로 고치려면 코드에서 다 쓴 데이터를 바로 지우거나, 캐시라면 최대 크기를 정해 오래된 것부터 버려야 한다.

죽고 나서 아는 것도 문제라 한도의 80%에서 경보가 울리게 만들어 봤다. 세 번 돌렸더니 죽기 9~10초 전에 울렸다. ([경보와 샘플링](04_followup.md#2-경보와-샘플링))
