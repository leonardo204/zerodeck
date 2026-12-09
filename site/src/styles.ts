/**
 * 랜딩·정책 페이지 공통 스타일.
 * 다른 zerolive 앱 랜딩과 같은 형식(흰 바탕, 둥근 흰 카드, 한 가지 강조색)이고,
 * 강조색은 앱 아이콘 시안 B의 남색·보라 배경과 청록 점등 칸에서 가져왔습니다.
 */
export const CSS = `
:root{
  --acc:#5B3FD9;--acc-dark:#3E2BA8;--acc-light:#B7A9F5;--acc-bg:#F1EEFD;
  --navy:#1B1F4B;--teal:#14B8A6;--teal-lit:#2EE6C5;
  --dark:#1c1a19;--text:#1f2328;--mid:#51607a;--light:#8a94a6;
  --surface:#F7F8FB;--border:#E5E7EE;--white:#fff;
  --radius:14px;--radius-lg:20px;
  --shadow:0 2px 14px rgba(28,26,25,.06);
  --shadow-lg:0 14px 44px rgba(27,31,75,.18);
  --font:'Pretendard Variable',Pretendard,-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;
  --mono:'JetBrains Mono','SF Mono',ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;
}
*{margin:0;padding:0;box-sizing:border-box}
html{scroll-behavior:smooth;scroll-padding-top:76px}
body{font-family:var(--font);color:var(--text);background:var(--white);line-height:1.65;
  -webkit-font-smoothing:antialiased;word-break:keep-all;overflow-wrap:break-word}
img{max-width:100%;height:auto;display:block}
a{color:var(--acc-dark);text-decoration:none}
a:hover{text-decoration:underline}
code,kbd{font-family:var(--mono);font-size:.9em;white-space:nowrap}
.nw{white-space:nowrap}

/* 상단 바 */
.nav{position:fixed;top:0;left:0;right:0;z-index:100;background:rgba(255,255,255,.86);
  backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px);border-bottom:1px solid rgba(229,231,238,.8)}
.nav-inner{max-width:1120px;margin:0 auto;padding:0 24px;height:64px;display:flex;
  align-items:center;justify-content:space-between;gap:16px}
.nav-logo{display:flex;align-items:center;gap:10px;color:var(--dark);font-weight:800;font-size:17px;
  letter-spacing:-.3px;white-space:nowrap}
.nav-logo:hover{text-decoration:none}
.nav-logo img{width:30px;height:30px;border-radius:7px}
.nav-links{display:flex;align-items:center;gap:22px}
.nav-links a{color:var(--mid);font-size:14px;font-weight:600}
.nav-links a:hover{color:var(--acc-dark);text-decoration:none}
.nav-cta{font-size:13.5px;font-weight:700;color:#fff;background:var(--dark);border-radius:999px;padding:7px 15px;white-space:nowrap}
.nav-cta:hover{text-decoration:none;background:var(--navy)}

.container{max-width:1120px;margin:0 auto;padding:0 24px}
.text-center{text-align:center}
.mx-auto{margin-left:auto;margin-right:auto}

/* 섹션 공통 */
.section{padding:92px 0}
.section.alt{background:var(--surface);border-top:1px solid var(--border);border-bottom:1px solid var(--border)}
.eyebrow{display:inline-block;font-size:12.5px;font-weight:800;letter-spacing:.6px;color:var(--acc-dark);
  background:var(--acc-bg);border-radius:999px;padding:6px 14px;margin-bottom:18px}
.section-title{font-size:clamp(26px,3.6vw,40px);font-weight:800;letter-spacing:-1.1px;line-height:1.28;
  color:var(--dark);margin-bottom:16px}
.section-sub{font-size:clamp(15px,1.7vw,17.5px);color:var(--mid);max-width:680px}
.accent{color:var(--acc)}

/* 실제 화면(아이패드 앱 화면을 HTML로 옮김) */
.shot{max-width:980px;margin:44px auto 0;background:#0b0c10;border-radius:34px;padding:16px;box-shadow:var(--shadow-lg)}
.sc{background:#0E0F14;border-radius:20px;overflow:hidden;color:#fff;font-size:13px}
.sc-top{display:flex;align-items:center;gap:12px;padding:12px 16px;color:#2EE6C5}
.sc-title{color:#fff;font-size:17px}.sp{flex:1}
.sc-front{color:#8a8f9c;font-size:13.5px}
.sc-ic{position:relative;display:inline-flex}
.sc-ic.dot::after{content:"";position:absolute;top:-2px;right:-3px;width:8px;height:8px;border-radius:50%;background:#FF9F0A;border:1.5px solid #0E0F14}
.sc-mac{display:flex;align-items:center;gap:6px;color:#b8bcc6;font-size:13px}
.sc-mac i{width:7px;height:7px;border-radius:50%;background:#30D158}
.sc-edit{font-weight:700}
.sc-stats{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;padding:6px 14px 12px;background:#14151B}
.st{background:#1F2028;border-radius:10px;padding:8px 10px;display:flex;flex-direction:column;gap:4px;min-width:0;border:1.5px solid transparent}
.st-t{display:flex;align-items:center;gap:5px;color:#8a8f9c;font-size:12px}
.st-t em{margin-left:auto;font-style:normal;font-size:12px;font-weight:700;color:#fff;background:#FF9F0A;border-radius:999px;padding:0 6px}
.st-v{font-weight:700;font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.st-b{height:4px;border-radius:2px;background:#2b2d36;overflow:hidden}.st-b i{display:block;height:100%;background:#2EE6C5}
.st.warn{background:rgba(255,159,10,.16);border-color:#FF9F0A}.st.warn .st-v{color:#FF9F0A}
.sc-body{display:flex}
.sc-rail{width:76px;flex:none;background:#14151B;display:flex;flex-direction:column;align-items:center;gap:6px;padding:10px 6px}
.rl{width:100%;display:flex;flex-direction:column;align-items:center;gap:3px;color:#8a8f9c;font-size:12px;padding:7px 0;border-radius:10px}
.rl.cur{background:rgba(46,230,197,.16);color:#2EE6C5}
.rl .ra{width:24px;height:24px;border-radius:6px}
.sc-grid{flex:1;display:grid;grid-template-columns:repeat(6,1fr);gap:10px;padding:14px}
.tk{position:relative;aspect-ratio:1;border-radius:22%;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;color:#fff;min-width:0;overflow:hidden}
.tk b{font-size:12.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:92%}
.tk kbd{position:absolute;top:7%;right:8%;font-family:var(--font);font-size:12px;font-weight:700;background:rgba(0,0,0,.28);border-radius:999px;padding:0 6px;line-height:1.5}
.tk svg{width:34%;height:auto}
.tk.app{background:none}.tk.app svg{width:100%;height:100%}
.tk.blue{background:linear-gradient(180deg,#2F7BF6,#1D5FD6)}.tk.teal{background:linear-gradient(180deg,#3BB9C9,#2A97A8)}
.tk.purple{background:linear-gradient(180deg,#B15BE0,#8E3FC4)}.tk.gray{background:linear-gradient(180deg,#8E8E96,#6E6E76)}
.tk.indigo{background:linear-gradient(180deg,#5B57E0,#4440B8)}.tk.red{background:linear-gradient(180deg,#E5484D,#C2363B)}
.tk.green{background:linear-gradient(180deg,#34C759,#25A247)}
.callouts{display:grid;grid-template-columns:repeat(4,1fr);gap:16px;margin-top:32px}
.callouts .card{position:relative;padding:22px 20px}
.callouts .num{display:inline-flex;align-items:center;justify-content:center;width:26px;height:26px;border-radius:50%;background:var(--acc);color:#fff;font-weight:800;font-size:13px;margin-bottom:10px}
.callouts h3{font-size:16px;margin-bottom:6px;color:var(--dark)}
.callouts p{font-size:14px;color:var(--mid)}
@media (max-width:900px){
  .callouts{grid-template-columns:1fr 1fr}
  .sc-front,.sc-mac{display:none}
}
@media (max-width:640px){
  .shot{padding:8px;border-radius:22px}
  .sc-stats{grid-template-columns:repeat(2,1fr)}
  .st.r2{display:none}
  .sc-rail{display:none}
  .sc-grid{grid-template-columns:repeat(4,1fr);gap:7px;padding:10px}
  .tk.m-hide{display:none}
  .tk kbd{display:none}
  .tk b{font-size:12px;letter-spacing:-.5px}
  .callouts{grid-template-columns:1fr}
}

/* Claude Code 연동 사례 */
.cc-steps{list-style:none;display:flex;justify-content:center;gap:14px;flex-wrap:wrap;margin:30px auto 0;max-width:980px}
.cc-steps li{display:flex;align-items:center;gap:10px;background:var(--surface);border:1px solid var(--border);border-radius:999px;padding:8px 16px 8px 8px;font-size:14px;color:var(--text)}
.cc-steps .num{display:inline-flex;align-items:center;justify-content:center;width:26px;height:26px;border-radius:50%;background:var(--acc);color:#fff;font-weight:800;font-size:13px;flex:none}
.cc-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:18px;margin-top:32px}
.card.cc{padding:22px 20px;display:flex;flex-direction:column;gap:12px}
.card.cc h3{font-size:16.5px;color:var(--dark)}
.cc-prompt{position:relative;background:var(--acc-bg);border-radius:14px 14px 14px 4px;padding:12px 14px;font-size:14.5px;color:var(--dark);line-height:1.6}
.cc-who{display:block;font-size:12px;font-weight:800;color:var(--acc-dark);margin-bottom:4px}
.card.cc ul{list-style:none;display:flex;flex-direction:column;gap:6px}
.card.cc li{position:relative;padding-left:18px;font-size:14px;color:var(--mid)}
.card.cc li::before{content:"";position:absolute;left:2px;top:.62em;width:8px;height:8px;border-radius:50%;background:var(--teal)}
.cc-more{margin:28px auto 0;max-width:780px;text-align:center;font-size:14.5px;color:var(--mid)}
.cc-more a{font-weight:700}
.cc-note{margin:14px auto 0;max-width:780px;text-align:center;font-size:13px;color:var(--light)}
@media (max-width:900px){.cc-grid{grid-template-columns:1fr 1fr}}
@media (max-width:640px){.cc-grid{grid-template-columns:1fr}.cc-steps{flex-direction:column;align-items:stretch}.cc-steps li{border-radius:14px}}

/* 히어로 */
.hero{padding:128px 0 84px;background:radial-gradient(110% 80% at 80% 0%,var(--acc-bg) 0%,#fff 60%)}
.hero-grid{display:grid;grid-template-columns:1fr 1.08fr;gap:48px;align-items:center}
.hero h1{font-size:clamp(32px,4.6vw,54px);font-weight:800;letter-spacing:-1.8px;line-height:1.2;color:var(--dark);margin-bottom:20px}
.hero .lead{font-size:clamp(16px,1.8vw,18.5px);color:var(--mid);margin-bottom:30px;max-width:520px}
.btn-row{display:flex;flex-wrap:wrap;gap:12px;align-items:center}
.btn{display:inline-flex;align-items:center;gap:8px;height:50px;padding:0 22px;border-radius:12px;
  font-size:15.5px;font-weight:700;border:1px solid var(--border);background:#fff;color:var(--dark);
  box-shadow:var(--shadow);transition:transform .2s}
.btn:hover{transform:translateY(-2px);text-decoration:none}
.appstore{display:inline-flex;align-items:center;gap:10px;height:50px;padding:0 18px 0 14px;border-radius:12px;
  background:#000;color:#fff;transition:transform .2s;position:relative}
.appstore:hover{transform:translateY(-2px);text-decoration:none}
.appstore svg{width:26px;height:26px;flex:none}
.appstore .t{display:flex;flex-direction:column;line-height:1.1}
.appstore .s{font-size:12px;opacity:.85}
.appstore .b{font-size:19px;font-weight:700;letter-spacing:-.3px}
.appstore.soon{opacity:.55;cursor:default}
.appstore.soon:hover{transform:none}
.soon-note{font-size:13px;color:var(--mid);margin-top:10px}
.hero-meta{margin-top:18px;font-size:13.5px;color:var(--light)}

/* 히어로 버튼 패널 예시(앱 아이콘 시안 B 스타일) */
.hero-deck{display:flex;flex-direction:column;align-items:center}
.deck-bg{width:100%;max-width:540px;border-radius:40px;padding:44px 30px;
  background:linear-gradient(150deg,#2C2F66 0%,#3B2E9A 55%,#5246D4 100%);
  box-shadow:0 30px 70px rgba(27,31,75,.30),0 8px 22px rgba(91,63,217,.22);overflow:hidden}
.deck-panel{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;padding:16px;border-radius:26px;
  background:#15183D;border:1px solid rgba(255,255,255,.08);transform:rotate(-7deg);
  box-shadow:0 14px 0 #0E1030,0 24px 40px rgba(8,10,35,.55)}
.dk{aspect-ratio:1;border-radius:16px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;
  background:linear-gradient(180deg,#666A99 0%,#4F5384 100%);border:1px solid rgba(255,255,255,.16);
  box-shadow:0 5px 0 #33366A,inset 0 1px 0 rgba(255,255,255,.18);color:#fff;text-align:center;padding:6px 4px;min-width:0}
.dk .app{width:56%;height:auto;border-radius:22%;box-shadow:0 2px 6px rgba(0,0,0,.28)}
.dk .sys{width:50%;height:auto;color:#fff}
.dk.dk-app{padding:0;overflow:hidden;background:none;border-color:rgba(255,255,255,.18)}
.dk.dk-app .app{width:100%;height:100%;border-radius:0;box-shadow:none;display:block}
.dk b{font-size:13px;font-weight:700;line-height:1.2;margin-top:6px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%}
.dk span{font-size:12px;color:rgba(255,255,255,.72);line-height:1.15;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%}
.dk.lit{background:linear-gradient(180deg,#5BF5DA 0%,#2EE6C5 45%,#14B8A6 100%);border-color:rgba(255,255,255,.5);
  box-shadow:0 5px 0 #0E8C7E,0 0 26px rgba(46,230,197,.55);color:#06312C}
.dk.lit .sys{color:#fff}
.dk.lit b{color:#04322c}.dk.lit span{color:rgba(4,50,44,.75)}
.mock-cap{text-align:center;font-size:12.5px;color:var(--light);margin-top:16px}

/* 문제와 해결 */
.compare{display:grid;grid-template-columns:1fr 1fr;gap:22px;margin-top:44px}
.card{background:#fff;border:1px solid var(--border);border-radius:var(--radius);padding:28px;box-shadow:var(--shadow)}
.card h3{font-size:19px;font-weight:800;letter-spacing:-.4px;color:var(--dark);margin-bottom:10px}
.card p{font-size:15px;color:var(--mid)}
.card ul{margin:12px 0 0 18px;color:var(--mid);font-size:14.5px}
.card li{margin-bottom:6px}
.card .tag{display:inline-block;font-size:12px;font-weight:800;border-radius:6px;padding:3px 8px;margin-bottom:12px}
.tag.old{background:#F3F4F7;color:var(--mid)}
.tag.new{background:var(--acc-bg);color:var(--acc-dark)}

/* 기능 카드 */
.features-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:20px;margin-top:44px}
.feature{background:#fff;border:1px solid var(--border);border-radius:var(--radius);padding:26px 24px;box-shadow:var(--shadow)}
.feature .ic{width:42px;height:42px;border-radius:11px;background:var(--acc-bg);color:var(--acc-dark);
  display:grid;place-items:center;margin-bottom:15px}
.feature .ic svg{width:22px;height:22px}
.feature h3{font-size:17.5px;font-weight:800;letter-spacing:-.4px;color:var(--dark);margin-bottom:8px}
.feature p{font-size:14.5px;color:var(--mid)}
.feature p.next{margin-top:10px;display:inline-block;font-size:12.5px;font-weight:700;color:var(--acc-dark);background:var(--acc-bg);border-radius:6px;padding:3px 8px}

/* 동작 종류 */
.actions{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin-top:40px}
.act{background:#fff;border:1px solid var(--border);border-radius:12px;padding:16px 18px;box-shadow:var(--shadow)}
.act b{display:block;font-size:15px;color:var(--dark);margin-bottom:3px}
.act span{font-size:13.5px;color:var(--mid)}

/* 구성도 */
.arch{display:grid;grid-template-columns:1fr auto 1fr;gap:18px;align-items:center;margin-top:44px}
.node{background:#fff;border:1.5px solid var(--acc);border-radius:var(--radius);padding:24px;box-shadow:var(--shadow)}
.node h3{font-size:18px;font-weight:800;color:var(--dark);margin-bottom:4px}
.node .k{font-size:13px;color:var(--acc-dark);font-weight:700;margin-bottom:10px}
.node ul{margin-left:18px;font-size:14.5px;color:var(--mid)}
.link{text-align:center;font-size:13px;color:var(--mid);font-weight:600;min-width:170px}
.link .ln{height:2px;background:#64748b;margin:8px 0;position:relative}
.link .ln::before,.link .ln::after{content:"";position:absolute;top:-4px;border:5px solid transparent}
.link .ln::before{left:-2px;border-right-color:#64748b;border-left:none}
.link .ln::after{right:-2px;border-left-color:#64748b;border-right:none}
.link b{display:block;color:var(--dark);font-size:14px}

/* 설치 가이드 */
.steps{margin-top:48px;display:flex;flex-direction:column;gap:22px}
.step{display:grid;grid-template-columns:56px 1fr;gap:20px;background:#fff;border:1px solid var(--border);
  border-radius:var(--radius);padding:28px;box-shadow:var(--shadow)}
.step>div{min-width:0}
.step .num{width:44px;height:44px;border-radius:12px;background:var(--dark);color:#fff;display:grid;place-items:center;
  font-family:var(--mono);font-weight:700;font-size:18px}
.step h3{font-size:20px;font-weight:800;letter-spacing:-.5px;color:var(--dark);margin-bottom:6px}
.step .why{font-size:15px;color:var(--mid);margin-bottom:14px}
.step ol,.step ul{margin:0 0 0 20px;font-size:15px;color:var(--text)}
.step li{margin-bottom:8px}
.step li .sub{display:block;font-size:13.5px;color:var(--mid)}
.path{display:inline-block;background:var(--surface);border:1px solid var(--border);border-radius:8px;padding:2px 8px;font-size:14px;font-weight:600}
pre{background:#15171f;color:#e6e8ef;border-radius:12px;padding:16px 18px;overflow-x:auto;margin:10px 0 14px;
  font-family:var(--mono);font-size:13.5px;line-height:1.7}
pre .c{color:#7d849b}
.note{margin-top:12px;border-left:3px solid var(--acc);background:var(--acc-bg);border-radius:0 10px 10px 0;
  padding:11px 14px;font-size:14px;color:var(--text)}
.note.warn{border-left-color:var(--red,#dd262f);background:#FDF1F1}
.pair{display:flex;gap:16px;flex-wrap:wrap;margin-top:12px}
.pair .box{flex:1;min-width:220px;border:1px dashed var(--border);border-radius:12px;padding:14px 16px;background:var(--surface)}
.pair .box b{display:block;font-size:13px;color:var(--mid);margin-bottom:6px}
.code6{font-family:var(--mono);font-size:26px;font-weight:700;letter-spacing:6px;color:var(--dark)}
.fp{font-family:var(--mono);font-size:15px;color:var(--acc-dark);font-weight:700}

/* QR 페어링 순서 */
.flow{display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin:6px 0 4px}
.fstep{position:relative;border:1px solid var(--border);border-radius:12px;padding:16px;background:var(--surface)}
.fstep .fn{display:inline-grid;place-items:center;width:24px;height:24px;border-radius:7px;background:var(--acc);color:#fff;
  font-family:var(--mono);font-size:13px;font-weight:700;margin-right:8px}
.fstep b{font-size:15px;color:var(--dark)}
.fstep p{font-size:14px;color:var(--mid);margin-top:8px}
.fstep .qr{width:120px;height:120px;margin-top:12px;image-rendering:pixelated;border:8px solid #fff;border-radius:8px;box-shadow:var(--shadow)}

/* 표 */
.tbl{margin-top:40px;background:#fff;border:1px solid var(--border);border-radius:var(--radius);overflow:hidden;box-shadow:var(--shadow)}
.tbl table{width:100%;border-collapse:collapse;font-size:14.5px}
.tbl th,.tbl td{padding:13px 18px;text-align:left;border-bottom:1px solid var(--border);vertical-align:top}
.tbl th{background:var(--surface);font-weight:700;color:var(--mid);font-size:13px;white-space:nowrap}
.tbl tr:last-child td{border-bottom:none}
.tbl td:first-child{font-weight:700;color:var(--dark);white-space:nowrap}
.tbl td{color:var(--mid)}

/* 화면 크기 */
.sizes{display:grid;grid-template-columns:repeat(3,1fr);gap:20px;margin-top:44px;align-items:end}
.size{text-align:center}
.size .dev{margin:0 auto 14px;background:#0b0c10;border-radius:16px;padding:8px}
.size .dev .g{display:grid;gap:5px;background:#0E0F14;border-radius:10px;padding:8px}
.size .dev .g i{display:block;aspect-ratio:1;border-radius:5px;background:#2A2C5E}
.size .dev .g i.on{background:var(--teal)}
.size b{display:block;font-size:16px;color:var(--dark)}
.size span{font-size:13.5px;color:var(--mid)}

/* 보안 */
.sec-grid{display:grid;grid-template-columns:repeat(2,1fr);gap:20px;margin-top:44px}

/* FAQ */
.faq{max-width:800px;margin:40px auto 0}
.faq details{background:#fff;border:1px solid var(--border);border-radius:var(--radius);padding:18px 22px;margin-bottom:12px;box-shadow:var(--shadow)}
.faq summary{font-size:16px;font-weight:700;color:var(--dark);cursor:pointer;list-style:none;letter-spacing:-.3px;padding-right:24px;position:relative}
.faq summary::-webkit-details-marker{display:none}
.faq summary::after{content:"+";position:absolute;right:0;top:0;color:var(--acc);font-weight:800}
.faq details[open] summary::after{content:"−"}
.faq p{margin-top:12px;font-size:14.5px;color:var(--mid)}

/* 마지막 안내 */
.cta{text-align:center;padding:96px 0;background:linear-gradient(160deg,var(--navy),#3a2a9c 70%,var(--acc));color:#fff}
.cta .section-title{color:#fff}
.cta .section-sub{color:#cfd2ec;margin:0 auto 28px}
.cta .btn-row{justify-content:center}
.cta .btn{background:transparent;color:#fff;border-color:rgba(255,255,255,.35);box-shadow:none}
.cta .appstore{background:#fff;color:#000}
.cta .appstore.soon{opacity:.8}
.cta .soon-note{color:#cfd2ec}
.cta img{width:88px;height:88px;border-radius:20px;margin:0 auto 22px;box-shadow:0 10px 30px rgba(0,0,0,.35)}

/* 본문 문서(개인정보 처리방침) */
.doc{max-width:780px;margin:0 auto;padding:120px 24px 80px}
.doc h1{font-size:30px;font-weight:800;letter-spacing:-.9px;color:var(--dark);margin-bottom:8px}
.doc .updated{color:var(--light);font-size:13.5px;margin-bottom:34px}
.doc h2{font-size:19px;font-weight:800;color:var(--dark);margin:34px 0 10px;letter-spacing:-.4px}
.doc p{font-size:15px;color:var(--mid);margin-bottom:12px}
.doc ul{margin:0 0 14px 20px;color:var(--mid);font-size:15px}
.doc li{margin-bottom:6px}

/* 바닥 */
footer{border-top:1px solid var(--border);padding:34px 0 48px;color:var(--light);font-size:13.5px}
footer .container{display:flex;flex-wrap:wrap;gap:12px 22px;align-items:center;justify-content:space-between}
footer a{color:var(--light);font-weight:600}
footer .sib{margin-top:15px;padding-top:15px;border-top:1px solid var(--border);justify-content:flex-start;gap:7px 12px;font-size:13px}
footer .sib .lb{font-weight:700;opacity:.7}

@media(max-width:960px){
  .hero-grid{grid-template-columns:1fr}
  .deck-bg{padding:30px 18px;border-radius:30px}
  .deck-panel{gap:8px;padding:10px}
  .dk{border-radius:12px}
  .features-grid{grid-template-columns:1fr 1fr}
  .actions{grid-template-columns:repeat(3,1fr)}
  .compare,.sec-grid,.flow{grid-template-columns:1fr}
  .arch{grid-template-columns:1fr}
  .link .ln{display:none}
}
@media(max-width:680px){
  .deck-bg{padding:24px 10px}
  .deck-panel{gap:6px;padding:8px}
  .dk{padding:4px 2px}
  .dk b{font-size:12px;letter-spacing:-.6px;white-space:normal;overflow:visible;text-overflow:clip;overflow-wrap:anywhere;margin-top:4px}
  .deck-bg{padding:22px 6px}
  .deck-panel{transform:rotate(-7deg) scale(.9)}
  .nav-links{display:none}
  .hero{padding:104px 0 60px}
  .section{padding:64px 0}
  .features-grid{grid-template-columns:1fr}
  .actions{grid-template-columns:1fr 1fr}
  .sizes{grid-template-columns:1fr}
  .step{grid-template-columns:1fr;padding:22px}
  .tbl{overflow-x:auto}
}
@media(prefers-reduced-motion:reduce){
  *,*::before,*::after{animation:none !important;transition:none !important}
  html{scroll-behavior:auto}
}
`;
