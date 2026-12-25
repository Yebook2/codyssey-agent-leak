# agent-leak-app 장애 분석

받은 프로그램(agent-leak-app)을 일부러 장애가 나는 설정으로 돌려 보고, 왜 죽거나 멈추는지 로그와 관제 수치로 찾아본 과제다.

## 리포트

| 장애 | 증상 | 원인 | 바꾼 설정 |
|---|---|---|---|
| [메모리(OOM)](reports/01_oom.md) | 33초 만에 종료 (코드 137) | 메모리를 해제하지 않고 계속 쌓다가 MemoryGuard에 걸림 | `MEMORY_LIMIT` 256 → 512 |
| [CPU 과점유](reports/02_cpu.md) | 27~37초 만에 종료 (코드 143) | 부하가 50%를 넘어 Watchdog에 걸림 | `CPU_MAX_OCCUPY` 100 → 50 |
| [교착상태](reports/03_deadlock.md) | 프로세스는 있는데 9초 뒤부터 멈춤 | 스레드 두 개가 서로 상대가 가진 락을 기다림 | `MULTI_THREAD_ENABLE` true → false |

설정을 바꾼 뒤에는 셋 다 정해 둔 시간(3~5분) 동안 죽거나 멈추지 않았다.

같이 터지면 뭐부터 볼지, 경보는 어떻게 걸었는지는 [우선순위와 재발 방지](reports/04_followup.md)에 적었다. 경보가 울렸을 때 따라 할 순서는 [runbook](docs/runbook.md)에 있다.

## 파일

```
reports/                    리포트 3건, 우선순위와 재발 방지
docs/runbook.md             경보가 울렸을 때 할 일
scripts/run.sh              환경변수를 맞춰서 앱 실행
scripts/monitor.sh          CPU, 메모리 기록
scripts/deadlock_check.sh   멈춘 프로세스 상태를 60초 간격으로 두 번 확인
scripts/watch.sh            죽거나 멈추기 전에 경보
scripts/thread_dump.sh      멈춘 프로세스의 스레드 스택 저장
scripts/plot.py             로그로 그래프 그리기
logs/                       실행할 때마다 남긴 로그
images/                     실행 화면, 그래프
```

로그 이름은 `장애_설정값_회차`다. 예를 들어 `cpu_100_2`는 `CPU_MAX_OCCUPY=100`으로 두 번째 돌린 것이다.

- `.console.log`: 터미널에 나온 내용 전부
- `.app.log`: 앱이 직접 남긴 로그
- `.monitor.log`: monitor.sh 결과
- `.top.log`: `top -b -d 0.1` 결과 (CPU만)
- `.check.log`: deadlock_check.sh 결과
- `.watch.log`, `.stack.log`: watch.sh 경보 기록과 그때 저장된 스레드 덤프

받은 실행 파일과 키 파일은 올리지 않았다.

## 실행 방법

Ubuntu 24.04(x86_64, CPU 2개, 메모리 8GB)에서 일반 계정 `agent`로 돌렸다. root로 실행하면 부팅 검사에서 막힌다.

```bash
mkdir -p bin
cp ~/agent-leak-app-x86 bin/agent-leak-app    # 애플 실리콘은 arm64 파일
chmod +x bin/agent-leak-app
```

터미널을 두 개 열고 monitor.sh를 먼저 켠다. 앱이 뜰 때까지 기다렸다가 기록을 시작한다.

```bash
# 터미널 1
./scripts/monitor.sh oom_256        # CPU는 간격을 줄여서: ./scripts/monitor.sh cpu_100 0.1

# 터미널 2 (이름, MEMORY_LIMIT, CPU_MAX_OCCUPY, MULTI_THREAD_ENABLE, 최대 실행 시간)
./scripts/run.sh oom_256 256 50 false
./scripts/run.sh cpu_100 512 100 false
./scripts/run.sh deadlock_true 512 50 true 180
```

같은 이름으로 다시 돌리면 로그를 덮어쓴다.

monitor.sh는 기본 1초마다 한 줄씩 남기고, 두 번째 값으로 간격을 바꿀 수 있다.

```
[시각] PROCESS:이름 PID:번호 CPU:% MEM:% RSS:MB THREADS:개수 STATE:상태
```

경보를 보려면 monitor.sh 대신 watch.sh를 켠다. 두 번째 값에는 앱과 같은 MEMORY_LIMIT를 넣는다. 멈췄을 때 덤프를 뜨려면 gdb가 있어야 한다. (`sudo apt install gdb`) 우분투 기본 설정에서는 gdb를 붙이는 게 막혀 있을 수 있는데, 그때는 watch.sh를 sudo로 켠다.

```bash
./scripts/watch.sh watch_deadlock 512
```

## 돌리면서 알게 된 것

**종료 메시지가 로그 파일에 안 남는다.** 처음에 `> out.txt`로 저장했더니 `SELF-TERMINATED`와 `WATCHDOG` 줄만 빠져 있었다. 출력을 파일로 보내면 버퍼에 모았다가 쓰는데, 그 전에 프로세스가 죽어서 사라진 것으로 보인다. `script` 명령으로 터미널처럼 돌리니 끝까지 남았다.

**프로세스가 두 개 뜬다.** `ps`로 보면 agent-leak-app이 부모와 자식으로 두 개 있다. 부모는 메모리를 2MB쯤 쓰면서 기다리기만 하고, 실제로 일하는 건 자식이다. 부모를 재면 아무 변화가 없어서 monitor.sh는 자식 PID를 찾아서 잰다.

**CPU는 1초 간격으로 재면 안 보인다.** 이 앱은 3초에 한 번, 0.1초 정도만 몰아서 CPU를 쓴다. 1초 평균을 내면 5% 안팎이라 평범해 보인다. 그래서 CPU만 0.1초 간격으로 쟀다.
