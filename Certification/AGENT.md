# 인증평가 진행 절차와 파일 설명 (에이전트용)

이 문서는 이 저장소를 받은 에이전트(또는 처음 진행하는 사람)가 **인프라 생성부터 결과 보관까지** 그대로 따라 할 수 있도록 쓴 상세 문서다.
[`README.md`](README.md)는 사람이 읽는 짧은 요약이고, 자세한 내용은 모두 이 문서에 둔다.

- 1~2장: 평가가 무엇이고 어떤 파일이 있는지
- 3~10장: 실행 절차 (순서대로)
- 11~13장: 파일별 사용법, 결과 폴더와 설정 항목, 기준이 되는 실행 기록
- 14장: 문제 대응

## 0. 먼저 읽을 것: 지켜야 할 규칙

1. **설정과 코드를 임의로 고치지 않는다.** 고쳐도 되는 것은 로컬 `config.json`의 `s3_bucket`(사람에게 받은 값)과 `nodes`(노드 IP)뿐이며, 노드 IP는 `IaC/fill_config.py`로만 채운다. 데이터셋, 합격 기준, 스크립트를 바꿔야 할 것 같으면 멈추고 사람에게 묻는다.
2. **비밀 값을 출력하지 않는다.** `IaC/terraform.tfvars`에는 HuggingFace 토큰이 들어 있다. 파일 내용을 화면이나 로그에 찍지 않고, 다른 곳에 복사하지 않는다.
3. **비용이 드는 작업은 사람의 승인을 받는다.** 용량 예약 생성, `terraform apply`(시간당 약 $28), 가용 영역(AZ) 변경, `terraform destroy`가 해당한다.
4. **밖으로 내보내는 작업은 사람이 지시할 때만 한다.** git 커밋과 push, S3 업로드가 해당한다. 인증평가 관련 변경은 `ShuntServe-Certification` 브랜치에서만 하고 `main`은 건드리지 않는다.
5. **오래 걸리는 작업은 head 노드의 `tmux` 안에서 실행한다.** SSH 연결이 끊겨도 작업이 계속되게 하기 위해서다.
6. **완료 여부는 종료 코드 파일이나 로그로 확인한다.** `pgrep -f "<스크립트 이름>"` 같은 방식은 확인하는 명령 자신의 명령줄에도 걸려서, 끝난 작업을 계속 "실행 중"으로 잘못 판단할 수 있다.
7. **노드의 프로세스를 직접 죽이지 않는다.** 서빙 프로세스 정리는 벤치마크 스크립트가 시작과 끝에 스스로 한다.
8. **클러스터를 지우기 전에 결과를 가져왔는지 확인한다.** 결과는 head 노드에만 있고, `terraform destroy`를 하면 사라진다(8장).

## 1. 평가 개요

같은 GPU 클러스터(= 같은 예산)를 두 가지 방식으로 서빙했을 때의 처리량을 비교한다.

| 구성 | 설명 |
|---|---|
| 기준 구성 (vLLM) | GPU 종류별로 묶어 동종 GPU 파이프라인을 만들고 레이어를 균등하게 나눈다 |
| 이기종 GPU 구성 (ShuntServe) | ShuntServe 옵티마이저가 서로 다른 GPU 종류를 한 파이프라인에 섞어 배치한다 |

**합격 기준:** 이기종 GPU 구성의 처리량이 기준 구성보다 50% 이상 높다.

| 항목 | 내용 |
|---|---|
| 모델 | Llama-3.1-70B-Instruct |
| 클러스터 | g6.12xlarge×2 (L4 8장), g5.12xlarge×2 (A10G 8장), g6e.xlarge×4 (L40S 4장). 워커 8대, GPU 20장. 여기에 head(m5.xlarge) 1대 |
| 데이터셋 | Azure LLM Inference Conversation Trace 2023. 입력 2048 토큰 초과 요청을 뺀 뒤 처음 3분 구간(727개 요청) |
| 측정 방식 | 모든 요청을 한 번에 제출하고, 완료 요청 수 ÷ 전체 소요 시간으로 처리량(req/s)을 계산 |

두 구성은 같은 8대, 같은 모델, 같은 요청을 쓰고 서빙 구성만 다르다.
요청 분배는 두 구성 모두 GlobalServer의 기존 방식 그대로다. 파이프라인마다 처리 중인 요청 수를 옵티마이저가 계산한 최대 배치 크기까지만 받고, 자리가 있는 파이프라인 중에서는 예측 처리량에 비례한 확률로 고른다.

## 2. 폴더와 파일 한눈에

"위치" 열은 그 파일을 어디서 실행하는지다. 로컬은 내 컴퓨터, head는 클러스터의 head 노드다.

| 파일 | 위치 | 역할 |
|---|---|---|
| `config.json.example` | | 설정 양식. 버킷 이름과 노드 IP가 비어 있다 |
| `config.json` | 로컬에서 만들고 head로 보냄 | 실제 설정. git에 올라가지 않는다 |
| `IaC/*.tf`, `IaC/terraform.tfvars` | 로컬 | 클러스터를 만드는 Terraform 구성과 그 변수 |
| `IaC/reserve_capacity.sh` | 로컬 | GPU 용량 예약 |
| `IaC/fill_config.py` | 로컬 | 노드 IP를 `config.json`에 기록 |
| `prepare/setup_ray.sh` | head | Ray 클러스터 구성 |
| `prepare/warmup.sh` | head | 워밍업 |
| `1_check_environment.sh` ~ `5_report.sh` | head | 평가의 다섯 단계 |
| `run_all.sh` | head | 다섯 단계를 순서대로 |
| `records/fetch.sh` | 로컬 | head의 실행 결과를 `records/`로 가져오기 |
| `records/fetch_s3.sh` | 로컬 | S3에 보관한 실행을 `records/`로 가져오기 |
| `show_1_environment.sh` ~ `show_5_report.sh`, `show_all.sh` | 로컬 또는 head | 끝난 실행이 각 단계에서 화면에 출력한 내용을 다시 보기 |
| `show_result.sh` | 로컬 또는 head | 끝난 실행의 결과 표를 측정값으로 다시 계산해 보기 |
| `scripts/` | | 위 스크립트들이 부르는 파이썬 코드와 공용 셸 함수 |
| `dataset/` | | 평가 데이터셋과 그것을 만든 스크립트 |
| `records/<실행 시각>/` | | 가져온 실행 결과. git에는 올리지 않고 S3에 보관한다 |
| `results/` | head | 실행 결과가 처음 기록되는 곳. git에 올라가지 않는다 |

각 파일의 자세한 사용법은 11장에 있다.

## 3. 준비물 확인 (로컬)

| 항목 | 확인 방법 |
|---|---|
| 이 저장소 | 저장소 루트에 `.git`이 있음 (스크립트가 `.git` 위치로 루트를 찾는다) |
| Terraform 1.5 이상, AWS CLI | `terraform version`, `aws --version` |
| AWS 프로필 | `IaC/terraform.tfvars`의 `awscli_profile`로 `aws sts get-caller-identity`가 성공 |
| `IaC/terraform.tfvars` | 없으면 `terraform.tfvars.sample`을 복사해 사람에게 값을 받아 채운다. `ami_id`는 ShuntServe가 설치된 AMI여야 한다 |
| `config.json` | 없으면 `config.json.example`을 복사해 만들고, `s3_bucket` 값을 사람에게 받아 적는다. 노드 IP는 5장에서 채운다 |
| head 노드 SSH 키 | head 노드에 `ubuntu` 계정으로 키 인증 접속이 가능한 개인 키 |
| S3의 모델 가중치 | `aws s3 ls s3://<config.json의 s3_bucket>/raw/meta-llama/Llama-3.1-70B-Instruct/` 아래에 `TP1/`, `TP4/`, `config.json`이 있음 |
| G 계열 온디맨드 vCPU 한도 | 대상 리전에서 208 이상 (48×4 + 4×4). `aws service-quotas get-service-quota --service-code ec2 --quota-code L-DB2E81BA` |

이 문서의 명령은 아래 두 가지를 쓴다. 처음 접속할 때의 host fingerprint 질문을 건너뛰고, 키 인증이 안 되면 묻지 않고 실패한다.
`on_head`는 head에서 명령을 실행하는 함수이고, `SSH`는 rsync의 `-e`에 넘기는 문자열이다.
문자열 변수를 `$SSH ...`처럼 명령으로 쓰면 zsh에서는 공백에서 나뉘지 않아 실행되지 않으므로, head에 직접 명령을 보낼 때는 항상 `on_head`를 쓴다.
`HEAD`(head의 주소)는 5장에서 정한다.

```bash
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes"
on_head() { ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes "ubuntu@$HEAD" "$@"; }
```

## 4. 인프라 생성 (로컬, 승인 필요)

GPU 용량이 빠듯해서 바로 `terraform apply`를 하면 일부만 뜬 채로 나머지를 몇 시간씩 기다리며 요금만 낼 수 있다.
그래서 먼저 구하기 어려운 g6.12xlarge×2, g5.12xlarge×2의 용량을 한 AZ에 예약하고, 예약이 잡힌 AZ로 인프라를 만든다.

**용량에 대해 알아 둘 것**

- 온디맨드 가용성을 미리 알아보는 방법은 없다. Spot Placement Score는 spot 기준이라 쓰지 않는다.
- 2026년 11~12월 us-west-2에서는 g6.12xlarge 2대가 동시에 비는 일이 매우 드물었다. 예약 스크립트를 며칠씩 돌려 두어야 잡혔다. 그 실패는 용량 부족(`InsufficientInstanceCapacity`)이었고 한도나 권한 문제가 아니었다.
- 다른 리전으로 옮기려면 그 리전의 G 계열 한도가 208 이상이어야 하고, AMI 복사, 키 페어, 모델 가중치 버킷이 그 리전에 필요하다.

### 4-1. 용량 예약 (승인 필요)

```bash
cd Certification/IaC
./reserve_capacity.sh --dry-run                               # 권한과 파라미터만 확인. 예약하지 않으며 무료
caffeinate -i ./reserve_capacity.sh 2>&1 | tee reserve.log    # 사람의 승인 후 실행. 성공할 때까지 반복한다
```

`caffeinate -i`는 Mac이 잠들어 스크립트가 멈추는 것을 막는다. 스크립트는 다음 순서로 동작한다.

1. us-west-2a, b, c를 차례로 돌며 AZ마다 g6.12xlarge×2를 예약해 본다. 안 잡히면 다음 AZ로 넘어간다. 실패한 시도는 무료다.
2. g6.12xlarge가 잡히면 같은 AZ에서 g5.12xlarge×2를 예약해 본다. 용량이 없으면 10초 간격으로 모두 3번 시도하고, 그래도 안 되면 g6.12xlarge 예약을 취소한 뒤 다음 AZ로 넘어간다.
3. 둘 다 잡히면 그 예약은 유지한 채, 같은 AZ에서 g6e.xlarge×4가 잡힐 때까지 10초 간격으로 계속 시도한다. **이때부터 요금이 나간다**(g6.12xlarge와 g5.12xlarge 예약, 시간당 약 $20.5). 이 시점에 데스크톱 알림이 한 번 뜬다.
4. g6e.xlarge까지 잡히면 예약된 AZ와 다음 할 일을 출력하고 끝난다. 알림이 한 번 더 뜬다.

- 세 AZ가 모두 실패하면 60초 뒤 다시 돈다.
- 용량 부족이 아닌 오류(권한, 한도 등)가 나면 그 AZ에서 잡은 예약을 취소하고 멈춘다.
- **Ctrl-C로 멈추면 그때 작업 중이던 AZ의 예약이 전부 취소된다.** 3번 단계에서 멈추면 어렵게 잡은 g6.12xlarge와 g5.12xlarge를 잃는다.
- 이미 이 스크립트의 활성 예약이 있으면 시작하지 않는다. `--list`로 확인한 뒤 사람에게 묻는다.
- 예약은 잡힌 순간부터 취소할 때까지 온디맨드 요금이 나간다. 그 안에서 인스턴스가 돌면 이중으로 과금되지는 않는다.

### 4-2. 인프라 생성 (승인 필요)

g6.12xlarge와 g5.12xlarge가 잡혔으면(위 3번 단계에 들어갔으면) **예약 스크립트는 그대로 둔 채 다른 터미널에서** 바로 진행한다. g6e.xlarge는 예약을 기다리지 않아도 된다. terraform이 직접 띄우고, 용량이 없으면 재시도한다.

apply 전에 두 가지를 확인한다. 파일 내용은 출력하지 않는다(토큰이 들어 있다).

```bash
grep '^availability_zone' terraform.tfvars        # 예약이 잡힌 AZ와 같아야 한다. 다르면 이 한 줄만 고친다 (승인 필요)
sed -n '/instance_type_count/,/^}/p' variables.tf # g6.12xlarge = 2, g5.12xlarge = 2, g6e.xlarge = 4 여야 한다
```

```bash
terraform init
terraform plan            # 인스턴스 9개가 추가 대상인지 확인
terraform apply           # 사람의 승인 후 실행
```

워커는 같은 종류, 같은 AZ의 예약에 자동으로 들어간다. head(m5.xlarge)는 예약하지 않는다.

**성공 기준:** head 1대와 워커 8대(g6.12xlarge 2, g5.12xlarge 2, g6e.xlarge 4)가 모두 만들어진다.
`terraform state list | grep aws_instance`가 9줄이어야 한다.

### 4-3. 예약 취소

워커 8대가 모두 running이 되면 예약을 취소한다. 돌고 있는 인스턴스는 그대로 돌고 예약만 없어진다.
`terraform destroy`는 예약을 지우지 않으므로, 남겨 두면 인스턴스를 지운 뒤에도 요금이 계속 나간다.

```bash
./reserve_capacity.sh --list         # AvailableInstanceCount가 0이면 예약한 만큼 인스턴스가 그 안에서 돌고 있는 것
./reserve_capacity.sh --cancel       # 예약 스크립트가 아직 돌고 있으면 먼저 Ctrl-C로 멈춘다
./reserve_capacity.sh --list         # "No active reservations made by this script."가 나와야 한다
```

**apply 중 `InsufficientInstanceCapacity`가 나는 경우:**
- `terraform.tfvars`의 AZ가 예약된 AZ와 같은지, `--list`에서 예약이 active인지 확인한다. 예약 없이 apply했다면 4-1부터 한다.
- 이미 뜬 인스턴스는 그대로 두고 사람에게 알린다. AZ를 바꾸면 이미 뜬 인스턴스도 다시 만들어지므로 사람이 결정한다.

## 5. 설정과 코드를 head 노드로 보내기 (로컬)

```bash
cd Certification/IaC
python3 fill_config.py                                   # 워커 private IP를 ../config.json에 기록
HEAD=$(terraform output -raw head_instance_public_ip)
cd ../..                                                 # 저장소 루트
```

`config.json`의 `s3_bucket`이 비어 있지 않은지 확인한다. 비어 있으면 환경 확인과 벤치마크가 S3를 읽지 못한다.

AMI 안의 코드는 AMI를 만든 시점의 것이고 `config.json`도 없거나 오래된 것이다. 로컬의 `Certification/` 폴더를 rsync로 head에 맞춘다.
인프라 파일(`IaC/`, HuggingFace 토큰 포함), 결과 폴더(`results/`), 보관 기록(`records/`)은 보내지 않으며, head에 있는 이 폴더들은 건드리지 않는다.
`--delete` 때문에 그 밖에 **head에만 있는 파일은 지워진다**. head의 `Certification/` 아래에는 `results/` 말고 직접 파일을 만들어 두지 않는다.

```bash
EXCL=(--exclude 'IaC/' --exclude 'results/' --exclude 'records/' --exclude '__pycache__/' --exclude '.DS_Store')

# 먼저 무엇이 바뀌고 지워지는지 확인한다 (아무것도 바꾸지 않음)
rsync -az --delete --dry-run --itemize-changes "${EXCL[@]}" -e "$SSH" Certification/ ubuntu@$HEAD:~/ShuntServe/Certification/

# 지워질 항목(*deleting)이 예상 밖이면 멈추고 사람에게 묻는다. 괜찮으면 실제로 맞춘다
rsync -az --delete "${EXCL[@]}" -e "$SSH" Certification/ ubuntu@$HEAD:~/ShuntServe/Certification/
```

head에 rsync가 없다는 오류가 나면 `on_head 'sudo apt-get install -y rsync'`로 설치한 뒤 다시 실행한다.

**성공 기준:** 내용 비교(`-c`) 기준의 dry run이 아무것도 출력하지 않는다.

```bash
rsync -azc --delete --dry-run --itemize-changes "${EXCL[@]}" -e "$SSH" Certification/ ubuntu@$HEAD:~/ShuntServe/Certification/
```

로컬에서 `Certification/`의 파일을 고쳤다면 다시 실행한다. AMI를 다시 만들 필요는 없다.
이후 6~7장은 모두 head 노드에서 실행한다. 워커 노드에는 아무것도 보내지 않으며, 워커는 AMI에 든 코드를 그대로 쓴다.

## 6. 사전 준비 (head, 평가 전에 반드시)

### 6-1. Ray 클러스터 구성

```bash
on_head 'cd ~/ShuntServe/Certification && ./prepare/setup_ray.sh'
```

**성공 기준:** 마지막 줄이 `Ray cluster is ready: head + 8 workers, 20 GPUs.`이다.
SSH가 안 되는 노드가 있으면 노드별 이유가 출력되고 중단된다. 노드가 부팅 중이면 몇 분 뒤 다시 실행한다.

### 6-2. 워밍업 (약 11분)

새로 띄운 노드는 디스크의 소프트웨어와 모델을 처음 읽을 때 느리다. 평가 전에 두 구성을 한 번씩 띄워 평가 데이터셋의 처음 30초 구간(52개 요청)을 처리해 둔다.
시간의 대부분은 요청 처리가 아니라 파이프라인을 띄우는 데(가중치를 S3에서 GPU로 올리는 데) 든다.

```bash
on_head 'rm -f ~/warmup.exit; tmux new-session -d -s warmup \
  "cd ~/ShuntServe/Certification && ./prepare/warmup.sh; echo \$? > ~/warmup.exit"'
```

진행 확인과 완료 확인:

```bash
on_head 'cat ~/warmup.exit 2>/dev/null || echo running; \
  tail -c 2000 ~/ShuntServe/Certification/results/prepare/logs/warmup_*.log | tr "\r" "\n" | tail -5'
```

**성공 기준:** `~/warmup.exit`의 값이 `0`이고, 두 구성 모두 `Completed requests : 52 / 52`가 찍힌다.
워밍업 결과는 `results/prepare/`에 남으며 평가에는 쓰지 않는다. 중간에 멈췄으면 그냥 다시 실행한다.

## 7. 평가 실행 (head)

평가자가 화면을 보며 진행할 때는 head에 접속해 단계별 스크립트를 터미널에서 하나씩 실행한다.

```bash
cd ~/ShuntServe/Certification
./1_check_environment.sh      # 환경 확인
./2_optimize.sh               # 모델 배치 계산
./3_benchmark_vllm.sh         # 기준 구성 측정
./4_benchmark_shuntserve.sh   # 이기종 GPU 구성 측정
./5_report.sh                 # 두 구성 비교
```

에이전트가 대신 진행할 때는 `tmux`에서 한 번에 실행한다.

```bash
on_head 'rm -f ~/cert.exit; tmux new-session -d -s cert \
  "cd ~/ShuntServe/Certification && ./run_all.sh; echo \$? > ~/cert.exit"'
```

진행 확인 (10분 정도 간격):

```bash
on_head 'cat ~/cert.exit 2>/dev/null || echo running; \
  ls ~/ShuntServe/Certification/results/latest/logs/; \
  tail -c 2000 $(ls -t ~/ShuntServe/Certification/results/latest/logs/*.log | head -1) | tr "\r" "\n" | tail -5'
```

`~/cert.exit`의 값: `0`은 정상 완료, `1`은 어떤 단계가 실패, `2`는 결과가 유효하지 않음(한쪽 측정에서 일부 요청이 완료되지 않음)이다.
합격 여부는 화면에 출력하지 않는다. `results/latest/report.json`의 `verdict`와 `improvement_pct`로 확인한다.

- 1단계를 실행할 때마다 새 결과 폴더가 만들어지고, 2~5단계는 가장 최근 결과 폴더에 이어서 기록한다.
- 어떤 단계가 실패하면 원인을 고친 뒤 **그 단계부터** 다시 실행한다. 1단계를 다시 실행하면 새 폴더가 생기므로 2단계부터 다시 해야 한다.
- 3, 4단계는 시작할 때 노드에 남아 있는 서빙 프로세스를 정리하므로 그냥 다시 실행하면 된다.
- 3, 4단계에서 파이프라인을 기다리는 동안 30초마다 경과 시간과 가장 최근 노드 로그 한 줄이 출력된다.

### 단계별 기대 결과

소요 시간은 2026-12-23 실행에서 잰 값이다.

| 단계 | 정상일 때 | 소요 |
|---|---|---|
| 1. 환경 확인 | `Model: meta-llama/Llama-3.1-70B-Instruct`, `Weights : 141.1 GB`, `Cluster : 8 nodes, 20 GPUs, 3 GPU types`, 마지막 줄 `Environment check passed.` | 1분 이내 |
| 2. 배치 계산 | 아래 "배치 확인" 표와 일치 | 약 1분 |
| 3. 기준 구성 측정 | `Completed requests : 727 / 727` | 약 22분 (파이프라인 준비 약 2분 30초 + 측정 약 20분) |
| 4. 이기종 GPU 구성 측정 | `Completed requests : 727 / 727` | 약 12분 (파이프라인 준비 약 2분 + 측정 약 10분) |
| 5. 리포트 | `Throughput ratio`와 `Throughput improvement`가 출력됨 | 즉시 |

### 배치 확인 (2단계 결과)

배치는 결정적으로 계산되므로 매번 같아야 한다. 다르면 클러스터 구성이나 코드가 달라진 것이니 진행을 멈추고 사람에게 알린다.

| 구성 | 파이프라인 | 레이어 분할 | 최대 배치 | 예측 처리량 |
|---|---|---|---|---|
| 기준 (vLLM) | g6.12xlarge × 2 | 40, 40 | 30 | 0.437 req/s |
| 기준 (vLLM) | g5.12xlarge × 2 | 40, 40 | 30 | 0.340 req/s |
| 기준 (vLLM) | g6e.xlarge × 4 | 20, 20, 20, 20 | 11 | 0.215 req/s |
| 이기종 (ShuntServe) | g6.12xlarge × 2 → g6e.xlarge × 4 | 14, 14, 13, 13, 13, 13 | 244 | 1.995 req/s |
| 이기종 (ShuntServe) | g5.12xlarge × 2 | 40, 40 | 30 | 0.340 req/s |

## 8. 결과 회수와 보관 (로컬)

결과는 head에만 있다. **`terraform destroy` 전에 반드시 가져온다.**

### 8-1. 평가 실행 폴더

```bash
cd Certification
./records/fetch.sh $HEAD          # head의 가장 최근 실행을 records/<실행 시각>/으로 가져온다
./show_result.sh                  # 가져온 결과로 결과 표가 다시 나오는지 확인
```

`fetch.sh`는 실행 폴더를 통째로 가져온다. 측정값과 요청별 기록뿐 아니라 각 단계의 화면 출력, GlobalServer와 Cluster 로그, 모든 노드의 추론 엔진과 TensorStore 로그가 들어 있다. 노드 로그는 실행 중에 head로 바로 기록되므로 워커에서 따로 모을 필요가 없다.

### 8-2. 실행 폴더 밖의 기록 (선택)

워밍업 폴더, GlobalServer 기본 로그, 각 노드의 Ray 로그는 실행 폴더 밖에 있다. 남기려면 `records/<실행 시각>_extra/`에 따로 모은다.

```bash
RUN=$(on_head 'basename $(readlink -f ~/ShuntServe/Certification/results/latest)')
X=records/${RUN}_extra; mkdir -p "$X"
on_head 'bash -s' <<'EOF' | tar -xzf - -C "$X"
set -e
T=$(mktemp -d /tmp/extra_logs.XXXXXX); cd "$T"
mkdir -p warmup head_default_logs ray_logs
cp -r ~/ShuntServe/Certification/results/prepare warmup/
cp ~/ShuntServe/GlobalServer/logs/GlobalServer.log ~/ShuntServe/GlobalServer/logs/Cluster.log head_default_logs/
tar -czf ray_logs/head.tgz -C /tmp/ray/session_latest logs 2>/dev/null
for ip in $(python3 -c 'import json; print(" ".join(i for v in json.load(open("/home/ubuntu/ShuntServe/Certification/config.json"))["nodes"].values() for i in v))'); do
  ssh -n -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes "$ip" \
    'tar -czf - -C /tmp/ray/session_latest logs 2>/dev/null' > "ray_logs/worker_$ip.tgz"
done
tar -czf - .
EOF
```

`head_default_logs/GlobalServer.log`에는 AMI를 만들 때 들어 있던 예전 기록이 앞에 섞여 있다. 이번 실행분은 실행 폴더의 `logs/<구성>/`에도 따로 있다.

클러스터 구성도 기록해 둔다. 인스턴스를 지우면 다시 조회하기 어렵다. `<접두어>`는 `terraform.tfvars`의 `prefix`다.

```bash
aws ec2 describe-instances --filters "Name=tag:Name,Values=<접두어>*" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].{id:InstanceId,type:InstanceType,az:Placement.AvailabilityZone,launched:LaunchTime,private_ip:PrivateIpAddress,ami:ImageId}' \
  --output json > "$X/cluster_instances.json"
```

### 8-3. 가져온 것 확인

head의 파일과 로컬 사본이 같은지 파일 수로 확인한다. 하나라도 다르면 지우지 않고 다시 가져온다.

```bash
on_head "find ~/ShuntServe/Certification/results/$RUN -type f | wc -l"
find records/$RUN -type f | wc -l
```

### 8-4. S3에 보관 (사람이 지시할 때)

```bash
aws s3 sync records/$RUN s3://shuntserve-certification-swstarlab/$RUN/ --exclude '.DS_Store'
aws s3 sync records/${RUN}_extra s3://shuntserve-certification-swstarlab/${RUN}_extra/ --exclude '.DS_Store'
```

- AWS 프로필은 `IaC/terraform.tfvars`의 `awscli_profile`과 같은 것을 쓴다(`AWS_PROFILE=<프로필>`). 버킷은 비공개다.
- `records/` 아래의 실행 폴더는 gitignore 대상이다(`/records/*/`). 기록은 S3에만 보관하고, 필요할 때 `records/fetch_s3.sh`로 받는다. `records/`의 스크립트와 README는 git에 있다.
- 올리기 전에 토큰이나 키가 들어가지 않았는지 확인한다. 기록에는 모델 가중치 버킷 이름과 내부 IP가 들어 있다.
- 실행 폴더 안의 `config.json` 사본은 실행 폴더와 함께 S3에 올라간다. 로컬 설정 `config.json`과 `IaC/terraform.tfvars`는 어디에도 올리지 않는다.

사람에게는 다음을 보고한다: 결과 폴더 이름, 두 구성의 처리량과 완료 요청 수, 처리량 비율과 향상율, 목표(50% 이상) 충족 여부(`report.json`의 `verdict`), 그리고 중간에 다시 실행한 단계가 있었다면 그 이유.

## 9. 정리 (승인 필요)

평가가 끝나도 클러스터는 사람이 지시하기 전까지 그대로 둔다. 다시 측정해야 할 수 있기 때문이다. 결과를 가져온 것을 확인하고(8장) 사람이 승인하면 다음을 실행한다.

```bash
on_head 'cd ~/ShuntServe/Certification && ./prepare/setup_ray.sh --stop'
cd Certification/IaC && terraform destroy
./reserve_capacity.sh --cancel       # 4-3에서 취소하지 못한 예약이 남아 있으면 취소
./reserve_capacity.sh --list         # "No active reservations made by this script."가 나와야 한다
```

클러스터와 별개로 모델 가중치 S3 버킷과 AMI 스냅샷은 지우기 전까지 요금이 조금씩 나간다. 이것은 사람이 따로 결정한다.

## 10. 끝난 실행의 출력 다시 보기 (로컬 또는 head)

`show_*` 스크립트는 끝난 실행이 각 단계에서 화면에 출력한 내용을 그대로 다시 보여 준다. 이름과 순서는 평가의 다섯 단계와 같다.
**로컬에 있는 데이터만 읽는다.** 클러스터도 네트워크도 쓰지 않고, 단계를 다시 실행하지도 않는다.

```bash
./show_1_environment.sh            # 1단계(환경 확인)의 출력
./show_2_optimize.sh               # 2단계의 출력
./show_3_benchmark_vllm.sh         # 3단계의 출력
./show_4_benchmark_shuntserve.sh   # 4단계의 출력
./show_5_report.sh                 # 5단계의 출력

./show_all.sh                      # 위 다섯 개를 순서대로
./show_result.sh                   # 측정값으로 결과 표를 다시 계산해 출력
```

- 읽는 곳은 `records/`(가져온 실행)와 `results/`(head에서 방금 끝낸 실행)다. head에서 평가를 마친 직후에도, 로컬에서 가져온 기록으로도 같은 명령을 쓴다.
- 실행을 지정하지 않으면 두 폴더에서 이름(실행 시각)이 가장 늦은 실행을 쓴다. `./show_all.sh 20261223_161828`처럼 이름을 주거나 실행 폴더의 경로를 줄 수 있다.
- 머리말에는 단계 이름, 스크립트를 실행한 시각, 읽은 실행 폴더(`run directory`)가 나온다. 그 아래는 당시 출력 그대로다.
- `show_5_report.sh`는 당시 5단계의 출력을 그대로 보여 주고, `show_result.sh`는 측정값으로 결과 표를 다시 계산한다. 숫자는 같아야 한다.

로컬에 실행이 없으면 먼저 가져온다.

```bash
./records/fetch_s3.sh --list       # S3에 있는 실행 목록
./records/fetch_s3.sh              # S3의 가장 최근 실행을 records/로
./records/fetch_s3.sh 20261223_161828
```

## 11. 파일별 사용법

### 설정

**`config.json.example` / `config.json`**
- `config.json.example`은 git에 있는 양식이다. `cp config.json.example config.json`으로 복사해 쓴다.
- `config.json`은 `Certification/.gitignore`의 `/config.json`으로 무시된다.
- 사람이 적는 값은 `s3_bucket` 하나다. 모델 가중치가 들어 있는 버킷의 이름이며, 양식의 `_s3_bucket`이 그 설명과 예시다(`_`로 시작하는 항목은 설명일 뿐 읽지 않는다). `nodes`의 IP는 `IaC/fill_config.py`가 채운다. 나머지는 바꾸지 않는다. 항목의 의미는 12장에 있다.
- `config.json`이 없을 때: `fill_config.py`는 양식에서 새로 만들고, `reserve_capacity.sh`는 양식에서 대수만 읽고, 평가 스크립트는 복사하라는 안내를 내고 멈춘다.
- 환경 변수 `CERT_CONFIG`로 다른 설정 파일을 가리킬 수 있다(작은 클러스터로 시험할 때).

### 인프라 (`IaC/`, 로컬)

**`provider.tf`, `network.tf`, `iam.tf`, `instances.tf`, `outputs.tf`, `variables.tf`**
- VPC(`192.168.0.0/16`, public subnet 1개), 보안 그룹(SSH 22번은 외부 허용, 클러스터 내부는 전부 허용), S3 읽기 전용 instance profile, head 1대와 워커 8대를 만든다. 모두 온디맨드이고 같은 AZ에 둔다.
- `variables.tf`의 `instance_type_count`가 워커 구성이다(g6.12xlarge 2, g5.12xlarge 2, g6e.xlarge 4). `config.json`의 `nodes`와 대수가 같아야 한다.
- 출력: `head_instance_public_ip`, `head_instance_private_ip`, `instance_public_ips`, `instance_private_ips`, `nodes`(종류별 워커 private IP).

**`terraform.tfvars` / `terraform.tfvars.sample`**
- `terraform.tfvars`는 gitignore 대상이며 HuggingFace 토큰이 들어 있다. 내용을 출력하지 않는다.
- 항목: `prefix`(자원 이름 접두어), `awscli_profile`, `ami_id`(ShuntServe가 `/home/ubuntu/ShuntServe`에 설치된 AMI), `key_name`, `hf_token`, `region`, `availability_zone`.
- `hf_token`은 인스턴스 user data로 들어가 모든 노드의 `HF_TOKEN` 환경 변수가 된다.

**`reserve_capacity.sh`** (동작은 4-1 참고)

| 명령 | 내용 |
|---|---|
| `./reserve_capacity.sh` | us-west-2a, b, c를 돌며 성공할 때까지 시도 |
| `./reserve_capacity.sh us-west-2b us-west-2c` | 지정한 AZ만, 그 순서로 |
| `./reserve_capacity.sh --once` | AZ를 한 바퀴만 |
| `./reserve_capacity.sh --dry-run` | 권한과 파라미터만 확인. 용량은 확인하지 않고 아무것도 예약하지 않는다 |
| `./reserve_capacity.sh --list` | 이 스크립트가 만든 활성 예약을 보여 준다 |
| `./reserve_capacity.sh --cancel` | 이 스크립트가 만든 예약을 모두 취소한다 |
| `./reserve_capacity.sh --test-notify` | 알림을 한 번 띄워 본다 |

| 환경 변수 | 기본값 | 의미 |
|---|---|---|
| `INTERVAL` | 60 | 세 AZ를 한 바퀴 돈 뒤 다음 바퀴까지 기다리는 초 |
| `HOLD_TRIES`, `HOLD_WAIT` | 3, 10 | 앞 종류가 잡힌 상태에서 다음 종류를 시도하는 횟수와 간격(초) |
| `LATER_TYPES` | `g6e.xlarge` | 앞 종류가 다 잡힌 뒤 같은 AZ에서 잡힐 때까지 시도할 종류. 빈 값이면 모든 종류를 "전부 아니면 취소"로 처리 |
| `FILL_INTERVAL` | 10 | `LATER_TYPES`를 다시 시도하는 간격(초) |
| `NOTIFY` | 1 | 0이면 데스크톱 알림을 끈다 |

- 대수는 `config.json`의 `nodes`에서, AWS 프로필과 리전과 접두어는 `terraform.tfvars`에서 읽는다.
- 예약에는 `ShuntCertReservation=<prefix>` 태그가 붙고, `--list`와 `--cancel`은 이 태그로 찾는다.
- 콘솔에서 실패한 예약은 `Failed`로만 보인다. 이유는 CloudTrail의 `CreateCapacityReservation` 이벤트에 있다.

**`fill_config.py`**
- `python3 fill_config.py`. `terraform output`의 워커 private IP를 `../config.json`의 `nodes`에 기록한다. 어느 폴더에서 실행해도 된다.
- `config.json`의 대수와 terraform의 대수가 다르면 고치지 않고 멈춘다.

### 사전 준비 (`prepare/`, head)

**`setup_ray.sh`**

| 명령 | 내용 |
|---|---|
| `./prepare/setup_ray.sh` | 모든 워커에 SSH가 되는지 확인하고, head에서 Ray를 켜고, 워커를 Ray 클러스터에 붙인다. 이미 붙은 노드는 건드리지 않으므로 다시 실행해도 된다 |
| `./prepare/setup_ray.sh --restart` | 모든 노드의 Ray를 내린 뒤 처음부터 다시 구성 |
| `./prepare/setup_ray.sh --stop` | 모든 노드의 Ray를 내린다 |

**`warmup.sh`**
- `./prepare/warmup.sh`. 배치를 계산하고, 기준 구성과 이기종 구성을 각각 한 번 띄워 `warmup.end_time_s`(30초) 구간의 요청 52개를 처리한 뒤 내린다.
- 출력은 `results/prepare/`에 남고 평가 결과에는 쓰이지 않는다.

### 평가 단계 (head)

| 스크립트 | 하는 일 | 주요 출력 |
|---|---|---|
| `1_check_environment.sh` | **새 결과 폴더를 만든다.** 인스턴스 종류, GPU 수, 노드 수, 모델과 가중치 크기를 출력한다. 노드 접속, 실제 인스턴스 종류와 GPU 수, S3의 가중치, 토큰, Ray 상태는 내부에서 점검하고 문제가 있을 때만 출력한다 | `config.json` 사본, `logs/1_check_environment.log` |
| `2_optimize.sh` | 두 구성의 모델 배치를 계산한다. GPU도 노드 IP도 필요 없고 `config.json`의 대수만 쓴다 | `placement/predicted_{vllm,shuntserve}.json` |
| `3_benchmark_vllm.sh` | 기준 구성으로 파이프라인을 띄우고 727개 요청을 한 번에 넣어 처리량을 잰다 | `measured/offline_vllm.json`, `Trace/offline_vllm_*.csv`, `logs/vllm/` |
| `4_benchmark_shuntserve.sh` | 이기종 GPU 구성으로 같은 측정을 한다 | `measured/offline_shuntserve.json`, `Trace/offline_shuntserve_*.csv`, `logs/shuntserve/` |
| `5_report.sh` | 두 측정을 비교해 처리량 비율과 향상율을 출력한다. 종료 코드 2는 결과가 유효하지 않다는 뜻이다 | `report.md`, `report.json` |
| `run_all.sh` | 위 다섯 개를 순서대로 실행하고 실패한 단계에서 멈춘다 | |

각 단계의 화면 출력은 `logs/<단계 이름>.log`에도 저장된다.

### 기록과 다시 보기

**`records/fetch.sh`** (로컬)
- `./records/fetch.sh <head 주소> [실행 이름]`. head의 `results/<실행 이름>/`을 `records/<실행 이름>/`으로 가져온다. 이름을 안 주면 head의 가장 최근 실행이다.
- 같은 이름의 폴더가 이미 있으면 덮어쓰지 않고 멈춘다. `prepare`를 이름으로 주면 워밍업 폴더를 가져온다.

**`records/fetch_s3.sh`** (로컬)
- `./records/fetch_s3.sh [실행 이름]`, `./records/fetch_s3.sh --list`. S3의 실행을 `records/<실행 이름>/`으로 받는다. 이름을 안 주면 S3의 가장 최근 실행이다.
- 이미 있는 파일 중 크기가 같은 것은 다시 받지 않으므로 여러 번 실행해도 된다.
- `_extra` 폴더는 이름을 줘야 받는다(`./records/fetch_s3.sh 20261223_161828_extra`).
- AWS 프로필은 `AWS_PROFILE`이 있으면 그것을, 없으면 `IaC/terraform.tfvars`의 `awscli_profile`을 쓴다. 버킷은 환경 변수 `RECORDS_S3`로 바꿀 수 있다.

**`show_1_environment.sh` ~ `show_5_report.sh`, `show_all.sh`, `show_result.sh`** (로컬 또는 head)
- 인자는 모두 같다: 없음(가장 최근 실행), 실행 이름, 또는 실행 폴더 경로. 사용법은 10장에 있다.
- `show_N`은 그 실행의 `logs/<단계 이름>.log`를 그대로 출력한다. 그 단계의 로그가 없는 실행이면 없다고 알리고 종료 코드 2로 끝난다.

### 내부 코드 (`scripts/`)

직접 실행할 일은 거의 없다. 위 셸 스크립트가 부른다.

| 파일 | 내용 |
|---|---|
| `lib.sh` | 셸 스크립트 공용 함수. 결과 폴더 만들기와 찾기, 단계 머리말 출력, 화면 출력을 로그로 저장, `show_*`용 실행 폴더 찾기. `PYTHON` 환경 변수로 파이썬을 바꿀 수 있다 |
| `common.py` | 설정 읽기, 노드 목록과 SSH 실행, 결과 폴더 경로, 파이프라인 단계에 노드 IP 배정 |
| `check_environment.py` | 1단계 |
| `optimize.py` | 2단계. `--system {vllm,shuntserve,all}`. 논문 실험의 옵티마이저 코드를 옮긴 것이며 클러스터 구성을 `config.json`에서 읽는 점만 다르다 |
| `benchmark.py` | 3, 4단계와 워밍업. `--system {vllm,shuntserve}`, `--warmup`, `--dry-run`. `--dry-run`은 아무것도 띄우지 않고 어느 노드가 어느 단계에 배정되는지만 보여 준다 |
| `report.py` | 5단계. `--print-only`는 파일을 쓰지 않고 출력만 한다(`show_result.sh`가 쓴다) |
| `setup_ray.py` | Ray 클러스터 구성 |

### 데이터셋 (`dataset/`)

- `azure_conv_2023_input2048_first180s.csv`: 평가에 쓰는 3분 구간(727개 요청). `config.json`의 `workload.dataset`이 가리킨다.
- `azure_conv_2023_input2048_first300s.csv`: 같은 trace의 5분 구간. 지금은 쓰지 않는다.
- `build_dataset.py`: 원본 trace(`ArtifactEvaluation/Datasets/AzureLLMInferenceTrace_conv.csv`)에서 위 두 파일을 다시 만든다. `python3 dataset/build_dataset.py`. 평가 중에는 실행하지 않는다.
- 열은 `TIMESTAMP, ContextTokens, GeneratedTokens` 세 개다.

## 12. 결과 폴더와 설정 항목

### 결과 폴더

head에서는 `results/<1단계 실행 시각>/`에 기록되고 `results/latest`가 가장 최근 폴더를 가리킨다. 가져온 뒤에는 같은 구조로 `records/<실행 시각>/`에 있다.

```
<실행 시각>/
├── config.json                    그 실행을 시작할 때의 설정 사본
├── report.md                      최종 결과 (평가 조건, 서빙 구성, 측정값, 처리량 비율과 향상율)
├── report.json                    같은 내용의 수치 데이터 (verdict, improvement_pct, throughput_ratio 등)
├── placement/predicted_*.json     옵티마이저가 계산한 파이프라인 구성
├── measured/offline_*.json        처리량과 지연 시간 측정값
├── Trace/offline_*.csv            요청별 기록 (도착, 완료, 토큰 수, 지연 시간)
└── logs/
    ├── 1_check_environment.log ... 5_report.log   각 단계의 화면 출력
    └── {vllm,shuntserve}/         GlobalServer.log, Cluster.log, benchmark.log
        └── remote/                각 노드의 추론 엔진(apiserver_*) 로그와 TensorStore(tensorstore_*) 로그
```

`<실행 시각>_extra/`는 8-2에서 모은 기록이다: `warmup/prepare/`(워밍업 결과), `head_default_logs/`, `ray_logs/`(노드별 압축 파일), `cluster_instances.json`(인스턴스 ID, 종류, AZ, 시작 시각).

### `config.json` 항목

| 항목 | 의미 |
|---|---|
| `model_name` | 모델 이름 |
| `s3_bucket` | 모델 가중치가 있는 S3 버킷. 기록을 보관하는 버킷과는 다른 것이다 |
| `_s3_bucket` | 위 항목의 설명과 예시. 코드는 읽지 않는다 |
| `nodes` | 인스턴스 종류별 노드 private IP 목록. 옵티마이저와 벤치마크가 모두 이 목록을 클러스터로 쓴다 |
| `workload.dataset` | 평가 데이터셋 경로 |
| `workload.window_s` | 데이터셋이 trace의 처음 몇 초 구간인지. 리포트 문구에 쓰인다 |
| `workload.expected_*_len` | 옵티마이저가 가정하는 평균 입출력 길이 (763, 232) |
| `warmup.end_time_s` | 워밍업이 쓰는 구간. 평가 데이터셋의 처음 몇 초까지 쓸지 |
| `target_improvement_pct` | 합격 기준 (처리량 향상율, %) |

## 13. 기준이 되는 실행 기록

전체 규모로 끝까지 실행한 기록은 `20261223_161828` 하나다(us-west-2c). S3에 보관되어 있고 `./records/fetch_s3.sh 20261223_161828`로 받는다.

| 구성 | 파이프라인 수 | 완료 요청 | 소요 시간 | 처리량 |
|---|---|---|---|---|
| 기준 (vLLM) | 3 | 727 / 727 | 1179.8초 | 0.616 req/s |
| 이기종 (ShuntServe) | 2 | 727 / 727 | 607.6초 | 1.196 req/s |

처리량 비율 1.942배, 향상율 94.2%, `verdict`는 `PASS`다. 예측값은 0.993 req/s와 2.336 req/s였다.

- 기준 구성에서 파이프라인별 처리 건수는 316 / 303 / 108건으로 최대 배치 30 : 30 : 11의 비율과 거의 같았다.
- 요청을 한꺼번에 넣는 방식이라 마지막에 남은 긴 요청들이 전체 시간을 늘린다. 기준 구성은 95%가 끝난 뒤 남은 5%에 207초가 더 걸렸다.
- 기준 구성의 세 파이프라인 모두에서 KV 캐시 부족으로 일부 요청이 밀려났다가 다시 계산됐다는 경고가 있었다. 오류는 아니다.
- 인프라 생성부터 정리까지 약 1시간 34분이 걸렸고 요금은 약 $43였다.

다시 실행한 결과가 이 기록과 크게 다르면 사람에게 알린다.

## 14. 문제 대응

| 증상 | 원인 | 대응 |
|---|---|---|
| `terraform apply`에서 `InsufficientInstanceCapacity` | 해당 AZ에 그 인스턴스 용량이 없음 | 4-1의 용량 예약을 먼저 하고, 예약된 AZ로 apply한다 (4장) |
| apply가 일부 종류만 만들고 끝남 | `variables.tf`의 `instance_type_count`가 2 / 2 / 4가 아님 | 값을 고치고 다시 apply한다. 이미 뜬 인스턴스는 그대로 둔다 (4-2) |
| 예약 스크립트가 시작하지 않음 | 이 스크립트의 활성 예약이 이미 있음 | `--list`로 확인하고 사람에게 묻는다 |
| `config.json not found` | 로컬 설정 파일이 없음 | `config.json.example`을 복사하고 `s3_bucket`을 적는다 (3장) |
| `fill_config.py`에서 `Cluster shape mismatch` | `config.json`의 대수와 terraform의 대수가 다름 | 두 쪽을 2 / 2 / 4로 맞춘다 |
| `setup_ray.sh`에서 `no response` | 인스턴스가 아직 부팅 중이거나 꺼져 있음 | 몇 분 뒤 다시 실행. 계속되면 EC2 콘솔에서 상태 확인 |
| `setup_ray.sh`에서 `key authentication failed` | head의 SSH 키가 워커에서 받아들여지지 않음 | 워커가 같은 AMI로 떴는지 확인. 다르면 사람에게 알림 |
| 1단계에서 `cannot read s3://...` | 워커가 S3를 못 읽음 | `config.json`의 `s3_bucket`이 맞는지, 인스턴스에 IAM instance profile이 붙었는지 확인 |
| 1단계에서 `HF_TOKEN not set` | 노드에 토큰이 없음 | `terraform.tfvars`의 `hf_token`이 비어 있지 않은지 확인. 사람에게 알림 |
| 파이프라인 준비가 30분 넘게 진행 없음 | 원격 프로세스 오류 | `results/latest/logs/<구성>/remote/`의 로그 끝부분을 확인해 사람에게 보고. 같은 단계를 다시 실행 |
| 리포트에 `WARNING: this result is not valid` | 한쪽 측정에서 일부 요청이 완료되지 않음 | 해당 측정 단계(3 또는 4)와 5단계를 다시 실행 |
| 1단계를 다시 실행했음 | 새 결과 폴더가 생김 | 정상. 이후 단계는 새 폴더에 기록되므로 2단계부터 다시 진행 |
| `show_*`에서 `No run found` 또는 `Run not found` | 로컬에 그 실행이 없음 | `./records/fetch_s3.sh [실행 이름]` 또는 `./records/fetch.sh <head 주소>`로 가져온다 |
| `fetch_s3.sh`에서 실행을 찾지 못함 | 이름이 틀렸거나 S3에 접속할 수 없음 | `--list`로 이름을 확인하고, `AWS_PROFILE`과 자격 증명을 확인한다 |
| `git push`가 403으로 거부됨 | 원격 저장소에 쓰기 권한이 없음 | 사람에게 알린다. 저장소 관리자가 계정에 쓰기 권한을 줘야 한다 |
