# [Bug] CPU Latency - CPU 부하가 50%를 넘으면 Watchdog이 프로세스를 종료

## 1. Description (현상 설명)

`CPU_MAX_OCCUPY=100`으로 실행하면 CPU 부하가 5%에서 계속 오르다가 50%를 넘는 순간 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`가 나오고 종료된다. 세 번 돌려서 37초, 27초, 31초 만에 죽었다. 부하가 오르는 폭이 매번 달라서 시간도 조금씩 다르다.

- 언제: 2026-12-25 22:06~22:08
- 어디서: Ubuntu 24.04, 일반 계정 `agent`
- 설정: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`
- 재현: `./scripts/run.sh cpu_100_2 512 100 false`
- 심각도: 중간. 죽기 전까지는 일을 하고, 설정만 내리면 바로 막을 수 있다.

아래 증거는 두 번째 실행(cpu_100_2)이다.

## 2. Evidence & Logs (증거 자료)

### 관제 로그

0.1초 간격으로 재고 5% 이상인 줄만 뽑았다. (전체: [cpu_100_2.monitor.log](../logs/cpu_100_2.monitor.log))

```
[2026-12-25 22:06:54.7] PROCESS:agent-leak-app PID:886 CPU:6.0% MEM:0.2% RSS:18.2MB THREADS:1 STATE:S
[2026-12-25 22:07:00.9] PROCESS:agent-leak-app PID:886 CPU:8.9% MEM:0.2% RSS:18.2MB THREADS:1 STATE:S
[2026-12-25 22:07:07.2] PROCESS:agent-leak-app PID:886 CPU:22.8% MEM:0.2% RSS:18.2MB THREADS:1 STATE:S
[2026-12-25 22:07:16.5] PROCESS:agent-leak-app PID:886 CPU:39.0% MEM:0.2% RSS:18.2MB THREADS:1 STATE:S
[2026-12-25 22:07:19.6] PROCESS:agent-leak-app PID:886 CPU:45.3% MEM:0.2% RSS:18.2MB THREADS:1 STATE:S
[2026-12-25 22:07:19.7] PROCESS:agent-leak-app PID:886 프로세스 없음
```

메모리는 18.2MB 그대로다. 앞의 OOM과는 다른 문제다.

### top

`top -b -d 0.1`에서도 같은 프로세스가 50%까지 올랐다.

- `-b`: 화면 대신 글자로 출력해서 파일에 저장할 수 있다
- `-d 0.1`: 0.1초마다 잰다. 기본값은 3초다
- `-p PID`: 이 프로세스만 본다

아홉 번째 칸이 %CPU고, 코어 하나를 다 쓰면 100%다.

```
  886 agent     30  10   24168  18640   9884 S  30.0   0.2   0:00.13 agent-lea+
  886 agent     30  10   24168  18640   9884 S  40.0   0.2   0:00.17 agent-lea+
  886 agent     30  10   24168  18640   9884 S  40.0   0.2   0:00.21 agent-lea+
  886 agent     30  10   24168  18640   9884 S  50.0   0.2   0:00.26 agent-lea+
```

### 실행 로그

```
2026-12-25 22:07:13,336 [INFO] [CpuWorker] Current Load: 34.53%
2026-12-25 22:07:16,448 [INFO] [CpuWorker] Current Load: 42.98%
2026-12-25 22:07:19,560 [INFO] [CpuWorker] Current Load: 50.96%
2026-12-25 22:07:19,661 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.96000000000001%).

>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<

Terminated
[run.sh] cpu_100_2 종료코드=143 실행시간=27초
```

### 실행 화면

![CPU_MAX_OCCUPY=100 실행 화면](../images/cpu_100.png)

### 앱 로그와 비교

| 시각 | 앱 로그 | monitor.sh |
|---|---|---|
| 22:07:00 | 9.43% | 8.9% |
| 22:07:07 | 25.07% | 22.8% |
| 22:07:10 | 29.88% | 26.4% |
| 22:07:16 | 42.98% | 39.0% |
| 22:07:19 | 50.96% | 45.3% |

앱이 적은 값과 밖에서 잰 값이 같이 오른다. monitor.sh가 조금 낮은 건 재는 구간이 0.1초보다 살짝 길어서 쉬는 시간이 섞이기 때문이다. 22:07:13처럼 CPU를 쓰는 도중에 구간이 나뉘면 14.2%와 16.9%로 쪼개져 찍히기도 한다.

## 3. Root Cause Analysis (원인 분석)

### 에러로 죽은 게 아니라 보호 장치가 끈 것이다

종료 코드 143은 128 + 15로 SIGTERM이다. 잘못된 메모리를 건드려서 죽었다면 139(SIGSEGV)가 나왔을 것이다. 로그도 `CPU Threshold Violated` 다음에 `WATCHDOG`이 나오고 `Terminated`로 끝난다.

### Watchdog 기준은 50%로 보인다

`CPU_MAX_OCCUPY=100`이면 100%까지 괜찮을 것 같은데, 종료될 때 부하는 이랬다.

| 실행 | PID | CPU_MAX_OCCUPY | 마지막 부하 두 번 | 종료 코드 | 실행 시간 |
|---|---|---|---|---|---|
| cpu_100_1 | 30445 | 100 | 41.61% → 50.79% | 143 | 37초 |
| cpu_100_2 | 886 | 100 | 42.98% → 50.96% | 143 | 27초 |
| cpu_100_3 | 3012 | 100 | 49.55% → 52.51% | 143 | 31초 |
| cpu_60 | 5368 | 60 | 49.85% → 57.56% | 143 | 56초 |

네 번 다 50%를 처음 넘은 순간 죽었다. 60으로 준 경우도 60%가 되기 전에 죽었다. `CPU_MAX_OCCUPY`는 앱이 부하를 어디까지 올릴지 정하는 값이고, Watchdog은 따로 50%를 보는 것 같다. 켤 때 `Recommend Under 50%`라고 나오는 것도 그래서인 듯하다.

### CPU를 혼자 오래 쓰면 생기는 일

CPU 코어 하나는 한순간에 한 가지 일만 한다. 커널이 짧게 번갈아 실행해 줘서 동시에 도는 것처럼 보인다. 계산만 계속하는 프로세스가 끼면 나머지는 차례를 기다리는 시간이 길어지고, 쓰는 사람은 느려졌다고 느낀다.

다만 이번 실행에서 서버가 실제로 느려지지는 않았다. 이 앱은 3초에 한 번 0.1초 정도만 CPU를 쓰고 우선순위도 낮춰(nice 10) 놓았다. 서버가 느려지기 전에 Watchdog이 먼저 끈 경우다.

## 4. Workaround & Verification (조치 및 검증)

`CPU_MAX_OCCUPY`만 100에서 50으로 내렸다.

| | Before | After |
|---|---|---|
| CPU_MAX_OCCUPY | 100 | 50 |
| 실행 시간 | 27~37초 | 180초 동안 안 죽음 (직접 종료) |
| 종료 코드 | 143 (SIGTERM) | 124 (`timeout`으로 끔) |
| 부하 최댓값 (앱 로그) | 50.79~52.51% | 50.00% |
| 한도에 닿았을 때 | Watchdog이 종료 | 5%까지 내렸다가 다시 올림 (3번) |

![CPU Before / After](../images/graph_cpu.png)

50에서는 부하가 딱 50.00%에서 멈추고 스스로 내려간다. 그래서 50%를 넘지 않아 Watchdog에 안 걸린다. `Peak reached`가 180초 동안 세 번 나왔다.

![CPU_MAX_OCCUPY=50 실행 화면](../images/cpu_50.png)

### 남은 문제

부하를 올리는 작업은 그대로라 50%까지 갔다가 내려오기를 계속 반복한다. 무거운 계산을 작게 나누거나 별도 프로세스로 빼는 게 맞다.

설정에 100까지 넣을 수 있는데 50만 넘어도 죽는 것도 헷갈린다. 50을 넘게 넣으면 경고만 하지 말고 아예 실행을 막는 게 낫겠다.

40%에서 경보가 울리게 해 봤더니 죽기 3~9초 전에 알 수 있었다. ([경보와 샘플링](04_followup.md#2-경보와-샘플링))
