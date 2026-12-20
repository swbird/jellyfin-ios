// Loopback test page only. Do not change the page's focus, input mode or values.
(() => {
    const fields = {
        user: '#txtManualName',
        quick: 'button.btnQuick',
        manual: 'button.btnManual',
        profile: '#divUsers .card',
        password: '#txtManualPassword',
        submit: 'form button[type=submit].button-submit',
        search: '#searchTextInput'
    };
    let taps = 0;
    let edits = 0;
    let compositions = 0;
    let han = 0;
    document.addEventListener('touchstart', () => taps++, { passive: true, capture: true });
    document.addEventListener('input', event => {
        edits++;
        if (event.target.id === 'txtManualName' || event.target.id === 'searchTextInput') {
            if (/[\u3400-\u9fff]/u.test(event.target.value)) han++;
        }
    }, true);
    document.addEventListener('compositionend', () => compositions++, true);
    // No field contents, URLs, password lengths or tokens go to the test driver.
    setInterval(() => {
        const view = {taps, edits, compositions, han, focus: '', fields: {}};
        for (const [key, selector] of Object.entries(fields)) {
            const el = Array.from(document.querySelectorAll(selector)).find(e => e.offsetWidth);
            if (!el) continue;
            const r = el.getBoundingClientRect();
            view.fields[key] = [Math.round(r.x + r.width / 2),
                Math.round(r.y + r.height / 2)];
            if (document.activeElement === el) view.focus = key;
        }
        fetch('/__861', {method: 'POST', body: JSON.stringify(view), credentials: 'omit'}).catch(() => {});
    }, 350);
})();
