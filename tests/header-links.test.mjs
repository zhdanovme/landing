import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const html = await readFile(new URL('../index.html', import.meta.url), 'utf8');

const socialLinks = [
    ['github', 'https://github.com/zhdanovme'],
    ['linkedin', 'https://www.linkedin.com/in/zhdanovme/'],
    ['instagram', 'https://www.instagram.com/zhdanov.me/'],
    ['telegram', 'https://t.me/zhdanovme'],
];

test('the header exposes every requested social profile safely', () => {
    for (const [label, href] of socialLinks) {
        const escapedHref = href.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        const linkPattern = new RegExp(
            `<a[^>]+href="${escapedHref}"[^>]+target="_blank"[^>]+rel="noopener"[^>]+aria-label="${label}"`,
            'i',
        );

        assert.match(html, linkPattern, `Missing safe header link for ${label}`);
    }
});
