이기종 GPU 클러스터에서 최적의 병렬화 전략 및 GPU 분배를 최적화하는 ShuntServe 와 동종 Serving System 인 vLLM의 균등 병렬화를 비교합니다.

사용 클러스터는 아래와 같습니다.
- AWS g5.12xlarge (A10Gx4) 2대
- AWS g6.12xlarge (L4x4) 2대
- AWS g6e.xlarge (L40Sx1) 4대
- 총 20대의 GPU 규모

사용 모델 : Llama-3.1-70B-Instruct (https://huggingface.co/meta-llama/Llama-3.1-70B-Instruct)

---
## 실험 방법
### 1. Instance 예약
- 위 클러스터를 사용하기 위해서 instance 를 예약합니다.
- 예약 자동화 script인 `ShuntServe/Certification/IaC/reserve_capacity.sh` 를 실행합니다.
### 2. Terraform apply
- 1단계의 예약이 완료되었다면 `ShuntServe/Certification/IaC` 폴더로 이동하여 `terraform apply` 명령을 통해서 cluster 를 구축합니다.
### 3. 예약 정리 및 config 채우기
- 인스턴스가 떴다면 예약을 유지할 이유가 없습니다. 따라서 아래 명령어를 입력해 예약을 취소합니다.
	- `ShuntServe/Certification/IaC/reserve_capacity.sh --cancel`
	- `ShuntServe/Certification/IaC/reserve_capacity.sh --list`
		- 올바르게 취소 되었는지 확인
- `ShuntServe/Certification/config.json`에 terraform의 output을 따라 클러스터들의 **private IP**를 채워 넣습니다.
### 4. Head 로 config 보내기
- 아래 명령어를 통해서 Cluster의 head node에 해당 config를 전송합니다.
	- 이는 ShuntServe 프로젝트의 root directory 에서 실행해야 합니다.
```
python3 Certification/IaC/fill_config.py
HEAD=$(terraform -chdir=Certification/IaC output -raw head_instance_public_ip)
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
EXCL=(--exclude 'IaC/' --exclude 'results/' --exclude '__pycache__/' --exclude '.DS_Store')
rsync -az --delete "${EXCL[@]}" -e "$SSH" Certification/ ubuntu@$HEAD:~/ShuntServe/Certification/
```
### 5. Head 준비
- head 로 접속하여 Ray 클러스터를 구성하고 warmup을 진행합니다. 아래 명령어를 따릅니다.
```
ssh ubuntu@$HEAD
cd ~/ShuntServe/Certification
./prepare/setup_ray.sh    # Ray 클러스터 구성
./prepare/warmup.sh       # 워밍업, 데이터셋 앞쪽 30초가량 (52개 request) 추론시켜보기
```
### 6. 실험 진행
- Head node 에 ssh 접속 후 `cd ~/ShuntServe/Certification` 을 통해 디렉토리를 이동합니다.
1. 환경 확인 (노드 연결 가능성, Ray cluster 구성 되어있는지, GPU 인식 되는지 등)
	- `./1_check_environment.sh` 를 통하여 확인할 수 있습니다.
2. 최적화 알고리즘 실행
	- `./2_optimize.sh` 를 통하여 병렬화 최적 전략을 탐색하는 알고리즘을 실행하고, 그 구성을 저장합니다.
3. 비교 베이스라인 (vLLM) 추론 실행
	- `./3_benchmark_vllm.sh` 를 통하여 비교 동종 serving system인 vLLM을 실행하여 처리량을 측정합니다.
4. ShuntServe 추론 실행
	- `./4_benchmark_shuntserve.sh` 를 통하여 이기종 GPU에서의 throughput 최적화 serving system 인 ShuntServe 를 동작시켜 처리량을 측정합니다.
5. 비교
	- `./5_report.sh` 를 통하여 최종 결과를 확인할 수 있습니다.