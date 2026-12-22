* { box-sizing: border-box; margin: 0; }
body {
    min-height: 100vh; display: flex; align-items: center; justify-content: center; padding: 20px;
    background: #f8fafc; color: @@PRIMARY@@; line-height: 1.6;
    font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
}
main {
    width: 100%; max-width: 620px; padding: 40px 28px; border-radius: 16px; background: #fff;
    border-top: 5px solid @@ACCENT@@; box-shadow: 0 8px 40px rgba(15, 27, 45, .1);
    text-align: center; overflow-wrap: anywhere;
}
.logo { display: block; max-width: min(260px, 80%); max-height: 120px; margin: 0 auto 28px; }
h1 { font-size: clamp(1.5rem, 6vw, 2.1rem); line-height: 1.25; margin-bottom: 16px; }
p { margin-bottom: 14px; }
.lead { font-size: 1.08rem; color: #334155; }
.message { padding: 14px 16px; border-radius: 10px; background: #f1f5f9; }
.return { font-size: 1.12rem; font-weight: 700; }
.apps, .small { font-size: .92rem; color: #64748b; }
.sign { margin: 22px 0 0; font-weight: 600; }
a { color: inherit; }
.bar { height: 4px; margin: 26px 0 18px; border-radius: 2px; background: #e2e8f0; overflow: hidden; }
.bar span { display: block; width: 35%; height: 100%; border-radius: 2px; background: @@ACCENT@@; animation: bar 2.4s ease-in-out infinite; }
@keyframes bar { from { transform: translateX(-100%); } to { transform: translateX(290%); } }
@media (prefers-reduced-motion: reduce) { .bar span { animation: none; width: 100%; } }
