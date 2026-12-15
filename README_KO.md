# WaveGen Studio · 0.5 (beta)

[English](README.md) · [설치](docs/INSTALL_KO.md) · [사용법](docs/USER_GUIDE_KO.md) · [개발·빌드](docs/BUILDING.md) · [목소리 기여](docs/VOICE_CONTRIBUTIONS_KO.md)

**구독료와 유료 API가 없는 무료 로컬 음성 스튜디오입니다.**

**비상업용으로 무료로 사용할 수 있습니다.** WaveGen 모델에는 CC BY-NC 4.0, Studio 자체 코드에는 MIT 라이선스가 적용됩니다.

[WaveGen](https://github.com/sh-lee-prml/WaveGen)으로 영어와 중국어(표준 중국어) 음성을 만들고 편집하는 Windows 앱입니다. 한 대본에 두 언어를 섞어 쓸 수 있습니다. 네이티브 C++ 앱과 브라우저 화면을 사용하며, **Python을 설치할 필요가 없습니다.**

**0.5 주요 변경 사항** · 마이크 녹음에서 추천 구간을 비교하고 저장 전에 Flash로 시험 합성할 수 있습니다. 대본마다 목소리와 설정을 달리해 대기열에 추가하거나, 긴 글을 생성하는 동안 먼저 끝난 구간부터 들어 보세요. 파형에서 무음과 음량이 의심되는 구간으로 바로 이동할 수 있습니다. [작업 화면과 대기열](docs/USER_GUIDE_KO.md#작업-화면과-대기열)

![화이트 테마의 영중 혼합 대본, V-Spec 설정과 Iris 음성 파형](docs/images/studio-white.jpg)

[블랙 테마에서 대기열 보기](docs/images/studio-black.jpg)

## 시작하기

**[Windows 베타 다운로드](https://github.com/sh-lee-prml/WaveGen-Studio/releases/download/v0.5.0-beta.1/WaveGen-Studio-0.5.0-beta.1-app-windows-x64.zip)** · [설치 안내](docs/INSTALL_KO.md)

**이미 설치한 경우** · **앱 종료**를 누른 뒤 **Update-WaveGen-Studio.cmd**를 실행하고 다시 시작하세요. 기존 목소리와 녹음, 런타임, 설치한 모델을 유지합니다. [자동·수동 업데이트 안내](docs/UPDATING_KO.md)

1. 쓰기 가능한 폴더에 압축을 풀고 **Install-WaveGen-Studio.cmd**를 실행해 검증된 런타임·모델을 받습니다. NVIDIA 드라이버와 Microsoft 런타임은 [설치 안내](docs/INSTALL_KO.md)를 참고하세요.
2. **Launch-WaveGen-Studio.cmd**를 실행합니다. DLL과 나머지 폴더도 함께 보관하세요.
3. 목소리를 고르고 `你好，欢迎使用 WaveGen Studio。` 같은 문장을 입력해 음성을 생성하세요. 대본 아래에서 바로 들을 수 있고, 이전 결과는 **녹음 보관함**에 남습니다.
4. **내 목소리 추가**에서 직접 녹음하거나 사용 권한이 있는 파일을 불러오세요. [Cohere Transcribe 2 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)가 입력한 대사를 확인하거나 직접 입력한 뒤 **Flash로 시험 합성**을 눌러 보세요.

앱과 런타임은 GitHub Releases에서, Flash·V-Spec·RE-USE 네이티브 모델 팩은 원래 [LeeSangHoon/WaveGen Hugging Face 저장소](https://huggingface.co/LeeSangHoon/WaveGen)에서 받습니다. 변경되지 않는 리비전에 고정하고 체크섬을 확인하며, 업데이트할 때 이미 검증한 모델은 재사용합니다.

**모델**에서 선택 모델을 설치하거나 삭제하고 GPU 메모리를 관리할 수 있습니다. **성능 우선**은 사용한 모델을 유지하고, **균형**은 10분간 쓰지 않은 모델을 해제합니다. **저메모리**는 GPU에 모델을 하나씩 올립니다. 수동 해제도 가능합니다. 탭을 닫으면 대기열 처리가 멈춥니다. 실행 중인 앱까지 종료하려면 **앱 종료**를 선택하세요.

## Codex와 Claude Code에서 사용하기

Studio 설치 폴더에서 **Install-Agent-Skill.cmd**를 실행하고 **Codex**, **Claude Code**, **둘 다** 중 하나를 선택하세요. 같은 Windows PC에서 새 로컬 세션을 열면 어느 프로젝트에서든 요청할 수 있습니다. 스킬이 필요할 때 Studio를 백그라운드에서 시작하고 작업 중인 프로젝트에 WAV를 저장합니다.

> WaveGen Studio에서 Iris 목소리와 V-Spec으로 script.txt를 읽어서 intro.wav로 저장해 줘.

참조 음성 파일의 대사만 받아쓸 수도 있습니다. 사용 권한이 있는 24kHz 모노 PCM16 WAV를 지정하면 스킬이 `-TranscribeFile`로 대사를 반환합니다. 이때 목소리 프로필은 생성되지 않습니다.

요청 내용에 따라 에이전트가 스킬을 자동으로 선택합니다. 직접 호출할 때는 Codex에서 `$wavegen-studio`, Claude Code에서 `/wavegen-studio`를 사용하세요. 기본 목소리 5개와 직접 등록한 목소리를 모두 지원합니다. [GitHub에서 스킬만 설치하는 방법과 사용 예시](docs/USER_GUIDE_KO.md#에이전트-스킬)

## 주요 기능

| 영역 | 기능 |
| --- | --- |
| 음성 생성 | WaveGen-Flash 4단계 / V-Spec 50단계, 긴 글 자동 분할, 고정·랜덤 시드, 속도, 목표 길이 |
| 목소리 관리 | 즐겨찾기, 최근 사용, 프로필별 검색 태그 최대 6개, 이미지, 원본 보존, 편집 이력과 복원 |
| 참조 음성 준비 | 마이크 녹음과 음량계, WAV/MP3 가져오기, 최대 3개 추천 구간, 자동 대사 입력과 수정, Flash 시험 합성 |
| 대기열과 재생 | 탭당 최대 24개 작업, 현재 작업 후 일시 정지, 재시도, 최근 결과 재생, 직접 생성 시 구간별 미리 듣기 |
| 오디오 점검 | 긴 무음, 음량 변화와 클리핑 의심 구간으로 이동해 확인합니다. 저장한 음성은 바뀌지 않습니다. |
| 음성 향상 | NVIDIA RE-USE를 이용한 참조 음성의 Prompt Enhancement와 생성 음성의 Speech Enhancement, 전후 비교 |
| 생성 음성 편집 | 구간 남기기·삭제·재생성, 원본을 보존하는 새 결과 저장 |
| 작업 이어가기 | 기록 검색, 문장·설정 불러오기, 초안 자동 보관, 중지, 연결 중단 후 작업 확인 |
| 작업 화면 | 패널 너비 조절, 화이트·블랙·시스템 테마, English·한국어·简体中文·日本語 지원 |

기본 목소리 5개는 CMU ARCTIC 녹음을 사용합니다. [Iris·Cairn 참조 음성, 선별 방법과 WER·화자 유사도 측정 결과](docs/VOICE_EVALUATION.md)

## 좋은 참조 목소리 등록하기

한 사람이 또렷하게 말하는 **3–10초** 길이의 영어 또는 중국어 문장을 권장합니다. 최대 120초의 녹음에서 필요한 부분을 고를 수 있습니다. 저장할 참조 음성은 **30초 미만**이어야 합니다.

**Reference Text**는 선택한 구간에서 말한 내용과 일치해야 합니다. 특히 이름, 반복한 단어, 중국어 동음이의어를 확인하세요. 음성 인식 모델이 없어도 대사를 직접 입력할 수 있습니다. [참조 음성 사용법](docs/USER_GUIDE_KO.md#참조-음성)

## 현재 제한

- 음성은 영어와 표준 중국어를 지원합니다. 화면 언어는 따로 선택합니다. 내장 병음 사전과 성조 변동 규칙을 사용하므로 이름이나 발음이 여러 개인 한자는 Python 버전과 다르게 읽힐 수 있습니다.
- 현재 **Windows NVIDIA CUDA** 환경을 대상으로 합니다. CPU 전용·AMD·Intel GPU·macOS·Linux 앱은 지원하지 않습니다.
- RTX 5080(16GB)과 RTX 5090(32GB)에서 검증했습니다. 메모리 사용량은 불러온 모델, 문장 길이, 음성 향상 기능에 따라 달라집니다.
- 네이티브 ONNX 계산은 검증했지만 원본 PyTorch와 비트 단위로 같지는 않습니다. BF16 TTS와 일부 FP32 연산을 사용합니다. 같은 시드는 같은 환경의 재현에 도움이 되지만 버전·장치 간 동일한 오디오를 보장하지 않습니다.
- 긴 글은 나누어 생성합니다. 발음·속도·목소리 유사도와 구간 연결이 달라질 수 있습니다. 목표 길이는 쉼과 발음에 영향을 줄 수 있습니다.
- 음성 향상은 선택 사항이며 숨소리나 음색도 바꿀 수 있습니다. 원본과 비교하세요.
- 로컬 데스크톱 앱이며 여러 사용자를 위한 인터넷 서비스가 아닙니다. 최초 다운로드에는 인터넷이 필요하고, 일반 합성은 로컬 파일로 실행합니다.

## 함께 개선해주세요

버그 제보, 작은 개선, 번역, **목소리 기여**를 환영합니다. 오디오 샘플과 정확한 Reference Text, 출처·라이선스, 녹음자의 사용 허락 근거를 [목소리 제안 양식](https://github.com/sh-lee-prml/WaveGen-Studio/issues/new?template=voice_submission.yml)으로 보내주세요. 제출한 자료는 **검토 후** 라이브러리에 반영할 수 있으며 자동으로 배포되는 것은 아닙니다. 공개 공유할 권한이 없는 녹음은 올리지 마세요. [기여 안내 →](docs/VOICE_CONTRIBUTIONS_KO.md)

코드와 버그 제보는 [CONTRIBUTING.md](CONTRIBUTING.md), 기존 설치 업데이트는 [업데이트·백업 안내](docs/UPDATING_KO.md)를 참고하세요.

## 감사와 라이선스

**Sang-Hoon Lee, Ha-Yeong Choi**와 [WaveGen 프로젝트](https://github.com/sh-lee-prml/WaveGen), [NVIDIA RE-USE](https://huggingface.co/nvidia/NVIDIA-NemotronLabs-RE-USE), Mamba, ONNX Runtime, CMU ARCTIC 및 이 앱을 가능하게 한 오픈소스 프로젝트에 감사드립니다.

Studio의 독자적인 코드는 [MIT 라이선스](LICENSE)입니다. WaveGen 체크포인트는 **CC BY-NC 4.0**이며, RE-USE·외부 라이브러리·런타임·참조 녹음에는 각각의 조건이 적용됩니다. [라이선스 구분과 고지](docs/LICENSING.md)를 확인하세요. 저장소의 MIT 라이선스가 WaveGen 모델의 상업 이용을 허용하는 것은 아닙니다.
