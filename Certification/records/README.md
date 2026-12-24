# records

끝난 실행의 결과를 보관하는 폴더다. 평가 절차에는 포함되지 않는다.
실행 폴더(`records/<실행 시각>/`)는 git에 올리지 않는다. S3에 보관하고, 필요할 때 이 폴더로 받는다.

head 노드에서는 실행 결과가 평가 때와 같은 경로(`Certification/results/<실행 시각>/`)에 기록되고,
가져올 때 이 폴더(`records/<실행 시각>/`)에 넣는다. 폴더 구조는 head의 결과 폴더와 같다.

## 가져오기

```bash
# head 노드에서: 가장 최근 실행을 가져온다 (이름을 지정하면 그 실행을 가져온다)
./records/fetch.sh <head 주소> [실행 이름]

# S3에서: 가장 최근 실행을 가져온다 (이름을 지정하면 그 실행을 가져온다)
./records/fetch_s3.sh [실행 이름]
./records/fetch_s3.sh --list        # S3에 있는 실행 목록
```

- `fetch.sh`는 같은 이름의 폴더가 이미 있으면 덮어쓰지 않고 멈춘다.
- `fetch_s3.sh`는 이미 있는 파일 중 크기가 같은 것은 다시 받지 않으므로 여러 번 실행해도 된다.
  S3 접속에는 `AWS_PROFILE`을 쓰고, 설정되어 있지 않으면 `IaC/terraform.tfvars`의 `awscli_profile`을 쓴다. 버킷은 환경 변수 `RECORDS_S3`로 바꿀 수 있다.

## 보기

`show_*` 스크립트는 로컬 데이터만 읽는다. S3에 있는 실행을 보려면 먼저 `fetch_s3.sh`로 가져온다.

```bash
./show_all.sh [실행 이름]            # 1~5단계가 실행 당시 화면에 출력한 내용을 순서대로
./show_3_benchmark_vllm.sh           # 한 단계만 (show_1_ ... show_5_)
./show_result.sh [실행 이름]         # 측정값으로 결과 표를 다시 계산해 출력 (아무것도 쓰지 않는다)
```

각 실행 폴더에는 그 실행을 시작할 때의 `config.json` 사본이 들어 있어서, 현재 설정이 바뀌어도 당시 조건으로 출력된다.

## S3에 보관하기

보관한 실행은 S3(`s3://shuntserve-certification-swstarlab/<실행 시각>/`)에도 같은 이름으로 올려 둔다.

```bash
aws s3 sync records/<실행 시각> s3://shuntserve-certification-swstarlab/<실행 시각>/
```

`<실행 시각>_extra/` 폴더는 실행 폴더 밖에 있던 기록(워밍업, GlobalServer 기본 로그, 노드별 Ray 로그, 인스턴스 목록)이다.
