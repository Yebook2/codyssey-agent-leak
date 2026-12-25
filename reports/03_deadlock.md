# [Bug] Deadlock - 스레드 두 개가 서로 락을 기다리며 프로세스 무응답

## 1. Description (현상 설명)

`MULTI_THREAD_ENABLE=true`로 실행하면 9초쯤 뒤에 로그가 멈춘다. 에러도 없고 프로세스도 살아 있는데 아무 일도 하지 않는다. 180초 뒤에 직접 끌 때까지 그대로였다.

- 언제: 2026-12-25 22:10:50 실행, 22:10:59부터 멈춤
- 어디서: Ubuntu 24.04, 일반 계정 `agent`
- 설정: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`
- 재현: `./scripts/run.sh deadlock_true 512 50 true 180`
- 심각도: 높음. 서비스가 완전히 멈췄고 저절로 풀리지 않는다.

OOM이나 CPU 문제는 프로세스가 죽어서 바로 티가 난다. 이건 PID가 남아 있어서 프로세스가 있는지만 보면 정상으로 보인다. 셋이 같이 터졌을 때의 순서는 [우선순위](04_followup.md#1-한꺼번에-터지면-뭐부터-볼까)에 따로 정리했다.

## 2. Evidence & Logs (증거 자료)

멈춘 뒤에 `deadlock_check.sh`로 60초 간격을 두고 두 번 확인했다. (전체: [deadlock_true.check.log](../logs/deadlock_true.check.log))

### 프로세스는 살아 있다

```
$ ps -ef | grep agent-leak-app
agent    11148 11147  0 22:10 pts/2    00:00:00 bin/agent-leak-app
agent    11152 11148  0 22:10 pts/2    00:00:00 bin/agent-leak-app
```

11152가 실제로 일하는 프로세스다. (11148은 실행만 시켜 주는 부모)

### 스레드 세 개가 전부 자고 있다

```
$ ps -L -p 11152 -o pid,tid,stat,time,pcpu,rss,wchan:20,comm
  PID   TID STAT     TIME %CPU   RSS WCHAN                COMMAND
11152 11152 SNl+ 00:00:00  0.0 18520 futex_wait           agent-leak-app
11152 11211 SNl+ 00:00:00  0.0 18520 futex_wait           agent-leak-app
11152 11212 SNl+ 00:00:00  0.0 18520 futex_wait           agent-leak-app
```

WCHAN은 스레드가 커널의 어디에서 자고 있는지 보여 준다. `futex_wait`는 락이 풀리기를 기다린다는 뜻이다.

```
$ top -H -b -n 1 -p 11152
  PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
11152 agent     30  10  171632  18520   9884 S   0.0   0.2   0:00.07 agent-lea+
11211 agent     30  10  171632  18520   9884 S   0.0   0.2   0:00.00 agent-lea+
11212 agent     30  10  171632  18520   9884 S   0.0   0.2   0:00.00 agent-lea+
```

### 60초 동안 바뀐 게 없다

| | 1차 (22:11:49) | 2차 (22:12:50) |
|---|---|---|
| 누적 CPU 시간, TID 11152 | 78,214,350ns | 78,214,350ns |
| 누적 CPU 시간, TID 11211 | 1,473,468ns | 1,473,468ns |
| 누적 CPU 시간, TID 11212 | 774,359ns | 774,359ns |
| RSS | 18,520KB | 18,520KB |
| 로그 마지막 수정 | 22:10:59 | 22:10:59 |
| 로그 크기 | 1,517바이트 | 1,517바이트 |

`top`의 0.0%는 반올림된 값일 수도 있어서 `/proc/PID/task/TID/schedstat`에 있는 누적 CPU 시간도 비교했다. 나노초까지 똑같으니 1분 동안 한 번도 실행되지 않았다.

### 마지막 로그

```
22:10:57,025 [Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
22:10:57,026 [Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
22:10:59,036 [Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
22:10:59,036 [Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
22:10:59,036 [Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
22:10:59,036 [Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

날짜와 `[INFO] [AgentWorker]`는 줄였다. 원본은 [deadlock_true.app.log](../logs/deadlock_true.app.log)에 있다.

### 스레드 덤프

로그만으로는 코드의 어디에서 멈췄는지 알 수 없어서, 같은 설정으로 한 번 더 돌리고 gdb로 스레드마다 호출 스택을 떴다. 새로 실행한 거라 PID는 9529다. 줄이 길어서 스레드마다 맨 위(#0)와 락을 잡으려는 함수(#5)만 남겼다. (전체: [watch_deadlock.stack.log](../logs/watch_deadlock.stack.log))

```
$ gdb -p 9529 -batch -ex 'thread apply all bt'

Thread 3 (LWP 9677)
#0  __futex_abstimed_wait_common64 (..., abstime=0x0, ..., expected=0, futex_word=0x2ac97830)
#5  PyThread_acquire_lock_timed ()

Thread 2 (LWP 9678)
#0  __futex_abstimed_wait_common64 (..., abstime=0x0, ..., expected=0, futex_word=0x2ac84390)
#5  PyThread_acquire_lock_timed ()

Thread 1 (LWP 9529)
#0  __futex_abstimed_wait_common64 (..., abstime=0x0, ..., expected=0, futex_word=0x7f1a40000b70)
#5  PyThread_acquire_lock_timed ()
```

아래에서 위로 읽는다. 파이썬에서 락을 잡으려고 `PyThread_acquire_lock_timed`를 불렀고, 락이 안 비어 있어서 futex까지 내려가 자고 있다.

### 실행 화면

위쪽 앱 로그는 22:10:59에서 끝났고, 아래쪽 monitor.sh는 22:12:49에도 같은 값을 찍고 있다.

![MULTI_THREAD_ENABLE=true 실행 화면](../images/deadlock_true.png)

## 3. Root Cause Analysis (원인 분석)

로그를 스레드별로 정리하면 이렇다.

| | 가진 락 | 기다리는 락 |
|---|---|---|
| Worker-Thread-1 | Shared_Memory_A | Socket_Pool_B |
| Worker-Thread-2 | Socket_Pool_B | Shared_Memory_A |

```mermaid
flowchart LR
    T1[Worker-Thread-1] -->|기다림| B[Socket_Pool_B]
    B -->|가진 쪽| T2[Worker-Thread-2]
    T2 -->|기다림| A[Shared_Memory_A]
    A -->|가진 쪽| T1
```

1번이 끝나려면 2번이 B를 놓아야 하고, 2번이 끝나려면 1번이 A를 놓아야 한다. 둘 다 자기 일이 끝나야 락을 놓으니까 영원히 안 끝난다. 식사하는 철학자들 문제에서 다들 왼쪽 포크만 집고 오른쪽 포크를 기다리는 상황과 같다.

### 스택으로 확인하기

스레드 덤프를 로그와 맞춰 보면 이렇다.

| 스레드 | 멈춘 위치 | 기다리는 주소 | 로그 |
|---|---|---|---|
| 9677 (Worker-Thread-1) | 락 획득 | 0x2ac97830 | `WAITING for [Socket_Pool_B]` |
| 9678 (Worker-Thread-2) | 락 획득 | 0x2ac84390 | `WAITING for [Shared_Memory_A]` |
| 9529 (메인) | 락 획득 | 0x7f1a40000b70 | `Waiting for worker threads to complete` |

덤프에는 스레드 이름이 안 나온다. 번호가 작은 쪽이 먼저 만들어지니까 9677을 1번으로 봤다.

여기서 두 가지를 알 수 있다. 우선 두 워커가 기다리는 주소가 다르다. 락 하나에 둘이 몰린 거라면 주소가 같아야 한다. 그리고 `abstime=0x0`은 제한 시간이 없다는 뜻이다. 몇 초 뒤에 포기하는 코드가 아니라서 누가 풀어 주지 않으면 계속 기다린다.

메인은 두 워커가 끝나기를 기다리는 중이라 같이 멈췄다.

### 교착상태의 네 가지 조건

| 조건 | 이번 경우 |
|---|---|
| 상호 배제 | A와 B는 한 번에 한 스레드만 잡는다. `Strict resource locking is enabled` |
| 점유 대기 | 하나를 쥔 채로(`Holding...`) 다른 하나를 기다린다 |
| 비선점 | 상대 락을 뺏지 못한다. 2분 50초를 기다려도 그대로였다 |
| 순환 대기 | 1번 → B → 2번 → A → 1번 |

네 개가 다 맞아야 교착상태가 되니까 하나만 깨도 풀린다. 앞의 셋은 락의 성질이라 바꾸기 어렵고, 락 잡는 순서만 맞추면 되는 순환 대기가 제일 깨기 쉽다.

## 4. Workaround & Verification (조치 및 검증)

`MULTI_THREAD_ENABLE`만 true에서 false로 바꿨다. true는 9초 만에 멈췄고 false는 180초 내내 돌아갔다.

| | Before (true) | After (false) |
|---|---|---|
| 마지막 로그 | 9초 뒤 멈춤 | 180초 내내 계속 나옴 |
| 메모리 | 18MB에서 변화 없음 | 18~518MB 사이에서 계속 변함 |
| CPU 부하 (앱 로그) | 기록 없음 | 5~50% 사이에서 계속 변함 |
| `BLOCKED` 로그 | 2줄 | 없음 |

![교착상태 Before / After](../images/graph_deadlock.png)

![MULTI_THREAD_ENABLE=false 실행 화면](../images/deadlock_false.png)

두 경우 모두 180초 뒤에 `timeout`으로 껐기 때문에 종료 코드는 똑같이 124다. 교착상태는 종료 코드로는 알 수 없고 로그와 자원 변화를 봐야 한다.

false로 해도 monitor.sh에는 스레드가 3개로 나온다. 메모리 작업과 CPU 작업이 따로 돌기 때문이다. 락 두 개를 엇갈려 잡는 작업만 빠진 것이다.

### 남은 문제

false는 문제가 되는 작업을 아예 안 돌리는 거라 동시 처리를 포기하는 셈이다. 코드를 고친다면 모든 스레드가 A를 먼저, B를 나중에 잡게 하면 된다. 그러면 순환이 생기지 않는다. 순서를 맞추기 어려우면 락에 제한 시간을 걸고, 못 잡으면 가진 락도 놓고 다시 시도하는 방법도 있다.

관제도 바꿨다. 로그와 CPU 시간이 30초 동안 그대로면 경보를 울리고 스레드 덤프를 저장한다. 위에 있는 덤프가 그렇게 저장된 것이다. 자세한 건 [우선순위와 재발 방지](04_followup.md)에 있다.
