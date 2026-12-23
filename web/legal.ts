import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { BRAND } from './src/brand';

const at = (p: string) => fileURLToPath(new URL(p, import.meta.url));
const escape = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

/** Fills in the same placeholders as LegalDocument in the iOS app. */
export function legalText(markdown: string): string {
  const values: Record<string, string> = {
    APP: BRAND.name,
    OPERATOR: BRAND.legalName || `the developer of ${BRAND.name}`,
    CONTACT: BRAND.supportEmail || 'the support contact on our App Store or TestFlight page',
    LAW: BRAND.governingLaw || 'the place where the developer lives',
  };
  return markdown.replace(/\{\{(\w+)\}\}/g, (all, key: string) => values[key] ?? all);
}

/** The documents use only "#", "##", "- ", **bold**, [links](https://…) and one-line paragraphs. */
export function legalHTML(markdown: string): string {
  const out: string[] = [];
  let inList = false;
  for (const line of legalText(markdown).split('\n').filter(Boolean)) {
    const bullet = line.startsWith('- ');
    if (bullet !== inList) out.push(bullet ? '<ul>' : '</ul>');
    inList = bullet;
    const [tag, text] = line.startsWith('## ') ? ['h2', line.slice(3)]
      : line.startsWith('# ') ? ['h1', line.slice(2)]
      : bullet ? ['li', line.slice(2)] : ['p', line];
    out.push(`<${tag}>${escape(text).replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>').replace(/\[([^\]]+)\]\((https:[^)"]+)\)/g, '<a href="$2">$1</a>')}</${tag}>`);
  }
  if (inList) out.push('</ul>');
  return out.join('\n');
}

/** Writes public/privacy.html and public/terms.html from docs/legal. */
export function writeLegalPages(): void {
  for (const [file, source, title] of [['privacy', 'privacy-policy', 'Privacy Policy'], ['terms', 'terms-of-service', 'Terms of Service']] as const) {
    const body = legalHTML(readFileSync(at(`../docs/legal/${source}.md`), 'utf8'));
    writeFileSync(at(`./public/${file}.html`), `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${BRAND.name} ${title}</title>
<style>body{font:16px/1.6 -apple-system,system-ui,sans-serif;max-width:720px;margin:2rem auto;padding:0 1rem;color:#111;background:#fff}@media(prefers-color-scheme:dark){body{background:#0a0b0e;color:#eee}a{color:#c8f560}}</style></head>
<body>
${body}
<p><a href="./" target="_top">Back to ${BRAND.name}</a></p>
</body></html>
`);
  }
}
