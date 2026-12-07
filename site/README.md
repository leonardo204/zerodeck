# 랜딩 페이지 (deck.zerolive.co.kr)

Cloudflare Workers로 올린 zerodeck 소개 페이지입니다. 소개, 설치 가이드, 자주 묻는 질문, 개인정보 처리방침을 맡습니다.

| 경로 | 내용 |
|---|---|
| `/` | 소개, 기능, 설치 가이드, 보안, 자주 묻는 질문 |
| `/privacy` | 개인정보 처리방침(App Store 심사 제출용 주소) |
| `/robots.txt`, `/sitemap.xml`, `/llms.txt` | 검색 엔진, AI 에이전트 안내 |
| `/assets/*` | 앱 아이콘(시안 B), 메뉴 막대 아이콘 |

- `src/content.ts`: 문구. 기능 설명은 저장소 README와 설계서에 있는 내용만 씁니다.
- `src/render.ts`: 페이지 틀. `APP_STORE_URL`을 채우면 App Store 버튼이 링크로 바뀝니다(비어 있으면 "출시 준비 중" 표시).
- `src/styles.ts`: 스타일. 강조색은 앱 아이콘 시안 B의 보라(#5B3FD9)와 청록(#14B8A6)입니다.

```sh
npm install --include=dev
npm run dev      # http://127.0.0.1:8787
npm run deploy   # deck.zerolive.co.kr 로 배포
```

방문 기록은 `TRAFFIC_TOKEN` 시크릿이 있을 때만 `ai.zerolive.co.kr/v1/hit`로 보냅니다(`site: "zerodeck"`).
