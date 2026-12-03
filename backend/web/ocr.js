'use strict';
/* DayOS local OCR adapter. No third-party CDN, remote URL input, or image upload. */
(() => {
    const root = '/ocr/';
    let enginePromise;
    async function loadEngine() {
        if (globalThis.Tesseract?.createWorker)
            return globalThis.Tesseract;
        if (!enginePromise)
            enginePromise = (async () => {
                const response = await fetch(root + 'available.json', { cache: 'no-store', redirect: 'error' });
                if (!response.ok || !(await response.json()).installed)
                    throw Error('Browser OCR assets are not installed. Paste text copied with Apple Photos Live Text, or ask your DayOS administrator to enable browser OCR.');
                await new Promise((resolve, reject) => {
                    const script = document.createElement('script');
                    script.src = root + 'tesseract.min.js';
                    script.onload = resolve;
                    script.onerror = () => { script.remove(); reject(Error('Could not load local OCR assets.')); };
                    document.head.append(script);
                });
                if (!globalThis.Tesseract?.createWorker)
                    throw Error('Local OCR engine failed to initialize.');
                return globalThis.Tesseract;
            })().catch(error => { enginePromise = undefined; throw error; });
        return enginePromise;
    }
    function validate(file) {
        if (!file || !['image/png', 'image/jpeg', 'image/webp'].includes(file.type))
            throw Error('Choose a PNG, JPEG or WebP image. For HEIC, use Apple Photos or export JPEG.');
        if (file.size <= 0 || file.size > 25000000)
            throw Error('Choose an image under 25 MB.');
    }
    async function recognize(file, report = () => { }, signal) {
        validate(file);
        signal?.throwIfAborted();
        const engine = await loadEngine();
        signal?.throwIfAborted();
        const bitmap = await createImageBitmap(file);
        let canvas, worker;
        try {
            if (bitmap.width < 1 || bitmap.height < 1 || bitmap.width > 16000 || bitmap.height > 16000 || bitmap.width * bitmap.height > 32000000)
                throw Error('Choose an image under 32 megapixels.');
            signal?.throwIfAborted();
            canvas = document.createElement('canvas');
            const scale = Math.min(1, Math.sqrt(16000000 / (bitmap.width * bitmap.height)));
            canvas.width = Math.max(1, Math.floor(bitmap.width * scale));
            canvas.height = Math.max(1, Math.floor(bitmap.height * scale));
            const ctx = canvas.getContext('2d', { alpha: false });
            if (!ctx)
                throw Error('The browser cannot decode this image.');
            ctx.fillStyle = '#fff';
            ctx.fillRect(0, 0, canvas.width, canvas.height);
            ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
            // Every asset path is explicit. No implicit CDN or blob worker.
            worker = await engine.createWorker('eng', 1, {
                workerPath: root + 'worker.min.js', corePath: '/ocr', langPath: '/ocr', workerBlobURL: false,
                logger: message => { if (!signal?.aborted)
                    report(String(message.status || 'Recognizing text'), Number(message.progress) || 0); }
            });
            signal?.throwIfAborted();
            let abort;
            try {
                const cancelled = new Promise((_, reject) => { abort = () => reject(new DOMException('Recognition cancelled', 'AbortError')); signal?.addEventListener('abort', abort, { once: true }); });
                const result = await Promise.race([worker.recognize(canvas), cancelled]);
                const text = String(result?.data?.text || '').trim();
                if (!text)
                    throw Error('No readable text was found. Try a sharper image or paste Live Text.');
                if (new TextEncoder().encode(text).length > 200000)
                    throw Error('Recognized text is too long. Split the image into smaller captures.');
                return text;
            }
            finally {
                if (abort)
                    signal?.removeEventListener('abort', abort);
            }
        }
        finally {
            bitmap.close();
            if (worker) {
                try {
                    await worker.terminate();
                }
                catch { }
            }
            if (canvas) {
                canvas.width = 0;
                canvas.height = 0;
            }
        }
    }
    globalThis.DayOSOCR = Object.freeze({ recognize, validate });
})();
