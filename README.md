# Emberforge v0.9 · 행운의 숲

[게임 플레이](https://ksk22381908-cmyk.github.io/letsFinish/) · [테스트 및 배포 기록](https://github.com/ksk22381908-cmyk/letsFinish/actions/workflows/emberforge.yml) · [로드맵](ROADMAP.md)

아기고구마로 시작해 몬스터 무리 사이에서 살아남는 세로형 슈팅 게임입니다. 자동 공격과 함께 3×3 슬롯이 돌아갑니다. 가운데 금색 줄에 같은 그림이 두 개 나오면 강화 공격, 세 개 나오면 잭팟이 발동합니다.

## 조작

| 동작 | 모바일 | PC |
| --- | --- | --- |
| 이동 | 전투 화면 드래그 | WASD, 방향키 또는 드래그 |
| 다음 회전에 릴 고정·해제 | 릴 누르기 | 릴 클릭 또는 1·2·3 |
| 일시정지 | 상단 Ⅱ | Esc 또는 Ⅱ |

- 최대 두 릴을 한 회전 동안 고정할 수 있습니다. 두 번 회전할 때마다 홀드가 하나 충전됩니다.
- 강화 화면에서 릴당 심볼 수와 출현 확률을 보고 세 가지 선택지 중 하나를 고릅니다. 첫 강화 이후에는 게임 시간으로 최소 16초 간격이 있습니다.
- 저격은 간첩마, 당근은 당근마, 왕관은 왕구마로 이어집니다. 한 줄에 같은 그림이 1·2·3개면 각각 1·3·7점을 얻습니다. 먼저 12점에 도달한 모습으로 한 판에 한 번 진화합니다.
- 최고 처치 수와 도감은 브라우저에 저장됩니다. 기기 간 저장 기록은 동기화되지 않습니다.

## 실행과 개발

오프라인으로 플레이하려면 [index.html](https://raw.githubusercontent.com/ksk22381908-cmyk/letsFinish/main/index.html)을 저장한 뒤 브라우저로 여세요. 스프라이트가 내장돼 있어 게임 실행에 별도 설치가 필요 없습니다.

개발 기준은 GitHub의 main입니다. 다른 기기로 옮기기 전에 작업 브랜치를 푸시하고 새 기기에서는 같은 원격 브랜치를 가져오세요. [개발 규칙](AGENTS.md)과 [에셋 변환 안내](design/ASSET-PIPELINE.md)를 참고하세요.

### 자동 검사

Node.js 22 환경에서 다음 명령으로 CI와 같은 검사를 실행할 수 있습니다.

```sh
npm install --no-save --ignore-scripts playwright@1.56.1
npx --no-install playwright install chromium
node scripts/playtest.cjs
```

PR에서는 오프라인 Chromium으로 시작, 홀드, 회전, 강화 화면, 게임오버와 재시작을 검사합니다. 난수 시드를 고정하고 애니메이션 시간을 가속하므로 실기기 성능 측정에는 사용할 수 없습니다. main 병합 후 검사를 다시 통과하면 GitHub Pages에 게임 한 파일만 배포합니다.
