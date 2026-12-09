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
import { renderLanding, renderPrivacy, SITE, APP_STORE_URL, REPO_URL, APP_NAME, APP_VERSION, CONTACT_EMAIL, BREW_CMD, RELEASE_ZIP } from "./render";
import { sendHit } from "./hit";

interface Env {
	ASSETS: Fetcher;
	TRAFFIC_TOKEN?: string;
}

const LAST_MOD = "2026-12-08";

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
- Version: ${APP_VERSION}
- Requirements: iPadOS 18 이상, macOS 15 이상

## 기능
- 버튼 동작 14종: 단축키, 글자 입력(한글 포함), 앱 열기와 종료, 웹 주소 열기, 파일과 폴더 열기, 미디어, 볼륨과 음소거, 단축어, AppleScript, 셸 명령, 시스템(화면 잠금, 스크린샷, Mission Control, 데스크톱 보기, 화면 끄기), 연속 동작, 페이지 이동
- 대상 앱 단축키: 지정한 앱을 앞으로 불러온 뒤 키를 보내고, 앞으로 오지 않으면 보내지 않음
- 현재 앱 탭: 맥에서 앞에 있는 앱의 이름과 아이콘, 그 앱에 맞춘 단축키, 자주 쓰는 앱 바로가기
- 기본 페이지: 시스템, 미디어, 앱(맥 Dock 연동), AI, 회의, 매크로, 화면 아래 고정 버튼
- 자주 쓰는 순서로 정렬(앱 이용 기록은 맥 안에만 보관)
- 맥 상태 8개(CPU, 메모리, 디스크, 배터리, 켜진 시간, 부하, 받기, 보내기), 큰 아이콘과 작은 아이콘, 기준을 넘으면 주의·위험 색 표시
- Claude Code 연동(MCP): 말로 버튼, 페이지, 맥 상태 항목 편집. 이 맥 안(127.0.0.1)에서만 받음
- 아이패드에서 버튼, 페이지, 폴더 편집(설정은 맥에 보관), 테마 7종, 앱을 켜 둔 동안 화면 유지
- 재생 곡(Music, Spotify), 볼륨 표시
- 외부 서버 없음, QR 코드 페어링, 인증서 지문 대조

## 설치
1. 아이패드 앱 설치
2. 맥 에이전트: ${BREW_CMD} (또는 ${RELEASE_ZIP})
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
