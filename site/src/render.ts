/**
 * 페이지 조립. 문구는 content.ts에 두고 여기서는 HTML 틀만 만듭니다.
 * 검색 엔진과 AI 크롤러가 읽기 쉽도록 의미 있는 태그와 구조화 데이터(JSON-LD)를 함께 담습니다.
 */
import { CSS } from "./styles";
import * as C from "./content";

export const SITE = "https://deck.zerolive.co.kr";
/**
 * 아이패드 앱 App Store 주소. 앱이 아직 출시 전이라 비워 둡니다.
 * 출시 후 "https://apps.apple.com/app/id<번호>" 형태로 넣으면 버튼이 링크로 바뀝니다.
 */
export const APP_STORE_URL = "";
export const REPO_URL = "https://github.com/leonardo204/zerodeck";
export const CONTACT_EMAIL = "zerolive7@gmail.com";
export const APP_NAME = "zerodeck";
export const APP_VERSION = "1.0.0";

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

/** 히어로 오른쪽의 아이패드 화면 예시. 기본 설정의 "미디어" 페이지를 그대로 옮겼습니다. */
function ipadMock(): string {
	const keys: { t: string; ic: string; bg: string; lit?: boolean }[] = [
		{ t: "재생/일시정지", ic: "play", bg: "#14B8A6", lit: true },
		{ t: "이전 곡", ic: "prev", bg: "#27306B" },
		{ t: "다음 곡", ic: "next", bg: "#27306B" },
		{ t: "음소거", ic: "mute", bg: "#E5484D" },
		{ t: "볼륨 낮추기", ic: "volDown", bg: "#2C2C34" },
		{ t: "볼륨 높이기", ic: "volUp", bg: "#2C2C34" },
		{ t: "Music", ic: "music", bg: "#D6409F" },
		{ t: "Spotify", ic: "wave", bg: "#22A35A" },
	];
	return `<div class="ipad" role="img" aria-label="${esc(C.MOCK_ALT)}">
  <div class="scr">
    <div class="scr-top"><span class="dot"></span><span class="mac">MacBook Pro</span><span>앞에 있는 앱: Music</span><span class="sp"></span><span class="pill">편집</span></div>
    <div class="scr-body">
      <div class="scr-side">
        <div class="prof">기본 프로필</div>
        <div class="pg on">미디어</div><div class="pg">앱</div><div class="pg">시스템</div>
      </div>
      <div class="scr-grid">
        ${keys.map((k) => `<div class="key${k.lit ? " lit" : ""}" style="background:${k.bg}">${icon(k.ic)}<span>${esc(k.t)}</span></div>`).join("")}
      </div>
    </div>
    <div class="scr-now"><span class="art"></span><span><span class="tt">재생 중인 곡</span> · Music</span><span class="bar"><i></i></span><span>볼륨 40</span></div>
  </div>
</div>
<p class="mock-cap">${esc(C.MOCK_CAP)}</p>`;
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
      <a href="/#features">기능</a>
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
		operatingSystem: "iPadOS 18 이상, macOS 15 이상",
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
    <div>${ipadMock()}</div>
  </div>
</header>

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
      ${C.FEATURES.map((f) => `<article class="feature"><div class="ic">${icon(f.ic)}</div><h3>${esc(f.title)}</h3><p>${esc(f.body)}</p></article>`).join("\n      ")}
    </div>
  </div>
</section>

<section id="actions" class="section">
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

<section id="how" class="section alt">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">구성</div>
      <h2 class="section-title">아이패드 앱과 맥 에이전트</h2>
      <p class="section-sub mx-auto">${esc(C.HOW_SUB)}</p>
    </div>
    <div class="arch">
      <div class="node"><h3>zerodeck</h3><div class="k">아이패드 앱 · iPadOS 18 이상</div><ul>${C.NODE_IPAD.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></div>
      <div class="link"><b>같은 와이파이</b><div class="ln"></div>TLS 1.3 암호화 연결<br>버튼 요청과 상태 알림</div>
      <div class="node"><h3>zerodeck Agent</h3><div class="k">맥 메뉴 막대 앱 · macOS 15 이상</div><ul>${C.NODE_MAC.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></div>
    </div>
  </div>
</section>

<section id="install" class="section">
  <div class="container">
    <div class="text-center">
      <div class="eyebrow">설치 가이드</div>
      <h2 class="section-title">처음 연결까지 네 단계</h2>
      <p class="section-sub mx-auto">${esc(C.INSTALL_SUB)}</p>
    </div>
    <div class="steps">
      <div class="step"><div class="num">1</div><div>
        <h3>아이패드 앱 설치</h3>
        <p class="why">iPad, iPad Pro, iPad mini 모두 같은 앱을 씁니다. iPadOS 18 이상이 필요합니다.</p>
        <div class="btn-row">${appStoreButton()}</div>
        ${appStoreNote()}
      </div></div>

      <div class="step"><div class="num">2</div><div>
        <h3>맥 에이전트 설치</h3>
        <p class="why">맥에서 버튼 동작을 실행하는 메뉴 막대 앱입니다. macOS 15 이상, Xcode 27 이상, XcodeGen이 필요합니다. 현재는 저장소의 설치 스크립트로 직접 빌드해 설치합니다.</p>
<pre><span class="c"># 1) 빌드 도구 설치(처음 한 번)</span>
brew install xcodegen

<span class="c"># 2) 소스 받기</span>
git clone https://github.com/leonardo204/zerodeck.git
cd zerodeck

<span class="c"># 3) Release 빌드 후 /Applications 에 설치하고 실행</span>
scripts/install-agent.sh</pre>
        <ul>
          <li>설치가 끝나면 메뉴 막대에 3×3 격자 모양 아이콘 <img src="/assets/menubar.png" alt="zerodeck Agent 메뉴 막대 아이콘" width="18" height="18" style="display:inline-block;vertical-align:-3px"> 이 나타납니다.</li>
          <li>맥을 켤 때마다 자동으로 실행하려면 메뉴 막대 창에서 "로그인할 때 자동 실행"을 켭니다.</li>
          <li>다른 애플 개발자 계정으로 빌드할 때는 <code>Config/Signing.xcconfig</code>의 <code>DEVELOPMENT_TEAM</code> 값을 본인 팀 ID로 바꿉니다.</li>
        </ul>
        <div class="note">설치 위치를 <span class="path">/Applications</span>로 고정해야 손쉬운 사용 권한과 로그인 항목이 유지됩니다. 빌드 폴더에서 바로 실행한 앱은 권한이 따로 관리됩니다.</div>
      </div></div>

      <div class="step"><div class="num">3</div><div>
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

      <div class="step"><div class="num">4</div><div>
        <h3>아이패드와 맥 페어링</h3>
        <p class="why">처음 한 번만 6자리 번호로 연결합니다. 이후에는 앱을 열면 자동으로 연결합니다.</p>
        <ol>
          <li>맥 메뉴 막대의 zerodeck 아이콘을 누르고 "새 아이패드 연결"을 누릅니다. 6자리 번호가 3분 동안 표시됩니다.</li>
          <li>아이패드 앱의 "맥 연결" 화면에서 목록에 나온 맥을 누릅니다.<span class="sub">맥이 보이지 않으면 "IP 주소로 연결"에 맥의 IP 주소와 포트(기본 52520)를 입력합니다. 사내망이나 공용 와이파이는 자동 검색이 막혀 있는 경우가 많습니다.</span></li>
          <li>맥에 표시된 번호를 입력합니다.</li>
          <li>아이패드와 맥에 표시된 인증서 확인 값(4자리)이 같은지 확인합니다.</li>
          <li>로컬 네트워크 접근을 허용해 달라는 창이 나오면 아이패드와 맥 모두 허용합니다.</li>
        </ol>
        <div class="pair">
          <div class="box"><b>맥 메뉴 막대 창(예시)</b><span class="code6">482 913</span><br><span style="font-size:13px;color:var(--mid)">남은 시간 2:41 · 인증서 확인 값 <span class="fp">7C2A</span></span></div>
          <div class="box"><b>아이패드 "맥 연결" 화면(예시)</b><span style="font-size:14.5px">번호 입력 후 인증서 확인 값 <span class="fp">7C2A</span> 표시</span><br><span style="font-size:13px;color:var(--mid)">두 값이 같으면 연결을 마칩니다.</span></div>
        </div>
        <div class="note warn">번호를 5회 틀리면 맥이 새 번호를 발급합니다. 맥에서 기기별 "해제"를 누르면 그 아이패드는 다시 페어링해야 연결할 수 있습니다.</div>
      </div></div>
    </div>
  </div>
</section>

<section id="sizes" class="section alt">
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

<section id="security" class="section">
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

<section id="spec" class="section alt">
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

<section id="faq" class="section">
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
    <div class="btn-row">${appStoreButton()}<a class="btn" href="${REPO_URL}" target="_blank" rel="noopener">GitHub 저장소</a></div>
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
  <p class="updated">시행일: 2026년 12월 7일</p>
  ${C.PRIVACY_BODY}
</main>`;
	return shell({
		title: "개인정보 처리방침 | zerodeck",
		desc: "zerodeck 아이패드 앱과 맥 에이전트의 개인정보 처리방침입니다.",
		canonical: SITE + "/privacy",
		body,
	});
}
