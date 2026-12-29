/**
 * 페이지 조립. 문구는 content.ts에 두고 여기서는 HTML 틀만 만듭니다.
 * 검색 엔진과 AI 크롤러가 읽기 쉽도록 의미 있는 태그와 구조화 데이터(JSON-LD)를 함께 담습니다.
 */
import { CSS } from "./styles";
import * as C from "./content";

export const SITE = "https://deck.zerolive.co.kr";
/**
 * 아이패드 앱 App Store 주소(국가 코드 없는 형태). 비워 두면 버튼이 출시 준비 중 상태로 바뀝니다.
 */
export const APP_STORE_URL = "https://apps.apple.com/app/id6843932557";
export const REPO_URL = "https://github.com/leonardo204/zerodeck";
export const AGENT_VERSION = "1.0.20";
export const RELEASE_ZIP = `${REPO_URL}/releases/download/v${AGENT_VERSION}/zerodeck-agent-${AGENT_VERSION}.zip`;
export const BREW_CMD = "brew install --cask leonardo204/zerodeck/zerodeck-agent";
export const CONTACT_EMAIL = "zerolive7@gmail.com";
export const APP_NAME = "zerodeck";
export const APP_VERSION = "1.0.20";

const PORTFOLIO = "https://me.zerolive.co.kr/ko";
const SIBLINGS: { host: string; name: string }[] = [
	{ host: "lnhud", name: "LnHud" },
	{ host: "md-editor", name: "MarkChartEditor" },
	{ host: "golf", name: "라운드온" },
	{ host: "wander", name: "Wandery" },
	{ host: "hamzzi-diet", name: "햄찌 다이어트" },
	{ host: "zeroplayer", name: "zeroPlayer" },
];

export function esc(s: string): string {
	return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

/* 단순 선 아이콘(24px 기준). 이모지는 쓰지 않습니다. */
const P: Record<string, string> = {
	play: '<path d="M8 5v14l11-7z" fill="currentColor" stroke="none"/>',
	prev: '<path d="M6 5v14M19 5 9 12l10 7z" fill="currentColor"/>',
	next: '<path d="M18 5v14M5 5l10 7-10 7z" fill="currentColor"/>',
	mute: '<path d="M4 9h4l5-4v14l-5-4H4z" fill="currentColor"/><path d="m16 9 5 6m0-6-5 6"/>',
	volDown: '<path d="M4 9h4l5-4v14l-5-4H4z" fill="currentColor"/><path d="M16.5 9.5a4 4 0 0 1 0 5"/>',
	volUp: '<path d="M4 9h4l5-4v14l-5-4H4z" fill="currentColor"/><path d="M16.5 9.5a4 4 0 0 1 0 5M19 7a7.5 7.5 0 0 1 0 10"/>',
	music: '<path d="M9 18V6l11-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/>',
	wave: '<path d="M4 10c4-3 12-3 16 0M5.5 13.5c3.5-2 9.5-2 13 0M7.5 17c2.5-1.2 6.5-1.2 9 0"/>',
	grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5" fill="currentColor"/>',
	target: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3" fill="currentColor"/>',
	swap: '<path d="M4 8h13l-3-3M20 16H7l3 3"/>',
	edit: '<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="m13.5 6.5 4 4"/>',
	gauge: '<path d="M4 16a8 8 0 1 1 16 0"/><path d="m12 16 4-5"/>',
	lock: '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
	resize: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M9 5v14"/>',
	key: '<rect x="3" y="7" width="18" height="10" rx="2"/><path d="M7 11h.01M11 11h.01M15 11h.01M8 14h8"/>',
	apps: '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M4 9h16M8.5 4v5"/><path d="M8 13h3M8 16h6"/>',
	bell: '<path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15z"/><path d="M10 21h4"/>',
	alert: '<path d="M12 4 3 19.5h18z"/><path d="M12 10v4.5M12 17h.01"/>',
	refresh: '<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3"/><path d="M19.5 4.5v4h-4"/>',
};
function icon(name: string, w = 24): string {
	return `<svg viewBox="0 0 24 24" width="${w}" height="${w}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${P[name] ?? ""}</svg>`;
}

const APPLE_LOGO =
	'<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M16.4 12.6c0-2.3 1.9-3.4 2-3.5-1.1-1.6-2.8-1.8-3.4-1.8-1.4-.1-2.8.9-3.5.9-.8 0-1.9-.9-3.1-.8-1.6 0-3 .9-3.8 2.3-1.6 2.8-.4 7 1.2 9.3.8 1.1 1.7 2.4 2.9 2.3 1.2 0 1.6-.7 3-.7s1.8.7 3.1.7c1.3 0 2.1-1.1 2.9-2.3.9-1.3 1.3-2.6 1.3-2.6-.1 0-2.6-1-2.6-3.8zM14.1 5.8c.7-.8 1.1-1.9 1-3-1 0-2.1.7-2.8 1.5-.6.7-1.2 1.8-1 2.9 1.1.1 2.1-.6 2.8-1.4z"/></svg>';

/** App Store 버튼. 주소가 없으면 출시 준비 중 상태로 그립니다. */
function appStoreButton(): string {
	const inner = `${APPLE_LOGO}<span class="t"><span class="s">Download on the</span><span class="b">App Store</span></span>`;
	if (APP_STORE_URL) {
		return `<a class="appstore" href="${APP_STORE_URL}" target="_blank" rel="noopener" aria-label="App Store에서 zerodeck 아이패드 앱 받기">${inner}</a>`;
	}
	return `<span class="appstore soon" role="link" aria-disabled="true" aria-label="App Store 출시 준비 중">${inner}</span>`;
}
function appStoreNote(): string {
	return APP_STORE_URL ? "" : `<p class="soon-note">${esc(C.SOON_NOTE)}</p>`;
}

/**
 * 히어로 오른쪽: 앱 아이콘 시안 B의 모양(기울어진 패널, 입체 버튼, 청록으로 켜진 한 칸)에
 * 자주 쓰는 앱과 동작을 버튼으로 올린 예시 화면입니다.
 * 앱 버튼은 각 앱의 macOS 아이콘(색, 모양, 글자)에 가깝게 SVG로 다시 그렸습니다.
 */
const GLYPH: Record<string, string> = {
	// 카카오톡: 노란 바탕, 갈색 말풍선 안에 노란 TALK 글자
	kakao: '<rect width="40" height="40" rx="9" fill="#FAE100"/><path d="M20 8.5c-7.5 0-13.5 4.8-13.5 10.6 0 3.8 2.5 7 6.3 8.9l-1.3 4.7c-.1.4.4.8.8.5l5.6-3.7c.7.1 1.4.1 2.1.1 7.5 0 13.5-4.7 13.5-10.6S27.5 8.5 20 8.5z" fill="#3C1E1E"/><text x="20" y="21.6" text-anchor="middle" font-family="Arial Black,Arial,Helvetica,sans-serif" font-weight="900" font-size="7.4" fill="#FAE100" letter-spacing=".2">TALK</text>',
	// Safari: 흰 바탕, 파란 그라데이션 나침반, 눈금, 빨강·흰색 바늘
	safari: '<defs><linearGradient id="sfg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#19D7FF"/><stop offset="1" stop-color="#1E64F0"/></linearGradient></defs><rect width="40" height="40" rx="9" fill="#fff"/><circle cx="20" cy="20" r="15" fill="url(#sfg)"/><circle cx="20" cy="20" r="13" fill="none" stroke="#fff" stroke-opacity=".85" stroke-width="1.6" stroke-dasharray=".6 1.45"/><path d="M28.5 11.5 18.4 18.4 21.6 21.6z" fill="#FF3B30"/><path d="M11.5 28.5 18.4 18.4 21.6 21.6z" fill="#fff"/>',
	// Outlook: 흰 바탕, 파란 겹친 판과 봉투, 앞쪽 진한 파랑 칸에 흰 O
	outlook: '<rect width="40" height="40" rx="9" fill="#fff"/><rect x="14" y="8" width="20" height="13" rx="2" fill="#0364B8"/><rect x="14" y="8" width="10" height="7" fill="#0078D4"/><rect x="24" y="8" width="10" height="7" fill="#28A8EA"/><path d="M14 19h20v11a2 2 0 0 1-2 2H16a2 2 0 0 1-2-2z" fill="#1490DF"/><path d="m14 19 10 7 10-7v1.5L24 28l-10-7.5z" fill="#0A2767" opacity=".35"/><rect x="6" y="12.5" width="15" height="15" rx="2.2" fill="#0A5FB4"/><ellipse cx="13.5" cy="20" rx="3.7" ry="4.4" fill="none" stroke="#fff" stroke-width="2.2"/>',
	// Excel: 흰 바탕, 초록 겹친 판, 앞쪽 진한 초록 칸에 흰 X
	excel: '<rect width="40" height="40" rx="9" fill="#fff"/><rect x="14" y="8" width="20" height="24" rx="2" fill="#21A366"/><rect x="24" y="8" width="10" height="8" fill="#33C481"/><rect x="24" y="16" width="10" height="8" fill="#107C41"/><rect x="14" y="24" width="20" height="8" rx="2" fill="#185C37"/><path d="M14 24h20v6a2 2 0 0 1-2 2H16a2 2 0 0 1-2-2z" fill="#185C37"/><rect x="6" y="12.5" width="15" height="15" rx="2.2" fill="#107C41"/><path d="m10.3 16.3 6.4 7.4m0-7.4-6.4 7.4" stroke="#fff" stroke-width="2.3" stroke-linecap="round"/>',
	// PowerPoint: 흰 바탕, 주황 원형 판, 앞쪽 진한 주황 칸에 흰 P
	ppt: '<rect width="40" height="40" rx="9" fill="#fff"/><path d="M24 8a12 12 0 0 1 12 12H24z" fill="#FF8F6B"/><path d="M36 20a12 12 0 1 1-12-12v12z" fill="#ED6C47"/><path d="M24 20h12a12 12 0 0 1-12 12z" fill="#D35230"/><rect x="6" y="12.5" width="15" height="15" rx="2.2" fill="#C43E1C"/><path d="M11.2 24.4V15.6h3.3a2.8 2.8 0 0 1 0 5.6h-3.3" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>',
	// Word: 흰 바탕, 파란 겹친 판, 앞쪽 진한 파랑 칸에 흰 W
	word: '<rect width="40" height="40" rx="9" fill="#fff"/><rect x="14" y="8" width="20" height="24" rx="2" fill="#2B7CD3"/><rect x="14" y="8" width="20" height="8" rx="2" fill="#41A5EE"/><rect x="14" y="14" width="20" height="2" fill="#41A5EE"/><path d="M14 24h20v6a2 2 0 0 1-2 2H16a2 2 0 0 1-2-2z" fill="#103F91"/><rect x="6" y="12.5" width="15" height="15" rx="2.2" fill="#185ABD"/><path d="m9.4 16 1.9 8 2.2-6 2.2 6 1.9-8" fill="none" stroke="#fff" stroke-width="1.8" stroke-linejoin="round" stroke-linecap="round"/>',
	// Slack: 흰 바탕, 네 가지 색의 둥근 막대와 작은 칸
	slack: '<rect width="40" height="40" rx="9" fill="#fff"/><g transform="translate(8 8) scale(.24)"><path d="M21 63a10.5 10.5 0 1 1-10.5-10.5H21zM26.3 63a10.5 10.5 0 0 1 21 0v26.3a10.5 10.5 0 0 1-21 0z" fill="#E01E5A"/><path d="M36.8 21a10.5 10.5 0 1 1 10.5-10.5V21zM36.8 26.3a10.5 10.5 0 0 1 0 21H10.5a10.5 10.5 0 0 1 0-21z" fill="#36C5F0"/><path d="M79 36.8a10.5 10.5 0 1 1 10.5 10.5H79zM73.7 36.8a10.5 10.5 0 0 1-21 0V10.5a10.5 10.5 0 0 1 21 0z" fill="#2EB67D"/><path d="M63.2 79a10.5 10.5 0 1 1-10.5 10.5V79zM63.2 73.7a10.5 10.5 0 0 1 0-21h26.3a10.5 10.5 0 0 1 0 21z" fill="#ECB22E"/></g>',
	// 메모: 흰 바탕, 노란 윗부분과 점선, 회색 줄
	notes: '<defs><linearGradient id="ntg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FDD94A"/><stop offset="1" stop-color="#F8C51C"/></linearGradient><clipPath id="ntc"><rect width="40" height="40" rx="9"/></clipPath></defs><g clip-path="url(#ntc)"><rect width="40" height="40" fill="#fff"/><rect width="40" height="12" fill="url(#ntg)"/><path d="M0 13.2h40" stroke="#bdbdc2" stroke-width=".9" stroke-dasharray="1 1.4"/><path d="M0 20.5h40M0 27h40M0 33.5h40" stroke="#d9d9de" stroke-width=".9"/></g>',
};
const SYS: Record<string, string> = {
	play: '<path d="M8 11v18l12-9z" fill="currentColor"/><rect x="23" y="11" width="3.6" height="18" rx="1" fill="currentColor"/><rect x="29.4" y="11" width="3.6" height="18" rx="1" fill="currentColor"/>',
	mute: '<path d="M8 15h6l7-6v22l-7-6H8z" fill="currentColor"/><path d="m25 15 8 10m0-10-8 10" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/>',
	shot: '<path d="M8 14v-4h4M28 10h4v4M32 26v4h-4M12 30H8v-4" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"/><circle cx="20" cy="20" r="5" fill="currentColor"/>',
	lock: '<rect x="11" y="18" width="18" height="13" rx="3" fill="currentColor"/><path d="M14.5 18v-4a5.5 5.5 0 0 1 11 0v4" fill="none" stroke="currentColor" stroke-width="2.6"/>',
};

function heroDeck(): string {
	const keys: { t: string; g?: string; sys?: string; lit?: boolean }[] = [
		{ t: "카카오톡", g: "kakao" },
		{ t: "Safari", g: "safari" },
		{ t: "Outlook", g: "outlook" },
		{ t: "재생/일시정지", sys: "play", lit: true },
		{ t: "Excel", g: "excel" },
		{ t: "PowerPoint", g: "ppt" },
		{ t: "Word", g: "word" },
		{ t: "음소거", sys: "mute" },
		{ t: "Slack", g: "slack" },
		{ t: "메모", g: "notes" },
		{ t: "스크린샷", sys: "shot" },
		{ t: "화면 잠금", sys: "lock" },
	];
	const cell = (k: (typeof keys)[number]) => {
		const art = k.g
			? `<svg class="app" viewBox="0 0 40 40" aria-hidden="true">${GLYPH[k.g]}</svg>`
			: `<svg class="sys" viewBox="0 0 40 40" aria-hidden="true">${SYS[k.sys!]}</svg>`;
		// 앱 버튼은 아이패드 앱처럼 아이콘이 버튼 전체를 채우고 이름을 표시하지 않습니다(이름은 그림 설명에 있음).
		if (k.g) return `<div class="dk dk-app">${art}</div>`;
		return `<div class="dk${k.lit ? " lit" : ""}">${art}<b>${esc(k.t)}</b></div>`;
	};
	return `<div class="hero-deck">
  <div class="deck-bg" role="img" aria-label="${esc(C.DECK_ALT)}">
    <div class="deck-panel">${keys.map(cell).join("")}</div>
  </div>
  <p class="mock-cap">${esc(C.DECK_CAP)}</p>
</div>`;
}

/**
 * "실제 화면" 섹션: 아이패드 앱의 실제 화면(사용자가 보내 준 사진)을 HTML로 옮긴 것입니다.
 * 위쪽 맥 상태(큰 아이콘 8개), 왼쪽 접힌 페이지 막대(맨 위 현재 앱), 현재 앱에 맞춘 단축키와 자주 쓰는 앱입니다.
 */
const KG: Record<string, string> = {
	plus: '<rect x="5" y="5" width="14" height="14" rx="3"/><path d="M12 9v6M9 12h6"/>',
	folder: '<path d="M3.5 8.5V6.8C3.5 6 4.1 5.5 4.9 5.5h4.3l2 2h7.9c.8 0 1.4.6 1.4 1.4v8.8c0 .8-.6 1.4-1.4 1.4H4.9c-.8 0-1.4-.6-1.4-1.4z"/><path d="M3.5 10h17"/>',
	save: '<path d="M8 10.5H6.5A1.5 1.5 0 0 0 5 12v6.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V12a1.5 1.5 0 0 0-1.5-1.5H16"/><path d="M12 3.5v11m-3.5-3.5L12 14.5l3.5-3.5"/>',
	find: '<circle cx="10.5" cy="10.5" r="6"/><path d="m15 15 5 5"/>',
	undo: '<path d="M9 7 5 11l4 4"/><path d="M5 11h9a5 5 0 0 1 0 10h-2"/>',
	redo: '<path d="m15 7 4 4-4 4"/><path d="M19 11h-9a5 5 0 0 0 0 10h2"/>',
	copy: '<rect x="8" y="8" width="11" height="12" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h7"/>',
	paste: '<rect x="6" y="5" width="12" height="15" rx="2"/><path d="M9.5 5V3.8h5V5"/>',
	tab: '<rect x="4" y="4" width="11" height="11" rx="2"/><rect x="8.5" y="8.5" width="11.5" height="11.5" rx="2" fill="currentColor" fill-opacity=".25"/><path d="M14.2 11.5v5.5M11.5 14.2H17"/>',
	close: '<rect x="5" y="5" width="14" height="14" rx="2.5"/><path d="m9 9 6 6m0-6-6 6"/>',
	full: '<path d="M5 9V5h4M19 15v4h-4M5 5l5 5M19 19l-5-5"/>',
	stack: '<path d="m12 4 8 4-8 4-8-4z"/><path d="m4 12 8 4 8-4M4 16l8 4 8-4"/>',
};
const RAIL: [string, string][] = [
	["시스템", '<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M5.6 18.4l1.8-1.8M16.6 7.4l1.8-1.8"/>'],
	["미디어", '<circle cx="12" cy="12" r="8.5"/><path d="M10 8.5v7l5.5-3.5z" fill="currentColor"/>'],
	["앱", '<rect x="4" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5"/>'],
	["AI", '<path d="M12 3.5 13.8 9 19.5 11 13.8 13 12 18.5 10.2 13 4.5 11 10.2 9z"/>'],
	["회의", '<rect x="3.5" y="7" width="12" height="10" rx="2"/><path d="m15.5 11 5-3v8l-5-3"/>'],
	["매크로", '<path d="m12 4 8 4-8 4-8-4z"/><path d="m4 12 8 4 8-4M4 16l8 4 8-4"/>'],
];
function screenMock(): string {
	const stats: { ic: string; t: string; v: string; bar?: number; warn?: boolean }[] = [
		{ ic: "cpu", t: "CPU", v: "15%", bar: 15 },
		{ ic: "mem", t: "메모리", v: "19.0GB / 24.0GB", bar: 79 },
		{ ic: "disk", t: "디스크", v: "375GB / 494GB", bar: 76 },
		{ ic: "bat", t: "배터리", v: "80%", bar: 80 },
		{ ic: "clock", t: "켜진 시간", v: "23일 6시간", warn: true },
		{ ic: "down", t: "받기", v: "15KB/s" },
		{ ic: "up", t: "보내기", v: "27KB/s" },
		{ ic: "load", t: "부하", v: "5.44 (코어 12개)", bar: 45 },
	];
	const keys: { t: string; g: string; k: string; c: string; m?: boolean }[] = [
		{ t: "새로 만들기", g: "plus", k: "⌘N", c: "blue" },
		{ t: "열기", g: "folder", k: "⌘O", c: "blue" },
		{ t: "저장", g: "save", k: "⌘S", c: "teal" },
		{ t: "찾기", g: "find", k: "⌘F", c: "purple" },
		{ t: "실행 취소", g: "undo", k: "⌘Z", c: "gray", m: true },
		{ t: "다시 실행", g: "redo", k: "⇧⌘Z", c: "gray", m: true },
		{ t: "복사", g: "copy", k: "⌘C", c: "indigo" },
		{ t: "붙여넣기", g: "paste", k: "⌘V", c: "indigo" },
		{ t: "새 탭", g: "tab", k: "⌘T", c: "blue" },
		{ t: "창 닫기", g: "close", k: "⌘W", c: "red" },
		{ t: "전체 화면", g: "full", k: "⌃⌘F", c: "purple", m: true },
		{ t: "앱 전환", g: "stack", k: "⌘⇥", c: "green", m: true },
	];
	const apps: { g: string; m?: boolean }[] = [{ g: "kakao" }, { g: "outlook" }, { g: "slack" }, { g: "safari" }, { g: "excel", m: true }, { g: "word", m: true }];
	const ST: Record<string, string> = {
		cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5"/>',
		mem: '<rect x="3.5" y="8" width="17" height="8" rx="1.5"/><path d="M7 16v2M11 16v2M15 16v2"/>',
		disk: '<rect x="3.5" y="10" width="17" height="7" rx="2"/><path d="M5 10 7.5 6h9L19 10M16.5 13.5h.01"/>',
		bat: '<rect x="3" y="8" width="16" height="8" rx="2"/><rect x="5" y="10" width="10" height="4" rx="1" fill="currentColor"/><path d="M21 11v2"/>',
		clock: '<circle cx="12" cy="12" r="8"/><path d="M12 7.5V12l3 2"/>',
		down: '<circle cx="12" cy="12" r="8"/><path d="M12 8v8m-3-3 3 3 3-3"/>',
		up: '<circle cx="12" cy="12" r="8"/><path d="M12 16V8m-3 3 3-3 3 3"/>',
		load: '<path d="M4.5 16a7.5 7.5 0 1 1 15 0"/><path d="m12 16 3.5-4.5"/>',
	};
	const sv = (d: string, w = 14) => `<svg viewBox="0 0 24 24" width="${w}" height="${w}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}</svg>`;
	return `<div class="shot" role="img" aria-label="${esc(C.SHOT_ALT)}">
  <div class="sc">
    <div class="sc-top">
      <span class="sc-side">${sv('<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><path d="M9 5v14"/>', 18)}</span>
      <b class="sc-title">Naby</b><span class="sp"></span>
      <span class="sc-front">Naby</span>
      <span class="sc-ic">${sv('<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M5.6 18.4l1.8-1.8M16.6 7.4l1.8-1.8"/>', 18)}</span>
      <span class="sc-ic dot">${sv(ST.load, 18)}</span>
      <span class="sc-mac"><i></i>MacBook Pro</span>
      <span class="sc-edit">편집</span>
    </div>
    <div class="sc-stats">
      ${stats.map((x, i) => `<div class="st${x.warn ? " warn" : ""}${i >= 4 ? " r2" : ""}"><span class="st-t">${sv(ST[x.ic], 13)}${esc(x.t)}${x.warn ? '<em>주의</em>' : ""}</span><span class="st-v">${esc(x.v)}</span><span class="st-b"${x.bar === undefined ? ' style="visibility:hidden"' : ""}><i style="width:${x.bar ?? 0}%"></i></span></div>`).join("")}
    </div>
    <div class="sc-body">
      <div class="sc-rail">
        <div class="rl cur"><svg class="ra" viewBox="0 0 40 40" aria-hidden="true">${GLYPH.notes}</svg><span>Naby</span></div>
        ${RAIL.map(([t, d]) => `<div class="rl">${sv(d, 18)}<span>${esc(t)}</span></div>`).join("")}
      </div>
      <div class="sc-grid">
        ${keys.map((k) => `<div class="tk ${k.c}${k.m ? " m-hide" : ""}"><kbd>${esc(k.k)}</kbd>${sv(KG[k.g], 26)}<b>${esc(k.t)}</b></div>`).join("")}
        ${apps.map((a) => `<div class="tk app${a.m ? " m-hide" : ""}"><svg viewBox="0 0 40 40" aria-hidden="true">${GLYPH[a.g]}</svg></div>`).join("")}
      </div>
    </div>
  </div>
</div>`;
}

function sizeCard(cols: number, width: number, name: string, desc: string): string {
	const cells = Array.from({ length: cols * 2 }, (_, i) => `<i${i === cols * 2 - 1 ? ' class="on"' : ""}></i>`).join("");
	return `<div class="size">
    <div class="dev" style="width:${width}px"><div class="g" style="grid-template-columns:repeat(${cols},1fr)">${cells}</div></div>
    <b>${esc(name)}</b><span>${esc(desc)}</span>
  </div>`;
}

function shell(o: { title: string; desc: string; canonical: string; body: string; jsonLd?: unknown[] }): string {
	const ld = [siteJsonLd(), ...(o.jsonLd ?? [])]
		.map((x) => `<script type="application/ld+json">${JSON.stringify(x)}</script>`)
		.join("\n");
	return `<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(o.title)}</title>
<meta name="description" content="${esc(o.desc)}">
<meta name="keywords" content="${esc(C.KEYWORDS)}">
<meta name="author" content="zerolive">
<meta name="theme-color" content="#ffffff">
<meta name="robots" content="index,follow,max-image-preview:large">
<link rel="canonical" href="${o.canonical}">
<meta property="og:site_name" content="${APP_NAME}">
<meta property="og:title" content="${esc(o.title)}">
<meta property="og:description" content="${esc(o.desc)}">
<meta property="og:url" content="${o.canonical}">
<meta property="og:type" content="website">
<meta property="og:locale" content="ko_KR">
<meta property="og:image" content="${SITE}/assets/icon.png">
<meta name="twitter:card" content="summary">
<link rel="icon" type="image/png" href="/assets/favicon.png">
<link rel="apple-touch-icon" href="/assets/apple-touch-icon.png">
<link rel="preconnect" href="https://cdn.jsdelivr.net">
<link href="https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/variable/pretendardvariable-dynamic-subset.min.css" rel="stylesheet">
<style>${CSS}</style>
${ld}
</head>
<body>
<nav class="nav">
  <div class="nav-inner">
    <a href="/" class="nav-logo"><img src="/assets/icon.png" alt="" width="30" height="30"><span>${APP_NAME}</span></a>
    <div class="nav-links">
      <a href="/#screen">화면</a>
      <a href="/#features">기능</a>
      <a href="/#claude">Claude Code</a>
      <a href="/#install">설치 가이드</a>
      <a href="/#security">보안</a>
      <a href="/#faq">자주 묻는 질문</a>
    </div>
    <a class="nav-cta" href="/#install">시작하기</a>
  </div>
</nav>
${o.body}
<footer>
  <div class="container">
    <span>© 2026 ${APP_NAME} · <a href="${PORTFOLIO}">zerolive</a></span>
    <span>
      <a href="/privacy">개인정보 처리방침</a> &nbsp;·&nbsp;
      <a href="${REPO_URL}" target="_blank" rel="noopener">소스 코드</a> &nbsp;·&nbsp;
      <a href="mailto:${CONTACT_EMAIL}">문의</a>
    </span>
  </div>
  <div class="container sib"><span class="lb">zerolive의 다른 앱</span>${SIBLINGS.map((s) => `<a href="https://${s.host}.zerolive.co.kr/">${esc(s.name)}</a>`).join(" &nbsp;·&nbsp; ")}</div>
</footer>
</body>
</html>`;
}

function siteJsonLd(): unknown {
	return {
		"@context": "https://schema.org",
		"@type": "WebSite",
		name: APP_NAME,
		url: SITE + "/",
		description: C.DESC,
		inLanguage: "ko",
		publisher: { "@type": "Organization", name: "zerolive", url: SITE + "/", email: CONTACT_EMAIL },
	};
}

function appJsonLd(): unknown {
	return {
		"@context": "https://schema.org",
		"@type": "SoftwareApplication",
		name: APP_NAME,
		applicationCategory: "UtilitiesApplication",
		operatingSystem: "iPadOS 17 이상, macOS 15 이상",
		softwareVersion: APP_VERSION,
		url: SITE + "/",
		image: SITE + "/assets/icon.png",
		description: C.DESC,
		featureList: C.FEATURES.map((f) => f.title),
		...(APP_STORE_URL ? { downloadUrl: APP_STORE_URL, installUrl: APP_STORE_URL } : {}),
		sameAs: [REPO_URL],
	};
}

function faqJsonLd(): unknown {
	return {
		"@context": "https://schema.org",
		"@type": "FAQPage",
		mainEntity: C.FAQS.map((f) => ({ "@type": "Question", name: f.q, acceptedAnswer: { "@type": "Answer", text: f.a } })),
	};
}

export function renderLanding(): string {
	const body = `
<header class="hero">
  <div class="container hero-grid">
    <div>
      <div class="eyebrow">iPad · iPad Pro · iPad mini 와 Mac</div>
      <h1>${C.HERO_TITLE}</h1>
      <p class="lead">${esc(C.HERO_LEAD)}</p>
      <div class="btn-row">
        ${appStoreButton()}
        <a class="btn" href="#install">맥 에이전트 설치 가이드</a>
      </div>
      ${appStoreNote()}
      <div class="hero-meta">${esc(C.HERO_META)}</div>
    </div>
    <div>${heroDeck()}</div>
  </div>
</header>

<section id="screen" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">실제 화면</div>
      <h2 class="section-title">지금 쓰는 맥 앱에 맞춘 버튼과 맥 상태를 한 화면에</h2>
      <p class="section-sub mx-auto">${esc(C.SCREEN_SUB)}</p>
    </div>
    ${screenMock()}
    <p class="mock-cap">${esc(C.SHOT_CAP)}</p>
    <div class="callouts">
      ${C.CALLOUTS.map((c, i) => `<div class="card"><span class="num">${i + 1}</span><h3>${esc(c.title)}</h3><p>${esc(c.body)}</p></div>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="why" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">왜 zerodeck인가</div>
      <h2 class="section-title">앞에 있는 창과 관계없이 동작하는 버튼</h2>
      <p class="section-sub mx-auto">${esc(C.WHY_SUB)}</p>
    </div>
    <div class="compare">
      ${C.COMPARE.map((p, i) => `<div class="card"><span class="tag ${i === 0 ? "old" : "new"}">${esc(p.tag)}</span><h3>${esc(p.title)}</h3><p>${esc(p.body)}</p><ul>${p.list.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></div>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="features" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">주요 기능</div>
      <h2 class="section-title">아이패드에서 맥을 다루는 버튼 패널</h2>
      <p class="section-sub mx-auto">${esc(C.FEAT_SUB)}</p>
    </div>
    <div class="features-grid">
      ${C.FEATURES.map((f) => `<article class="feature"><div class="ic">${icon(f.ic)}</div><h3>${esc(f.title)}</h3><p>${esc(f.body)}</p>${f.next ? `<p class="next">${esc(f.next)}</p>` : ""}</article>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="claude" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">Claude Code 연동</div>
      <h2 class="section-title">말로 부탁하면 버튼이 만들어지는 덱</h2>
      <p class="section-sub mx-auto">${esc(C.CLAUDE_SUB)}</p>
    </div>
    <ol class="cc-steps">
      ${C.CLAUDE_STEPS.map((t, i) => `<li><span class="num">${i + 1}</span>${esc(t)}</li>`).join("")}
    </ol>
    <div class="cc-grid">
      ${C.CLAUDE_CASES.map((c) => `<article class="card cc"><h3>${esc(c.title)}</h3><p class="cc-prompt"><span class="cc-who">요청</span>${esc(c.prompt)}</p><ul>${c.does.map((d) => `<li>${esc(d)}</li>`).join("")}</ul></article>`).join("\n      ")}
    </div>
    <p class="cc-more">도구 28개의 이름과 하는 일, 예시 요청은 <a href="${C.CLAUDE_TOOLS_DOC}" target="_blank" rel="noopener">MCP 도구 안내 문서</a>에 있습니다. Claude Code에 "zerodeck으로 뭘 할 수 있는지 알려 줘"라고 물어도 됩니다.</p>
    <p class="cc-note">${esc(C.CLAUDE_NOTE)}</p>
  </div>
</section>

<section id="actions" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">버튼 동작 14종</div>
      <h2 class="section-title">버튼 하나에 담을 수 있는 동작</h2>
      <p class="section-sub mx-auto">${esc(C.ACT_SUB)}</p>
    </div>
    <div class="actions">
      ${C.ACTIONS.map((a) => `<div class="act"><b>${esc(a[0])}</b><span>${esc(a[1])}</span></div>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="how" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">구성</div>
      <h2 class="section-title">아이패드 앱과 맥 에이전트</h2>
      <p class="section-sub mx-auto">${esc(C.HOW_SUB)}</p>
    </div>
    <div class="arch">
      <div class="node"><h3>zerodeck</h3><div class="k">아이패드 앱 · iPadOS 17 이상</div><ul>${C.NODE_IPAD.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></div>
      <div class="link"><b>같은 와이파이</b><div class="ln"></div>TLS 1.3 암호화 연결<br>버튼 요청과 상태 알림</div>
      <div class="node"><h3>zerodeck Agent</h3><div class="k">맥 메뉴 막대 앱 · macOS 15 이상</div><ul>${C.NODE_MAC.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></div>
    </div>
  </div>
</section>

<section id="install" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">설치 가이드</div>
      <h2 class="section-title">처음 연결까지 네 단계</h2>
      <p class="section-sub mx-auto">${esc(C.INSTALL_SUB)}</p>
    </div>
    <div class="steps">
      <div class="step"><div class="num">1</div><div>
        <h3>아이패드 앱 설치</h3>
        <p class="why">iPad, iPad Pro, iPad mini 모두 같은 앱을 씁니다. iPadOS 17 이상이 필요합니다.</p>
        <div class="btn-row">${appStoreButton()}</div>
        ${appStoreNote()}
      </div></div>

      <div class="step"><div class="num">2</div><div>
        <h3>맥 에이전트 설치</h3>
        <p class="why">맥에서 버튼 동작을 실행하는 메뉴 막대 앱입니다. macOS 15 이상에서 동작하고, 애플 공증을 받은 앱이라 설치 후 바로 실행됩니다. 터미널에서 Homebrew 명령 한 줄로 설치합니다.</p>
<pre>brew install --cask leonardo204/zerodeck/zerodeck-agent</pre>
        <ul>
          <li>설치가 끝나면 응용 프로그램 폴더의 zerodeck Agent를 실행합니다. 메뉴 막대에 3×3 격자 모양 아이콘 <img src="/assets/menubar.png" alt="zerodeck Agent 메뉴 막대 아이콘" width="18" height="18" style="display:inline-block;vertical-align:-3px"> 이 나타납니다.</li>
          <li>맥을 켤 때마다 자동으로 실행하려면 메뉴 막대 창에서 "로그인할 때 자동 실행"을 켭니다.</li>
          <li>Homebrew를 쓰지 않는다면 <a href="${RELEASE_ZIP}">설치 파일(zip)</a>을 받아 압축을 풀고 <b>zerodeck Agent</b>를 응용 프로그램 폴더로 옮깁니다.</li>
        </ul>
        <div class="note">맥 에이전트는 새 버전을 스스로 확인하고, 메뉴 막대 창에 나타나는 "업데이트"를 누르면 바로 바꿉니다. Homebrew로는 <code>brew upgrade --cask zerodeck-agent</code>로 업데이트하고, 삭제는 <code>brew uninstall --cask zerodeck-agent</code>로 합니다. 설정과 페어링 정보까지 지우려면 <code>--zap</code>을 붙입니다.</div>
      </div></div>

      <div class="step"><div class="num">3</div><div>
        <h3>QR 코드로 페어링</h3>
        <p class="why">처음 한 번만 맥에 나타난 QR 코드를 아이패드로 비춥니다. 이후에는 앱을 열면 자동으로 연결합니다.</p>
        <div class="flow">
          <div class="fstep"><span class="fn">1</span><b>아이패드</b><p>zerodeck 앱의 "맥 연결" 화면에서 <b>QR 코드로 페어링</b>을 누릅니다.</p></div>
          <div class="fstep"><span class="fn">2</span><b>맥</b><p>메뉴 막대의 zerodeck 아이콘을 누르고 <b>새 아이패드 연결</b>을 누릅니다. QR 코드가 3분 동안 표시됩니다.</p><img class="qr" src="/assets/qr-sample.png" width="120" height="120" alt="맥 메뉴 막대 창에 표시되는 QR 코드 예시"></div>
          <div class="fstep"><span class="fn">3</span><b>아이패드</b><p>카메라로 QR 코드를 비추면 페어링을 마치고 버튼 화면으로 바뀝니다. 아이패드 기본 카메라 앱으로 비춰도 됩니다.</p></div>
        </div>
        <p class="mock-cap" style="text-align:left">그림의 QR 코드는 예시입니다.</p>
        <ul>
          <li>처음 연결할 때 카메라 접근, 로컬 네트워크 접근을 허용해 달라는 창이 나오면 허용합니다.</li>
          <li>QR 코드에는 맥의 주소와 인증서 지문이 들어 있습니다. 아이패드는 인증서가 QR과 같은 맥에만 연결하므로 다른 기기가 맥으로 위장해도 연결되지 않습니다.</li>
          <li>카메라를 쓸 수 없으면 "번호로 연결"을 펼쳐 맥을 고르고, QR 아래에 표시된 6자리 번호를 입력합니다. 이때는 양쪽 화면의 인증서 확인 값(4자리)이 같은지 확인합니다.</li>
        </ul>
        <div class="note warn">QR 코드와 번호는 한 번만 쓸 수 있습니다. 만료되었거나 페어링에 실패하면 맥에서 "새 QR 코드"를 눌러 다시 비춥니다.</div>
      </div></div>

      <div class="step"><div class="num">4</div><div>
        <h3>손쉬운 사용 권한 허용</h3>
        <p class="why">단축키, 글자 입력, 미디어 키처럼 키 입력을 보내는 버튼은 macOS의 손쉬운 사용 권한이 있어야 실행됩니다. 앱 실행, 웹 주소 열기, 볼륨 조절은 이 권한 없이도 동작합니다.</p>
        <ol>
          <li><span class="path">시스템 설정 &gt; 개인정보 보호 및 보안 &gt; 손쉬운 사용</span>을 엽니다.<span class="sub">메뉴 막대 창의 권한 항목에서 "허용하기"나 "시스템 설정 열기"를 눌러도 같은 화면이 열립니다.</span></li>
          <li>목록에서 <b>zerodeck Agent</b>를 켭니다. 목록에 없으면 "+"를 눌러 <span class="path">/Applications/zerodeck Agent.app</span>을 추가합니다.</li>
          <li>메뉴 막대 창의 권한 표시가 허용으로 바뀌었는지 확인합니다. 바뀌지 않으면 zerodeck Agent를 종료한 뒤 다시 실행합니다.</li>
        </ol>
        <div class="tbl"><table>
          <thead><tr><th>권한</th><th>필요한 기능</th><th>허용 방법</th></tr></thead>
          <tbody>
            ${C.PERMS.map((r) => `<tr><td>${esc(r[0])}</td><td>${esc(r[1])}</td><td>${esc(r[2])}</td></tr>`).join("\n            ")}
          </tbody>
        </table></div>
        <div class="note">권한이 없는 버튼은 실행하지 않고, 아이패드 화면에 원인을 표시합니다. 손쉬운 사용 권한이 꺼져 있으면 아이패드 화면 위쪽에 안내가 나옵니다.</div>
      </div></div>
    </div>
  </div>
</section>

<section id="sizes" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">화면 크기 대응</div>
      <h2 class="section-title">기기 모델이 아니라 창 크기로 버튼 배치</h2>
      <p class="section-sub mx-auto">${esc(C.SIZE_SUB)}</p>
    </div>
    <div class="sizes">
      ${sizeCard(3, 150, "iPad mini", "세로 화면 3열")}
      ${sizeCard(4, 190, "iPad", "세로 화면 4열")}
      ${sizeCard(6, 240, "iPad Pro 13인치", "세로 화면 6열")}
    </div>
    <p class="mock-cap">열 수는 기본 버튼 크기(120pt)에서 시뮬레이터로 확인한 값이고, 행 수는 창 높이에 따라 정해집니다. 설정에서 버튼 크기를 90~160pt로 바꾸면 열 수도 바뀝니다.</p>
  </div>
</section>

<section id="security" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">보안과 개인정보</div>
      <h2 class="section-title">맥과 아이패드 사이에서만 오가는 데이터</h2>
      <p class="section-sub mx-auto">${esc(C.SEC_SUB)}</p>
    </div>
    <div class="sec-grid">
      ${C.SECURITY.map((s) => `<div class="card"><h3>${esc(s.title)}</h3><p>${esc(s.body)}</p></div>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="spec" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">사용 환경</div>
      <h2 class="section-title">시스템 요구 사항</h2>
    </div>
    <div class="tbl" style="max-width:820px;margin-left:auto;margin-right:auto">
      <table><tbody>
        ${C.SPECS.map((r) => `<tr><td>${esc(r[0])}</td><td>${esc(r[1])}</td></tr>`).join("\n        ")}
      </tbody></table>
    </div>
  </div>
</section>

<section id="faq" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">자주 묻는 질문</div>
      <h2 class="section-title">자주 묻는 질문</h2>
    </div>
    <div class="faq">
      ${C.FAQS.map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join("\n      ")}
    </div>
  </div>
</section>

<section class="cta">
  <div class="container">
    <img src="/assets/icon.png" alt="zerodeck 앱 아이콘" width="88" height="88">
    <h2 class="section-title">책상 위 아이패드를 맥 버튼 패널로</h2>
    <p class="section-sub">${esc(C.CTA_SUB)}</p>
    <div class="btn-row">${appStoreButton()}<a class="btn" href="#install">맥 에이전트 설치 가이드</a></div>
    ${appStoreNote()}
  </div>
</section>
`;
	return shell({ title: C.TITLE, desc: C.DESC, canonical: SITE + "/", body, jsonLd: [appJsonLd(), faqJsonLd()] });
}

export function renderPrivacy(): string {
	const body = `
<main class="doc">
  <h1>개인정보 처리방침</h1>
  <p class="updated">시행일: 2026년 12월 29일</p>
  ${C.PRIVACY_BODY}
</main>`;
	return shell({
		title: "개인정보 처리방침 | zerodeck",
		desc: "zerodeck 아이패드 앱과 맥 에이전트의 개인정보 처리방침입니다.",
		canonical: SITE + "/privacy",
		body,
	});
}
