/**
 * zerodeck 랜딩 Worker, deck.zerolive.co.kr
 *
 * 경로
 *   /              소개, 설치 가이드, 자주 묻는 질문
 *   /privacy       개인정보 처리방침(App Store 심사 제출용 주소)
 *   /robots.txt    크롤러 안내
 *   /sitemap.xml   사이트맵
 *   /llms.txt      AI 에이전트용 요약
 *   그 외          정적 파일(/assets/*)
 */
import { renderLanding, renderPrivacy, SITE, APP_STORE_URL, REPO_URL, APP_NAME, APP_VERSION, AGENT_VERSION, CONTACT_EMAIL, BREW_CMD, RELEASE_ZIP } from "./render";
import { sendHit } from "./hit";

interface Env {
	ASSETS: Fetcher;
	TRAFFIC_TOKEN?: string;
}

const LAST_MOD = "2026-12-14";

async function route(request: Request, env: Env): Promise<Response> {
	const url = new URL(request.url);
	const path = url.pathname.length > 1 ? url.pathname.replace(/\/+$/, "") : "/";
	if (path !== url.pathname && path !== "") {
		url.pathname = path;
		return Response.redirect(url.toString(), 301);
	}
	switch (path) {
		case "/":
		case "/index.html":
			return html(renderLanding());
		case "/privacy":
		case "/privacy.html":
			return html(renderPrivacy());
		case "/robots.txt":
			return text(`User-agent: *\nAllow: /\n\nSitemap: ${SITE}/sitemap.xml\n`);
		case "/sitemap.xml":
			return new Response(sitemap(), {
				headers: { "Content-Type": "application/xml;charset=UTF-8", "Cache-Control": "public, max-age=3600" },
			});
		case "/llms.txt":
			return text(llms());
	}
	const asset = await env.ASSETS.fetch(request);
	if (asset.status === 404) return html(renderLanding(), 404);
	return asset;
}

function html(body: string, status = 200): Response {
	return new Response(body, {
		status,
		headers: { "Content-Type": "text/html;charset=UTF-8", "Cache-Control": "public, max-age=300" },
	});
}
function text(body: string): Response {
	return new Response(body, { headers: { "Content-Type": "text/plain;charset=UTF-8", "Cache-Control": "public, max-age=3600" } });
}

function sitemap(): string {
	const urls = [
		[SITE + "/", "1.0"],
		[SITE + "/privacy", "0.4"],
	];
	return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls.map(([l, p]) => `  <url><loc>${l}</loc><lastmod>${LAST_MOD}</lastmod><priority>${p}</priority></url>`).join("\n")}
</urlset>
`;
}

function llms(): string {
	return `# ${APP_NAME}

> iPad, iPad Pro, iPad mini를 맥 제어용 버튼 패널(스트림덱과 비슷한 형태)로 쓰는 앱입니다.
> 아이패드 앱(zerodeck)과 맥 메뉴 막대 앱(zerodeck Agent)으로 구성되고, 같은 와이파이에서 TLS 1.3으로 연결합니다.

- Home: ${SITE}/
- Install guide: ${SITE}/#install
- Privacy: ${SITE}/privacy
- App Store: ${APP_STORE_URL || "출시 준비 중"}
- Source code: ${REPO_URL}
- Contact: ${CONTACT_EMAIL}
- iPad app version (App Store): ${APP_VERSION}
- Mac agent version: ${AGENT_VERSION}
- MCP tools guide: ${REPO_URL}/blob/main/docs/15-mcp-tools.md
- Requirements: iPadOS 17 이상, macOS 15 이상

## 기능
- 버튼 동작 14종: 단축키, 글자 입력(한글 포함), 앱 열기와 종료, 웹 주소 열기, 파일과 폴더 열기, 미디어, 볼륨과 음소거, 단축어, AppleScript, 셸 명령, 시스템(화면 잠금, 스크린샷, Mission Control, 데스크톱 보기, 화면 끄기), 연속 동작, 페이지 이동
- 대상 앱 단축키: 지정한 앱을 앞으로 불러온 뒤 키를 보내고, 앞으로 오지 않으면 보내지 않음
- 현재 앱 탭: 맥에서 앞에 있는 앱의 이름과 아이콘, 그 앱에 맞춘 단축키, 자주 쓰는 앱 바로가기
- 기본 페이지: 시스템, 미디어, 앱(맥 Dock 연동), AI, 회의, 매크로, 화면 아래 고정 버튼 막대(최대 8개, 버튼 크기 자동, 작게, 보통, 크게, 아주 크게)
- 맥 앱별 기본 버튼 묶음 15개 앱(Finder, 캘린더, 메모, 미리보기, 음악, iTerm, Claude, Gemini, cmux, CotEditor, UltraEdit, MarkdownEditor, Rex, Aside, Naby)과 공통 창 제어 버튼, 한 화면 표시
- 맥이 CPU, 부하, 메모리 주의 단계일 때 원인 앱을 자주 쓰는 앱 맨 앞에 빨간 테두리로 표시(터미널에서 띄운 node, python 같은 프로그램은 실행한 앱에 묶어 표시), 설정은 MCP
- 실시간 표시 버튼: 맥에서 실행한 셸 명령이나 단축어의 결과 첫 줄을 버튼마다 정한 간격으로 표시, 길게 누르면 전체 결과와 새로 고침
- AI 작업 상태 버튼: 맥의 Claude Code와 naby 작업을 확인 대기, 작업 중, 쉬는 중으로 표시, 누르면 그 작업을 띄운 앱(터미널, naby 등)을 앞으로 가져옴
- 확인 대기 알림: Claude Code나 naby 작업이 확인을 기다리면 아이패드 위쪽에 작업을 띄운 앱 이름, 작업 이름, 열기 버튼, 닫기 버튼 표시. 열기 버튼을 누르면 그 작업을 띄운 앱을 맥 화면 앞으로 가져옴. 승인과 응답은 맥에서만 하고 아이패드는 알림만 보여 줌
- 맥 알림 보기: 맥에 온 알림을 아이패드 오른쪽 화면에 앱별로 묶어 표시, 새 알림이 오면 자동으로 열림(설정에서 끄기), 아이패드에서 지워도 맥 알림은 그대로 유지, 맥 에이전트에 전체 디스크 접근 권한 필요
- 켜짐 상태 버튼: 맥 마이크 음소거(켜고 끄기), 카메라 사용(표시만), 와이파이(켜고 끄기)
- 맥 다시 연결: 맥 주소가 바뀌어도 같은 네트워크에서 같은 맥을 다시 찾아 자동 연결, QR 주소로 연결되지 않으면 네트워크에서 맥을 찾아 페어링
- 자주 쓰는 순서로 정렬(앱 이용 기록은 맥 안에만 보관)
- 맥 상태 8개(CPU, 메모리, 디스크, 배터리, 켜진 시간, 부하, 받기, 보내기), 큰 아이콘과 작은 아이콘, 기준을 넘으면 주의·위험 색 표시
- Claude Code 연동(MCP, 도구 28개): 버튼·페이지·폴더·프로필 편집, 일괄 편집, 동작 바로 실행과 검사, 맥 정보(설치 앱, Dock, 실행 중 앱, 단축어, 앱 메뉴 단축키, 맥 상태), 이용 기록 개인화, 설정 백업·검사·변경 이력·되돌리기, 사용자 앱 묶음, 원인 앱 설정, 아이패드 화면 설정, 고정 버튼 막대와 크기, AI 작업 상태, 연결 진단과 페어링 번호, 도움말. 이 맥 안(127.0.0.1)에서만 받음
- 아이패드에서 버튼, 페이지, 폴더 편집(설정은 맥에 보관), 테마 7종, 앱을 켜 둔 동안 화면 유지
- 아이패드 화면 설정을 맥에 보관해 여러 아이패드가 공유
- 맥 에이전트 자동 업데이트: GitHub 릴리스를 실행 10초 뒤와 24시간마다 확인, 서명 확인 후 교체, 끌 수 있음
- 손쉬운 사용 권한을 허용하면 몇 초 안에 아이패드의 권한 경고가 사라짐
- 재생 곡(Music, Spotify), 볼륨 표시
- 개발자 서버 없음, QR 코드 페어링, 인증서 지문 대조. 원인 프로세스 이름, 화면 설정, 명령과 단축어 결과는 맥과 페어링한 아이패드 사이에서만 오감. AI 작업 상태는 Claude Code와 naby가 맥에 남기는 상태 파일을 맥 안에서 읽어 프로젝트 폴더 이름, 작업 이름, 앱 이름, 상태만 아이패드로 보내고 보관하지 않음. 맥 알림 내용도 페어링한 아이패드로만 보내고 보관하지 않음

## 설치
1. 아이패드 앱 설치
2. 맥 에이전트: ${BREW_CMD} (또는 ${RELEASE_ZIP}). 이후 업데이트는 메뉴 막대 창의 "업데이트"
3. 맥 메뉴 막대 아이콘 > "새 아이패드 연결"의 QR 코드를 아이패드 앱 "QR 코드로 페어링"으로 스캔
4. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent 허용

## 같은 사람이 만든 다른 사이트 (related sites)
- 포트폴리오: https://me.zerolive.co.kr/ko
- LnHud (macOS 입력기 표시): https://lnhud.zerolive.co.kr/
- MarkChartEditor (macOS 마크다운 편집기): https://md-editor.zerolive.co.kr/
- 라운드온 RoundOn (Apple Watch 골프 스코어): https://golf.zerolive.co.kr/
- Wandery (사진으로 만드는 여행 기록): https://wander.zerolive.co.kr/
- 햄찌 다이어트 (사진 한 장으로 식단 기록): https://hamzzi-diet.zerolive.co.kr/
- zeroPlayer (상황에 맞는 인터넷 라디오·팟캐스트): https://zeroplayer.zerolive.co.kr/
`;
}

function isInsecure(request: Request): boolean {
	const cfv = request.headers.get("CF-Visitor");
	if (!cfv) return false;
	try {
		const scheme = (JSON.parse(cfv) as { scheme?: string }).scheme;
		return scheme ? scheme !== "https" : false;
	} catch {
		return false;
	}
}

export default {
	async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
		const startedAt = Date.now();
		const url = new URL(request.url);
		if (isInsecure(request)) {
			url.protocol = "https:";
			return Response.redirect(url.toString(), 301);
		}
		const resp = await route(request, env);
		const out = new Response(resp.body, resp);
		out.headers.set("Strict-Transport-Security", "max-age=31536000");
		out.headers.set("X-Content-Type-Options", "nosniff");
		out.headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
		sendHit("zerodeck", request, out, env, ctx, startedAt);
		return out;
	},
} satisfies ExportedHandler<Env>;
