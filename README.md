# server-checkup-lite

Rocky Linux / RHEL 서버 상태를 명령 한 줄로 점검하는 **읽기 전용** bash 스크립트 (무료 맛보기판).

```bash
curl -O https://raw.githubusercontent.com/same7272-jpg/server-checkup-lite/main/server-checkup-lite.sh
sudo bash server-checkup-lite.sh            # 화면에 OK / WARN / CRIT 표시
sudo bash server-checkup-lite.sh --md r.md  # 마크다운 보고서 저장
```

## 맛보기판이 점검하는 것
- CPU 부하(코어 수 대비), 좀비 프로세스
- 메모리·스왑 사용률, OOM 기록
- 디스크·inode 사용률, 읽기 전용 마운트, 500MB 넘는 로그
- systemd 실패 서비스

종료 코드: 0 문제 없음, 1 주의, 2 위험. 기준값은 환경 변수로 바꿀 수 있어요 (예: `DISK_WARN=70`).
Rocky Linux 9.9 / 8.10, CentOS 7, Ubuntu 24.04 에서 실행 확인했습니다.

## 전체판
전체판은 SELinux·firewalld·auditd·SSH 설정·계정·로그인 실패·dnf 보안 권고·시간 동기화 점검, 매일 자동 점검 + 이상 시 메일, 사용설명서·보안점검·장애대응 PDF 3종을 포함합니다. 크몽 [Rocky 리눅스 서버 점검 스크립트+보안 체크리스트](https://kmong.com/gig/966909)에서 구할 수 있어요.

전체판 실행 예시 (Rocky Linux 9 테스트 서버):

![전체판 실행 예시](docs/full-kit-sample-output.jpg)

## 라이선스
MIT
